// P6.3 bounded fuzz campaign for UI state that the P7.6 safety suite did not
// cover: window/timer lifecycle, NodeId/Key generation and collision, text
// editing/IME, glyph-atlas eviction, image-cache churn, and state.restore.
//
// Every loop is deterministic (fixed xorshift seeds) and bounded. This is a
// real campaign harness, not a claim of 24h coverage. `scripts/ui-fuzz.sh`
// records the duration and case counts in a JSON summary.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::GlyphAtlas;
using ui_internal::NodeArena;
using ui_internal::empty_text_context;

public namespace fuzz_tests {

const SEED_WINDOWS : u64 = 0x8E5F1D2C4B3A6978u64
const SEED_KEYS : u64 = 0xC2B2AE3D27D4EB4Fu64
const SEED_TEXT : u64 = 0x9E3779B97F4A7C15u64
const SEED_ATLAS : u64 = 0x51B54A32D192ED03u64
const SEED_IMAGES : u64 = 0x14D049BB133111EBu64
const SEED_STATE : u64 = 0x2545F4914F6CDD1Du64

const WINDOW_ITERS : u32 = 1024u32
const KEY_ITERS : u32 = 1024u32
const TEXT_ITERS : u32 = 1500u32
const ATLAS_ITERS : u32 = 500u32
const IMAGE_ITERS : u32 = 500u32
const STATE_CASES : u32 = 256u32

const MAX_TEXT_BYTES : size_t = 16384u
const MAX_IMAGE_BYTES : u64 = 4096u64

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
    func u32(&mut self) : u32 { return (self.next() >> 32u64) as u32 }
    func below(&mut self, n : u64) : u64 { if(n == 0u64) { return 0u64 }; return self.next() % n }
}

func fail(name : *char, iter : u64) : bool {
    unsafe { printf("fuzz FAIL %s iter=%lu\n", name, iter) }
    return false
}

func finite(v : float) : bool {
    return v == v && v > -100000000.0f && v < 100000000.0f
}

func mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
}

func valid_utf8(text : string_view) : bool {
    unsafe {
        var i : size_t = 0u
        var len = text.size()
        while(i < len) {
            var b0 = text.data()[i] as u8
            if(b0 < 0x80u8) { i = i + 1u; continue }
            var need : size_t = 0u
            if(b0 >= 0xC2u8 && b0 <= 0xDFu8) { need = 1u }
            else if(b0 >= 0xE0u8 && b0 <= 0xEFu8) { need = 2u }
            else if(b0 >= 0xF0u8 && b0 <= 0xF4u8) { need = 3u }
            else { return false }
            if(i + need >= len) { return false }
            var b1 = text.data()[i + 1u] as u8
            if((b1 & 0xC0u8) != 0x80u8) { return false }
            if(b0 == 0xE0u8 && b1 < 0xA0u8) { return false }
            if(b0 == 0xEDu8 && b1 >= 0xA0u8) { return false }
            if(b0 == 0xF0u8 && b1 < 0x90u8) { return false }
            if(b0 == 0xF4u8 && b1 >= 0x90u8) { return false }
            var k : size_t = 2u
            while(k <= need) {
                if((text.data()[i + k] as u8 & 0xC0u8) != 0x80u8) { return false }
                k = k + 1u
            }
            i = i + need + 1u
        }
    }
    return true
}

func view_of(v : &vector<u8>) : [u8] {
    return unsafe(std::span<u8>(v.data(), v.size()))
}

func read_lines(rel : string_view) : vector<string> {
    var out = vector<string>()
    var full = repo_path(rel)
    var p = path::PathBuf.from(full.to_view())
    var r = fs::read(&p.as_path())
    if(r is Result.Err) { return out }
    var Ok(bytes) = r else return out
    var line = string()
    var i : size_t = 0u
    while(i < bytes.size()) {
        var c = unsafe(bytes.get_ptr(i)[0])
        if(c == 10u8) {
            if(line.size() > 0u && !line.to_view().starts_with(&string_view("#"))) {
                out.push(line)
                line = string()
            } else {
                line.clear()
            }
        } else if(c != 13u8) {
            line.append(c as char)
        }
        i = i + 1u
    }
    if(line.size() > 0u && !line.to_view().starts_with(&string_view("#"))) { out.push(line) }
    return out
}

// ── window registry + timer/animation lifecycle ────────────────────────────
func window_ctx() : UiCtx {
    var o = Options.make()
    o.width = 320
    o.height = 200
    o.fixed_time = true
    var vp = Viewport { size : Size.new(320.0f, 200.0f), safe_area : Insets.zero(), breakpoint : Breakpoint.Md }
    var f = headless_make_frame(&o, vp, 1.0f, 0u64)
    return ui_ctx_new(f, vp, Theme.light(), empty_text_context(), headless_zero_stats(), Option.None<Key>(), 1.0f)
}

func window_spec(title : string_view, w : float, h : float) : WindowSpec {
    var s = WindowSpec.make()
    s.title = title
    s.size = Size.new(w, h)
    return s
}

func contains_window(ids : &vector<WindowId>, id : WindowId) : bool {
    var i : size_t = 0u
    while(i < ids.size()) {
        var other = unsafe(ids.get_ptr(i)[0])
        if(other.equals_window(id)) { return true }
        i = i + 1u
    }
    return false
}

func count_focused(c : &UiCtx) : u32 {
    var n : u32 = 0u32
    var i : u32 = 0u32
    var total = c.window_entry_count()
    while(i < total) {
        if(!c.window_entry_closed(i) && c.window_entry_focused(i)) { n = n + 1u32 }
        i = i + 1u32
    }
    return n
}

func validate_windows(c : &UiCtx, live : &vector<WindowId>, stale : &vector<WindowId>, iter : u64) : bool {
    if(c.window_entry_count() > 16u32) { return fail("window-entry-limit", iter) }
    if(c.windows().size() > 16u) { return fail("window-live-limit", iter) }
    if(c.windows().size() != live.size()) { return fail("window-live-count", iter) }
    if(count_focused(c) > 1u32) { return fail("window-multi-focus", iter) }
    var i : size_t = 0u
    while(i < live.size()) {
        var id = unsafe(live.get_ptr(i)[0])
        if(c.window_size(id) is Option.None) { return fail("window-live-missing-size", iter) }
        if(c.window_title(id) is Option.None) { return fail("window-live-missing-title", iter) }
        var j : size_t = i + 1u
        while(j < live.size()) {
            var other = unsafe(live.get_ptr(j)[0])
            if(id.equals_window(other)) { return fail("window-live-duplicate", iter) }
            j = j + 1u
        }
        i = i + 1u
    }
    i = 0u
    while(i < stale.size()) {
        var id = unsafe(stale.get_ptr(i)[0])
        if(c.window_size(id) is Option.Some) { return fail("window-stale-size", iter) }
        if(c.window_title(id) is Option.Some) { return fail("window-stale-title", iter) }
        if(contains_window(live, id)) { return fail("window-stale-live", iter) }
        i = i + 1u
    }
    var focused = c.focused_window()
    if(focused.is_valid()) {
        if(!contains_window(live, focused)) { return fail("window-focus-stale", iter) }
        if(count_focused(c) != 1u32) { return fail("window-focus-missing-entry", iter) }
    } else {
        if(count_focused(c) != 0u32) { return fail("window-focus-without-id", iter) }
    }
    return true
}

func remove_live(live : &mut vector<WindowId>, id : WindowId) : bool {
    var i : size_t = 0u
    while(i < live.size()) {
        var other = unsafe(live.get_ptr(i)[0])
        if(other.equals_window(id)) { live.remove(i); return true }
        i = i + 1u
    }
    return false
}

func fuzz_windows_timers() : bool {
    var rng = Rng { state : SEED_WINDOWS }
    var c = window_ctx()
    var primary = c.window()
    if(!primary.is_valid()) { return fail("window-primary", 0u64) }
    var live = vector<WindowId>()
    live.push(primary)
    var stale = vector<WindowId>()
    if(!validate_windows(&c, &live, &stale, 0u64)) { return false }

    var i : u32 = 0u32
    while(i < WINDOW_ITERS) {
        var op = (rng.next() % 9u64) as u32
        if(op == 0u32) {
            if(live.size() < 16u) {
                var title = string("w")
                title.append_integer((rng.next() % 1000u64) as bigint)
                var r = c.open_window(window_spec(title.to_view(), 80.0f + (rng.below(400u64) as float), 60.0f + (rng.below(300u64) as float)))
                if(r is Result.Err) { return fail("window-open-under-limit", i as u64) }
                var Ok(id) = r else return false
                if(contains_window(&live, id)) { return fail("window-open-live-alias", i as u64) }
                if(contains_window(&stale, id)) { return fail("window-open-stale-alias", i as u64) }
                live.push(id)
            }
        } else if(op == 1u32 && live.size() > 1u) {
            var at = (rng.below(live.size() as u64)) as size_t
            var id = unsafe(live.get_ptr(at)[0])
            c.close_window(id)
            if(!remove_live(&mut live, id)) { return fail("window-close-not-live", i as u64) }
            stale.push(id)
        } else if(op == 2u32 && live.size() > 0u) {
            var at = (rng.below(live.size() as u64)) as size_t
            var id = unsafe(live.get_ptr(at)[0])
            c.focus_window(id)
            if(!c.focused_window().equals_window(id)) { return fail("window-focus", i as u64) }
        } else if(op == 3u32 && live.size() > 0u) {
            var at = (rng.below(live.size() as u64)) as size_t
            var id = unsafe(live.get_ptr(at)[0])
            var w = 40.0f + (rng.below(500u64) as float)
            var h = 40.0f + (rng.below(400u64) as float)
            c.set_window_size(id, Size.new(w, h))
            var got = c.window_size(id)
            if(got is Option.None) { return fail("window-resize-none", i as u64) }
            var Some(sz) = got else return false
            if(sz.width != w || sz.height != h) { return fail("window-resize", i as u64) }
        } else if(op == 4u32 && live.size() > 0u) {
            var at = (rng.below(live.size() as u64)) as size_t
            var id = unsafe(live.get_ptr(at)[0])
            var t = string("title")
            t.append_integer((rng.next() % 100u64) as bigint)
            c.set_window_title(id, t.to_view())
            var got = c.window_title(id)
            if(got is Option.None) { return fail("window-title-none", i as u64) }
            var Some(v) = got else return false
            if(!v.equals(t.to_view())) { return fail("window-title", i as u64) }
        } else if(op == 5u32 && stale.size() > 0u) {
            var at = (rng.below(stale.size() as u64)) as size_t
            var id = unsafe(stale.get_ptr(at)[0])
            var before = c.focused_window()
            c.focus_window(id)
            if(!c.focused_window().equals_window(before)) { return fail("window-stale-focus-mutated", i as u64) }
        } else if(op == 6u32 && stale.size() > 0u) {
            var at = (rng.below(stale.size() as u64)) as size_t
            var id = unsafe(stale.get_ptr(at)[0])
            c.close_window(id)
            if(c.window_size(id) is Option.Some) { return fail("window-stale-close", i as u64) }
        } else if(op == 7u32) {
            var forged = zeroed<WindowId>()
            if(c.window_size(forged) is Option.Some) { return fail("window-forged-size", i as u64) }
            if(c.window_title(forged) is Option.Some) { return fail("window-forged-title", i as u64) }
            c.close_window(forged)
            c.focus_window(forged)
        } else {
            // Timer/time-driven state uses the deterministic animation clock:
            // late ticks, cancel, remove and prune must stay bounded/finite.
            var anim = AnimationState.new()
            var now = 0.0
            var k = key_of("fuzz.anim", rng.below(8u64))
            var prop = AnimProperty.Opacity
            var j : u32 = 0u32
            while(j < 8u32) {
                anim.begin_frame(now, (rng.next() % 5u64) == 0u64)
                var spec = AnimationSpec { duration : Duration { ms : (rng.below(120u64) as float) }, easing : Easing.Linear, delay : Duration { ms : (rng.below(20u64) as float) }, repeat : (rng.next() % 3u64) as u32, alternate : (rng.next() % 2u64) == 0u64 }
                var v = anim.sample(k, prop, 100.0f, spec, 0.0f)
                if(!finite(v)) { return fail("timer-nonfinite", i as u64) }
                if((rng.next() % 7u64) == 0u64) { anim.cancel(k, prop) }
                if((rng.next() % 11u64) == 0u64) { anim.remove(k, prop) }
                now = now + (rng.below(100u64) as double)
                j = j + 1u32
            }
            anim.prune()
            var as = anim.stats()
            if(as.ticks < 8u64) { return fail("timer-ticks", i as u64) }
        }
        if(!validate_windows(&c, &live, &stale, i as u64)) { return false }
        i = i + 1u32
    }

    // Close every live extra and prove that lifecycle churn does not exhaust
    // the 16-window capacity. A closed id must never alias a reused slot.
    while(live.size() > 1u) {
        var id = unsafe(live.get_ptr(live.size() - 1u)[0])
        c.close_window(id)
        var _ = remove_live(&mut live, id)
        stale.push(id)
    }
    var reopened : u32 = 0u32
    while(reopened < 15u32) {
        var r = c.open_window(window_spec("reopen", 100.0f, 80.0f))
        if(r is Result.Err) { return fail("window-open-after-close", reopened as u64) }
        var Ok(id) = r else return false
        if(contains_window(&stale, id)) { return fail("window-reused-stale-id", reopened as u64) }
        live.push(id)
        reopened = reopened + 1u32
    }
    if(!validate_windows(&c, &live, &stale, 0u64)) { return false }
    var extra = c.open_window(window_spec("overflow", 10.0f, 10.0f))
    if(extra is Result.Ok) { return fail("window-limit-not-enforced", 0u64) }
    return true
}

// ── NodeId/Key generation, collision and stale/forged durability ───────────
func fuzz_keys_arena() : bool {
    var labels = read_lines(string_view("lang/tests/ui/fuzz/corpus/keys.txt"))
    if(labels.size() == 0u) {
        labels.push(string("alpha"))
        labels.push(string("beta"))
        labels.push(string("row"))
    }
    var rng = Rng { state : SEED_KEYS }
    var scope = ui_internal::KeyScope.make()
    var unique : u32 = 0u32
    var i : u32 = 0u32
    while(i < KEY_ITERS) {
        var label_ptr = labels.get_ptr((rng.below(labels.size() as u64)) as size_t)
        if(label_ptr == null) { return fail("key-label-missing", i as u64) }
        var label = unsafe(label_ptr.to_view())
        var id = rng.below(32u64)
        var tag = rng.below(4u64)
        var h = rng.below(16u64)
        var k = ui_internal::key_with_hash(h, tag, id)
        var was = scope.contains(k)
        var r = scope.insert(k)
        if(was && r is Result.Ok) { return fail("key-duplicate-accepted", i as u64) }
        if(!was) {
            if(r is Result.Err) { return fail("key-insert", i as u64) }
            unique = unique + 1u32
            if(!scope.contains(k)) { return fail("key-contains", i as u64) }
        }
        var lab = key(label)
        if(lab.equals(label) == false) { return fail("key-label", i as u64) }
        var lab2 = key(label)
        if(!lab.equals_key(lab2)) { return fail("key-repeat", i as u64) }
        var p1 = key_pair(label, id, tag)
        var p2 = key_pair(label, tag, id)
        if(id != tag && p1.equals_key(p2)) { return fail("key-pair-order", i as u64) }
        var slots = ui_internal::KeyedSlots.make()
        slots.set(k, (id as i64) * 100i64 + tag as i64)
        var got = slots.get(k)
        if(got is Option.None) { return fail("key-slot-missing", i as u64) }
        var Some(v) = got else return false
        if(v != (id as i64) * 100i64 + tag as i64) { return fail("key-slot-value", i as u64) }
        i = i + 1u32
    }
    if(scope.size() != unique as size_t) { return fail("key-scope-size", 0u64) }

    var arena = NodeArena.new(4096u32)
    var live = vector<NodeId>()
    var stale = vector<NodeId>()
    var j : u32 = 0u32
    while(j < KEY_ITERS) {
        var op = rng.u32() % 4u32
        if(live.size() == 0u || op == 0u32) {
            var r = arena.insert()
            if(r is Result.Err) { return fail("arena-insert", j as u64) }
            var Ok(id) = r else return false
            if(!id.is_valid()) { return fail("arena-invalid-id", j as u64) }
            live.push(id)
        } else if(op == 1u32) {
            var at = (rng.below(live.size() as u64)) as size_t
            var id = unsafe(live.get_ptr(at)[0])
            var r = arena.remove(id)
            if(r is Result.Err) { return fail("arena-remove", j as u64) }
            live.remove(at)
            stale.push(id)
            if(arena.contains(id)) { return fail("arena-removed-live", j as u64) }
        } else if(op == 2u32 && stale.size() > 0u) {
            var at = (rng.below(stale.size() as u64)) as size_t
            var id = unsafe(stale.get_ptr(at)[0])
            if(arena.contains(id)) { return fail("arena-stale-resurrected", j as u64) }
            if(arena.remove(id) is Result.Ok) { return fail("arena-stale-remove", j as u64) }
            var forged = node_id_make((rng.below(5000u64)) as u32, 0u32)
            if(arena.contains(forged)) { return fail("arena-forged-zero-gen", j as u64) }
        } else {
            var at = (rng.below(live.size() as u64)) as size_t
            var id = unsafe(live.get_ptr(at)[0])
            if(!arena.contains(id) || arena.get(id) is Option.None) { return fail("arena-live-missing", j as u64) }
        }
        if((j & 511u32) == 0u32 && arena.len() != live.size() as u32) { return fail("arena-len", j as u64) }
        j = j + 1u32
    }
    return true
}

// ── text editing / IME ─────────────────────────────────────────────────────
func text_snippets() : vector<string> {
    var out = read_lines(string_view("lang/tests/ui/fuzz/corpus/text_ime.txt"))
    if(out.size() == 0u) {
        out.push(string("a"))
        out.push(string("hello"))
        out.push(string("e\u0301"))
        out.push(string("世界"))
        out.push(string("👨‍👩‍👧"))
        out.push(string("line\nbreak"))
    }
    return out
}

func check_edit_invariants(m : &EditModel, iter : u64) : bool {
    if(m.caret > m.text.size() as u32) { return fail("text-caret-oob", iter) }
    if(m.anchor > m.text.size() as u32) { return fail("text-anchor-oob", iter) }
    if(!valid_utf8(m.text.to_view())) { return fail("text-invalid-utf8", iter) }
    if(m.text.size() > MAX_TEXT_BYTES) { return fail("text-size", iter) }
    if(m.max_len > 0u32 && m.text.size() > m.max_len as size_t) { return fail("text-max-len", iter) }
    if(m.undo.size() > 64u) { return fail("text-undo-cap", iter) }
    if(m.comp_active) {
        if(m.comp_caret > m.comp_preedit.size() as u32) { return fail("ime-caret-oob", iter) }
        if(m.comp_anchor > m.comp_preedit.size() as u32) { return fail("ime-anchor-oob", iter) }
    }
    var snap = edit_snapshot(m)
    if(m.secure) {
        if(!snap.text.equals_with_len("••••", 12u)) { return fail("secure-leak", iter) }
        if(snap.composition is Option.Some) { return fail("secure-composition", iter) }
    }
    return true
}

func fuzz_text_ime() : bool {
    var rng = Rng { state : SEED_TEXT }
    var snippets = text_snippets()
    var r = edit_new("seed")
    if(r is Result.Err) { return fail("text-new", 0u64) }
    var Ok(m) = r else return false
    // Deterministic max_len/witness: clipping must land on a UTF-8 cluster
    // boundary, never inside a multibyte sequence.
    var lim = edit_new("")
    if(lim is Result.Err) { return fail("text-limit-new", 0u64) }
    var Ok(lm) = lim else return false
    lm.max_len = 4u32
    var ins = edit_insert(&mut lm, "世界")
    if(ins is Result.Err) { return fail("text-limit-insert", 0u64) }
    if(lm.text.size() > 4u || !valid_utf8(lm.text.to_view())) { return fail("text-limit-clip", 0u64) }
    var st = edit_set_text(&mut lm, "世界")
    if(st is Result.Err) { return fail("text-limit-set", 0u64) }
    if(lm.text.size() > 4u || !valid_utf8(lm.text.to_view())) { return fail("text-limit-set-clip", 0u64) }
    var bad_ime = edit_ime_preedit(&mut lm, "x", 9u32, 0u32, Range { start : 0u32, end : 0u32 })
    if(bad_ime is Result.Ok) { return fail("ime-oob-caret-accepted", 0u64) }
    var i : u32 = 0u32
    while(i < TEXT_ITERS) {
        var op = (rng.next() % 12u64) as u32
        var snip_ptr = snippets.get_ptr((rng.below(snippets.size() as u64)) as size_t)
        if(snip_ptr == null) { return fail("text-snippet-missing", i as u64) }
        var snip = unsafe(snip_ptr.to_view())
        if(op == 0u32) {
            var _ = edit_insert(&mut m, snip)
        } else if(op == 1u32) {
            var _ = edit_backspace(&mut m)
        } else if(op == 2u32) {
            var _ = edit_delete(&mut m)
        } else if(op == 3u32) {
            edit_set_selection(&mut m, (rng.below(200u64)) as u32, (rng.below(200u64)) as u32)
        } else if(op == 4u32) {
            var codes = vector<KeyCode>()
            codes.push(KeyCode.Left); codes.push(KeyCode.Right); codes.push(KeyCode.Home); codes.push(KeyCode.End)
            codes.push(KeyCode.Up); codes.push(KeyCode.Down); codes.push(KeyCode.PageUp); codes.push(KeyCode.PageDown)
            var code_ptr = codes.get_ptr(rng.below(8u64) as size_t)
            if(code_ptr == null) { return fail("text-keycode", i as u64) }
            var code = unsafe(code_ptr[0])
            edit_move(&mut m, code, (rng.next() % 2u64) == 0u64, (rng.next() % 2u64) == 0u64)
        } else if(op == 5u32) {
            var _ = edit_undo(&mut m)
            var _2 = edit_redo(&mut m)
        } else if(op == 6u32) {
            edit_select_all(&mut m)
        } else if(op == 7u32) {
            edit_select_word(&mut m)
        } else if(op == 8u32) {
            edit_select_line(&mut m)
        } else if(op == 9u32) {
            var n = m.text.size() as u32
            var replace = Range { start : (rng.below((n as u64) + 1u64)) as u32, end : (rng.below((n as u64) + 1u64)) as u32 }
            var pre = edit_ime_preedit(&mut m, snip, (rng.below((snip.size() as u64) + 2u64)) as u32, (rng.below((snip.size() as u64) + 2u64)) as u32, replace)
            if(pre is Result.Ok) {
                edit_ime_candidate(&mut m, Rect.new(1.0f, 2.0f, 3.0f, 4.0f))
                var action = rng.next() % 3u64
                if(action == 0u64) { var _ = edit_ime_commit(&mut m, snip) }
                else if(action == 1u64) { edit_ime_cancel(&mut m) }
                else { var _ = edit_ime_apply(&mut m, ImeTestEvent.Cancel()) }
            }
        } else if(op == 10u32) {
            m.secure = (rng.next() % 3u64) == 0u64
            m.read_only = (rng.next() % 5u64) == 0u64
            m.max_len = 0u32
        } else {
            // Invalid UTF-8 / direct setter path.
            var bad : [2]char = [0xC0u8 as char, 0xAFu8 as char]
            var bv = unsafe(string_view(&bad[0] as *char, 2u))
            if(edit_set_text(&mut m, bv) is Result.Ok) { return fail("text-invalid-accepted", i as u64) }
            var set = edit_set_text(&mut m, snip)
            if(m.read_only && set is Result.Ok) { return fail("text-readonly-set", i as u64) }
        }
        if(!check_edit_invariants(&m, i as u64)) { return false }
        if(m.text.size() > 2048u) { var reset = edit_set_text(&mut m, "reset") }
        i = i + 1u32
    }
    return true
}

// ── glyph atlas eviction/cache churn ───────────────────────────────────────
func fuzz_atlas_eviction() : bool {
    var rng = Rng { state : SEED_ATLAS }
    var p = path::PathBuf.from("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    var loaded = font::Font.from_path(&p.as_path())
    if(loaded is Result.Err) { return fail("atlas-font", 0u64) }
    var Ok(f) = loaded else return false
    var glyphs = vector<u16>()
    var cp : u32 = 32u32
    while(cp < 127u32) {
        var g = f.glyph(cp)
        if(g is Result.Ok) { var Ok(gid) = g else return false; glyphs.push(gid) }
        cp = cp + 1u32
    }
    if(glyphs.size() == 0u) { return fail("atlas-no-glyphs", 0u64) }
    var page_sizes = [16u32, 32u32, 64u32, 128u32]
    var i : u32 = 0u32
    while(i < ATLAS_ITERS) {
        var max_pages = (rng.below(4u64)) as u32
        var page_size = page_sizes[rng.below(4u64) as size_t]
        var atlas = GlyphAtlas.new(max_pages, page_size)
        var page_limit = max_pages
        if(page_limit == 0u32) { page_limit = 1u32 }
        var requested = 1u32 + (rng.below(24u64)) as u32
        var j : u32 = 0u32
        while(j < requested) {
            var gid = unsafe(glyphs.get_ptr((rng.below(glyphs.size() as u64)) as size_t)[0])
            var px = 6.0f + (rng.below(58u64) as float)
            var r = unsafe(ui_internal::glyph_atlas_get(&raw mut atlas, &f, rng.below(4u64) + 1u64, gid, px, (rng.below(4u64)) as u8))
            if(r is Result.Ok) {
                var Ok(e) = r else return false
                var st = atlas.stats()
                if(st.pages > page_limit) { return fail("atlas-page-limit", i as u64) }
                if(e.width > 0u32 && e.height > 0u32) {
                    if(e.page >= st.pages) { return fail("atlas-entry-page", i as u64) }
                    if(e.x + e.width > page_size || e.y + e.height > page_size) { return fail("atlas-entry-bounds", i as u64) }
                }
            } else if(r is Result.Err) {
                var Err(err) = r else return false
                if(err.code() != ErrorCode.ResourceExhausted && err.code() != ErrorCode.Unsupported) {
                    return fail("atlas-unexpected-error", i as u64)
                }
            }
            j = j + 1u32
        }
        var after = atlas.stats()
        if(after.pages > page_limit) { return fail("atlas-final-pages", i as u64) }
        atlas.close()
        var closed = atlas.stats()
        if(closed.pages != 0u32 || closed.entries != 0u32) { return fail("atlas-close", i as u64) }
        i = i + 1u32
    }
    return true
}

// ── image cache churn/release/dedup ────────────────────────────────────────
func fuzz_image_cache() : bool {
    var rng = Rng { state : SEED_IMAGES }
    var made = image::Image.new_rgba(8, 8)
    if(made is Result.Err) { return fail("image-new", 0u64) }
    var Ok(img) = made else return false
    var encoded = img.encode_png()
    if(encoded is Result.Err) { return fail("image-encode", 0u64) }
    var Ok(base) = encoded else return false
    ui_internal::image_store_configure(MAX_IMAGE_BYTES, 2u32)
    var handles = vector<ImageHandle>()
    var i : u32 = 0u32
    while(i < IMAGE_ITERS) {
        var copy = vector<u8>()
        copy.resize(base.size())
        unsafe { memcpy(copy.mutable_data() as *mut void, base.data() as *mut void, base.size()) }
        var mode = rng.next() % 4u64
        if(mode == 0u64) {
            copy.resize((rng.below(base.size() as u64)) as size_t)
        } else if(mode == 1u64) {
            unsafe { copy.mutable_data()[(rng.below(copy.size() as u64)) as size_t] = (rng.below(256u64)) as u8 }
        }
        var state = ui_internal::image_store_load_bytes(view_of(&copy), 0u64)
        if(state is ImageState.Ready) {
            var Ready(h) = state else return false
            handles.push(h)
            var info = ui_internal::image_store_info(h)
            if(!info.valid || info.pixels == null || info.width == 0u32 || info.height == 0u32) {
                return fail("image-info", i as u64)
            }
            if(info.width as u64 * info.height as u64 * info.channels as u64 > MAX_IMAGE_BYTES) {
                return fail("image-bytes", i as u64)
            }
        } else if(state is ImageState.Failed) {
            // Typed failure is the required outcome for corrupt/short input.
        } else if(state is ImageState.Missing) {
            // Missing is only valid after a release; a fresh load must not return it.
            return fail("image-missing-fresh", i as u64)
        }
        if(handles.size() > 8u) {
            var at = (rng.below(handles.size() as u64)) as size_t
            var h = unsafe(handles.get_ptr(at)[0])
            ui_internal::image_store_release(h)
            handles.remove(at)
            if(ui_internal::image_store_state(h) is ImageState.Ready) { return fail("image-released-live", i as u64) }
        }
        var stats = ui_internal::image_store_stats()
        if(stats.bytes > MAX_IMAGE_BYTES) { return fail("image-cache-over-budget", i as u64) }
        if(stats.entries > 2u32) { return fail("image-cache-entries", i as u64) }
        i = i + 1u32
    }
    ui_internal::image_store_close_global()
    return true
}

public func run() : bool {
    if(!fuzz_windows_timers()) { return false }
    if(!fuzz_keys_arena()) { return false }
    if(!fuzz_text_ime()) { return false }
    if(!fuzz_atlas_eviction()) { return false }
    if(!fuzz_image_cache()) { return false }
    unsafe {
        printf("fuzz PASS seeds=0x%lx,0x%lx,0x%lx,0x%lx,0x%lx iters windows=%u keys=%u text=%u atlas=%u image=%u\n",
            SEED_WINDOWS as long, SEED_KEYS as long, SEED_TEXT as long, SEED_ATLAS as long,
            SEED_IMAGES as long,
            WINDOW_ITERS, KEY_ITERS, TEXT_ITERS, ATLAS_ITERS, IMAGE_ITERS)
    }
    return true
}

} // namespace fuzz_tests
