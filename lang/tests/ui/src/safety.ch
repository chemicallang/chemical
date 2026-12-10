// P7.6 bounded, deterministic safety fuzz for the UI core.
//
// This is NOT a 24h campaign. Every loop is bounded, seeded, and reproducible:
// the same seed and iteration count always exercise the same inputs. It covers
// layout/style, hit-testing, headless event dispatch, font decoding, and image
// decoding/encoding. Protocol/IPC and state.restore parsing are fuzzed by
// scripts/ui_debug_probe.py against the real socket (fixed seed too).
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::new_view_builder;
using ui_internal::new_layout_state;
using ui_internal::new_layout_context;
using ui_internal::layout_run;
using ui_internal::layout_rect;
using ui_internal::view_root;
using ui_internal::empty_text_context;
using ui_internal::DisplayState;

public namespace safety_tests {

const SEED_LAYOUT : u64 = 0x1E3779B97F4A7C15u64
const SEED_THEME : u64 = 0x51B54A32D192ED03u64
const SEED_HIT : u64 = 0x14D049BB133111EBu64
const SEED_EVENT : u64 = 0x2545F4914F6CDD1Du64
const SEED_FONT : u64 = 0x0A5CD789635D2DFFu64
const SEED_IMAGE : u64 = 0x42B2AE3D27D4EB4Fu64

const LAYOUT_ITERS : u32 = 256u32
const THEME_ITERS : u32 = 512u32
const HIT_ITERS : u32 = 512u32
const EVENT_ITERS : u32 = 32u32
const FONT_ITERS : u32 = 64u32
const IMAGE_ITERS : u32 = 64u32
const LONG_RUN_WARMUP : u32 = 200u32
const LONG_RUN_FRAMES : u32 = 1000u32
const LONG_RUN_RSS_HEADROOM_KB : u64 = 32768u64

struct Rng {
    var state : u64
    func next(&mut self) : u64 {
        var x = self.state
        x = x ^ (x << 13u64)
        x = x ^ (x >> 7u64)
        x = x ^ (x << 17u64)
        self.state = x
        return x
    }
}

func fail(name : *char) : bool {
    unsafe { printf("safety FAIL %s\n", name) }
    return false
}

func finite(v : float) : bool {
    return v == v && v > -100000000.0f && v < 100000000.0f
}

func mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
}

func view_of(v : &vector<u8>) : [u8] {
    return unsafe(std::span<u8>(v.data(), v.size()))
}

func style_for(rng : &mut Rng) : Style {
    var s = Style.new()
    var kind = (rng.next() % 5u64) as u32
    if(kind == 0u32) {
        s = s.width(Dim.Fill()).height(Dim.Fill())
    } else if(kind == 1u32) {
        s = s.width(Dim.Px((rng.next() % 240u64) as float)).height(Dim.Px((rng.next() % 160u64) as float))
    } else if(kind == 2u32) {
        s = s.width(Dim.Percent(((rng.next() % 100u64) as float) / 100.0f)).height(Dim.Px(24.0f))
    } else if(kind == 3u32) {
        s = s.width(Dim.Px(48.0f)).height(Dim.Percent(((rng.next() % 100u64) as float) / 100.0f))
    } else {
        s = s.width(Dim.Auto()).height(Dim.Auto())
    }
    if((rng.next() % 2u64) == 0u64) { s = s.background(ColorToken.Primary) }
    if((rng.next() % 3u64) == 0u64) { s = s.padding_all(Space.XS) }
    if((rng.next() % 3u64) == 0u64) { s = s.gap(Space.XS) }
    if((rng.next() % 4u64) == 0u64) { s = s.grow(0.5f) }
    if((rng.next() % 4u64) == 0u64) { s = s.shrink(0.5f) }
    return s
}

// ── layout + style ─────────────────────────────────────────────────────────
func fuzz_layout_style() : bool {
    var rng = Rng { state : SEED_LAYOUT }
    var i : u32 = 0u32
    while(i < LAYOUT_ITERS) {
        var w = 64.0f + ((rng.next() % 512u64) as float)
        var h = 64.0f + ((rng.next() % 512u64) as float)
        var b = new_view_builder(512u32, w, h)
        var root = view_root(&b)
        var ids = vector<NodeId>()
        var count = 1u32 + ((rng.next() % 24u64) as u32)
        var j : u32 = 0u32
        while(j < count) {
            var n = b.row(key_of("safety.node", j as u64), style_for(&mut rng))
            b.child(root, n)
            ids.push(n)
            j = j + 1u32
        }
        var theme = Theme.light()
        var ctx = new_layout_context(empty_text_context(), w, h)
        var st = new_layout_state(512u32)
        var stats = layout_run(&mut st, &b, &ctx, &theme)
        if(stats.passes > 8u32) { return fail("layout-passes") }
        var k : size_t = 0u
        while(k < ids.size()) {
            var id = unsafe(ids.get_ptr(k)[0])
            var rr = layout_rect(&st, id)
            if(rr is Option.Some) {
                var Some(r) = rr else return false
                if(!finite(r.x) || !finite(r.y) || !finite(r.w) || !finite(r.h)) { return fail("layout-nonfinite") }
                if(r.w < 0.0f || r.h < 0.0f) { return fail("layout-negative") }
            } else {
                return fail("layout-missing-rect")
            }
            k = k + 1u
        }
        i = i + 1u32
    }
    return true
}

// ── theme token resolution ─────────────────────────────────────────────────
func fuzz_theme_tokens() : bool {
    var rng = Rng { state : SEED_THEME }
    var i : u32 = 0u32
    while(i < THEME_ITERS) {
        var mode = (rng.next() % 4u64) as u32
        var t = Theme.light()
        if(mode == 1u32) { t = Theme.dark() }
        else if(mode == 2u32) { t = Theme.high_contrast() }
        var tok = (rng.next() % 32u64) as u32
        var c = t.color(tok as ColorToken)
        // Reading every channel is enough to prove the resolved token is real;
        // a bad enum index would be an out-of-bounds access under ASAN.
        if(c.a > 255u8) { return fail("theme-alpha") }
        var sp = t.space((rng.next() % 9u64) as Space)
        if(!finite(sp) || sp < 0.0f) { return fail("theme-space") }
        var rad = t.radius((rng.next() % 6u64) as Radius)
        if(!finite(rad) || rad < 0.0f) { return fail("theme-radius") }
        i = i + 1u32
    }
    return true
}

// ── hit testing over a random scene ────────────────────────────────────────
func fuzz_hit_test() : bool {
    var rng = Rng { state : SEED_HIT }
    var w = 320.0f
    var h = 240.0f
    var b = new_view_builder(256u32, w, h)
    var root = view_root(&b)
    var ids = vector<NodeId>()
    var j : u32 = 0u32
    while(j < 16u32) {
        var n = b.row(key_of("safety.hit", j as u64), style_for(&mut rng))
        b.child(root, n)
        b.focusable(n, 0i32)
        ids.push(n)
        j = j + 1u32
    }
    var theme = Theme.light()
    var lc = new_layout_context(empty_text_context(), w, h)
    var ls = new_layout_state(256u32)
    var _ = layout_run(&mut ls, &b, &lc, &theme)
    var ds = DisplayState.new(1024u32)
    var _n = ui_internal::display_build(&mut ds, &b, &ls, &theme, &lc.text, Size.new(w, h))
    var i : u32 = 0u32
    while(i < HIT_ITERS) {
        var x = ((rng.next() % 400u64) as float) - 40.0f
        var y = ((rng.next() % 320u64) as float) - 40.0f
        var hit = ui_internal::hit_test(&ds, &ls, Point { x : x, y : y })
        if(hit is Option.Some) {
            var Some(hv) = hit else return false
            if(!finite(hv.bounds.x) || !finite(hv.bounds.y)) { return fail("hit-bounds") }
        }
        var fh = ui_internal::hit_test_focusable(&ds, &ls, Point { x : x, y : y })
        if(fh is Option.Some) {
            var Some(fv) = fh else return false
            if(!finite(fv.bounds.w) || fv.bounds.w < 0.0f) { return fail("hit-focus-bounds") }
        }
        i = i + 1u32
    }
    return true
}

// ── headless event dispatch ────────────────────────────────────────────────
public struct SafetyApp {
    var updates : u32
}

impl Application for SafetyApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root = ui_internal::view_root(b)
        var a = b.row(key("safety.a"), Style.new().width(Dim.Px(80.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary))
        b.focusable(a, 0i32)
        b.child(root, a)
        var c = b.row(key("safety.b"), Style.new().width(Dim.Px(80.0f)).height(Dim.Px(40.0f)).background(ColorToken.Secondary))
        b.focusable(c, 0i32)
        b.child(root, c)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates = self.updates + 1u32
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func options(frames : u32) : Options {
    var o = Options.make()
    o.width = 320
    o.height = 200
    o.max_frames = frames
    o.fixed_time = true
    o.headless = true
    o.theme = ThemeMode.Light
    o.scale = 1.0f
    o.font_file = "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    return o
}

func fuzz_events() : bool {
    var rng = Rng { state : SEED_EVENT }
    var i : u32 = 0u32
    while(i < EVENT_ITERS) {
        headless_input_reset()
        var n = 1u32 + ((rng.next() % 6u64) as u32)
        var j : u32 = 0u32
        while(j < n) {
            var kind = (rng.next() % 5u64) as u32
            var x = (rng.next() % 360u64) as float
            var y = (rng.next() % 240u64) as float
            if(kind == 0u32) { headless_input_pointer(EventKind.PointerMove, x, y, 0u8, mods()) }
            else if(kind == 1u32) { headless_input_pointer(EventKind.Press, x, y, 0u8, mods()) }
            else if(kind == 2u32) { headless_input_pointer(EventKind.Release, x, y, 0u8, mods()) }
            else if(kind == 3u32) { headless_input_wheel(x, y, ((rng.next() % 80u64) as float) - 40.0f, ((rng.next() % 80u64) as float) - 40.0f, mods()) }
            else {
                var key = (rng.next() % 2u64) as u32
                if(key == 0u32) { headless_input_key(EventKind.KeyDown, KeyCode.Tab, mods(), false, "") }
                else { headless_input_key(EventKind.KeyDown, KeyCode.Enter, mods(), false, "") }
            }
            j = j + 1u32
        }
        var app = SafetyApp { updates : 0u32 }
        var r = run_headless(&mut app, options(3u32))
        if(r is Result.Err) { headless_input_reset(); return fail("event-run") }
        headless_input_reset()
        i = i + 1u32
    }
    return true
}

// ── font decoding over mutated real bytes ──────────────────────────────────
func fuzz_font_decode() : bool {
    var rng = Rng { state : SEED_FONT }
    var font_path = repo_path("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    var p = path::PathBuf.from(font_path.to_view())
    var read = fs::read(&p.as_path())
    if(read is Result.Err) { return fail("font-read") }
    var Ok(base) = read else return false
    if(base.size() == 0u) { return fail("font-empty") }
    var i : u32 = 0u32
    while(i < FONT_ITERS) {
        var copy = vector<u8>()
        copy.resize(base.size())
        unsafe { memcpy(copy.mutable_data() as *mut void, base.data() as *mut void, base.size()) }
        var mode = (rng.next() % 3u64) as u32
        if(mode == 0u32) {
            var cut = (rng.next() % base.size()) as size_t
            copy.resize(cut)
        } else {
            var flips = 1u32 + ((rng.next() % 8u64) as u32)
            var f : u32 = 0u32
            while(f < flips) {
                var at = (rng.next() % base.size()) as size_t
                var v = (rng.next() % 256u64) as u8
                unsafe { copy.mutable_data()[at] = v }
                f = f + 1u32
            }
        }
        var loaded = font::Font.load(view_of(&copy))
        if(loaded is Result.Ok) {
            var Ok(face) = loaded else return false
            // A successfully parsed face must answer every accessor without a
            // trap; returned values are not required to be meaningful.
            var _g = face.glyph(65u32)
            var _m = face.glyph_metrics(0u16)
            var _h = face.measure_text("safety", 12.0f)
            var _v = face.validate()
        }
        i = i + 1u32
    }
    return true
}

// ── image decode/encode over mutated PNG bytes ─────────────────────────────
func fuzz_image_decode() : bool {
    var rng = Rng { state : SEED_IMAGE }
    var made = image::Image.new_rgba(8, 8)
    if(made is Result.Err) { return fail("image-new") }
    var Ok(img) = made else return false
    var encoded = img.encode_png()
    if(encoded is Result.Err) { return fail("image-encode") }
    var Ok(base) = encoded else return false
    if(base.size() == 0u) { return fail("image-empty") }
    var i : u32 = 0u32
    while(i < IMAGE_ITERS) {
        var copy = vector<u8>()
        copy.resize(base.size())
        unsafe { memcpy(copy.mutable_data() as *mut void, base.data() as *mut void, base.size()) }
        var mode = (rng.next() % 3u64) as u32
        if(mode == 0u32) {
            copy.resize((rng.next() % base.size()) as size_t)
        } else {
            var flips = 1u32 + ((rng.next() % 6u64) as u32)
            var f : u32 = 0u32
            while(f < flips) {
                var at = (rng.next() % base.size()) as size_t
                var v = (rng.next() % 256u64) as u8
                unsafe { copy.mutable_data()[at] = v }
                f = f + 1u32
            }
        }
        var decoded = image::Image.from_png(view_of(&copy))
        if(decoded is Result.Ok) {
            var Ok(out) = decoded else return false
            if(out.width() < 0 || out.height() < 0) { return fail("image-negative") }
            var _v = out.validate()
            var _e = out.encode_png()
        }
        i = i + 1u32
    }
    return true
}

// ── bounded long-run frame loop ────────────────────────────────────────────
// Resident pages * 4 KiB. Linux-only (/proc/self/statm); returns 0 when the
// file is unavailable so the growth check is skipped rather than fabricated.
func rss_kb() : u64 {
    var p = path::PathBuf.from("/proc/self/statm")
    var rd = fs::read(&p.as_path())
    if(rd is Result.Err) { return 0u64 }
    var Ok(d) = rd else return 0u64
    var i : size_t = 0u
    var ptr = d.data()
    while(i < d.size() && unsafe(ptr[i]) != 32u8) { i = i + 1u }
    while(i < d.size() && unsafe(ptr[i]) == 32u8) { i = i + 1u }
    var pages : u64 = 0u64
    var have = false
    while(i < d.size()) {
        var c = unsafe(ptr[i])
        if(c < 48u8 || c > 57u8) { break }
        pages = pages * 10u64 + (c - 48u8) as u64
        have = true
        i = i + 1u
    }
    if(!have) { return 0u64 }
    return pages * 4u64
}

func long_run_frames() : bool {
    headless_input_reset()
    var warm = SafetyApp { updates : 0u32 }
    var wr = run_headless(&mut warm, options(LONG_RUN_WARMUP))
    headless_input_reset()
    if(wr is Result.Err) { return fail("long-run-warmup") }
    var before = rss_kb()
    var app = SafetyApp { updates : 0u32 }
    var r = run_headless(&mut app, options(LONG_RUN_FRAMES))
    headless_input_reset()
    if(r is Result.Err) { return fail("long-run") }
    if(app.updates == 0u32) { return fail("long-run-updates") }
    var after = rss_kb()
    if(before > 0u64 && after > before && after - before > LONG_RUN_RSS_HEADROOM_KB) {
        return fail("long-run-rss-growth")
    }
    unsafe {
        printf("safety long_run warmup=%u frames=%u updates=%u rss_before_kb=%lu rss_after_kb=%lu\n",
            LONG_RUN_WARMUP, LONG_RUN_FRAMES, app.updates, before as long, after as long)
    }
    return true
}

public func run() : bool {
    if(!fuzz_layout_style()) { return false }
    if(!fuzz_theme_tokens()) { return false }
    if(!fuzz_hit_test()) { return false }
    if(!fuzz_events()) { return false }
    if(!fuzz_font_decode()) { return false }
    if(!fuzz_image_decode()) { return false }
    if(!long_run_frames()) { return false }
    unsafe {
        printf("safety PASS seed_layout=0x%lx iters layout=%u theme=%u hit=%u events=%u font=%u image=%u long_run=%u\n",
            SEED_LAYOUT as long, LAYOUT_ITERS, THEME_ITERS, HIT_ITERS, EVENT_ITERS, FONT_ITERS, IMAGE_ITERS, LONG_RUN_FRAMES)
    }
    return true
}

} // namespace safety_tests
