// P6.4 real UI benchmark runner.
//
// Every scene is built through the production view -> reconcile -> layout ->
// display -> paint -> raster pipeline in `run_headless` (headless, CPU, fixed
// time, pinned test font). The runner records per-frame wall-clock samples from
// the application's own update callback (called at the end of every frame) and
// the real `FrameStats` counters for the final measured frame. No counter or
// timing value is synthesized.
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public enum BenchScene {
    Empty, Static1k, List100k, Components1k, Chart10k, Chat10k, MediaGrid
}

@direct_init
public struct BenchConfig {
    var scene : BenchScene
    var width : i32
    var height : i32
    var scale : float
    var nodes : u32
    var frames : u32
    var warmup : u32
    var row_height : float
    var font_px : u32
    var text : bool
    var velocity : float
    var seed : u32
    var font_file : string_view
}

// Read-only 100k-row table source. `table_view` asks only for the visible +
// overscan rows, so the benchmark measures the virtualised production path.
@direct_init
public struct BenchRows {
    var total : u32
}

func bench_column_index(column : string_view) : u32 {
    if(column.equals_with_len("release", 7u)) { return 0u32 }
    if(column.equals_with_len("service", 7u)) { return 1u32 }
    if(column.equals_with_len("status", 6u)) { return 2u32 }
    return 3u32
}

func bench_cell_label(column : string_view) : string_view {
    var idx = bench_column_index(column)
    if(idx == 0u32) { return "v2026.12.100000" }
    if(idx == 1u32) { return "api" }
    if(idx == 2u32) { return "Healthy" }
    return "42 ms"
}

impl TableSource for BenchRows {
    func count(&self) : size_t { return self.total as size_t }
    func row_key(&self, index : size_t) : Key { return key_of("bench_row", index as u64) }
    func row_extent(&self, index : size_t) : float { return 28.0f }
    func sort(&mut self, spec : SortSpec) { }
    func filter(&mut self, query : string_view) { }
    func cell(&self, b : &mut ViewBuilder, row : size_t, column : string_view) : NodeId {
        var cidx = bench_column_index(column)
        var k = key_of("bench_cell", ((row as u64) << 8u64) | (cidx as u64))
        var t = b.text(k, bench_cell_label(column),
            Style.new().height(Dim.Px(20.0f)).width(Dim.Fill()) .text(TextRole.Body).foreground(ColorToken.OnSurface) .text_overflow(TextOverflow.Ellipsis))
        return t
    }
}

// Read-only virtual chat source. Only visible + overscan rows are materialised.
@direct_init
public struct BenchChat {
    var total : u32
}

func bench_chat_name(index : size_t) : string_view {
    var m = (index as u32) % 6u32
    if(m == 0u32) { return "Ada" }
    if(m == 1u32) { return "Grace" }
    if(m == 2u32) { return "Linus" }
    if(m == 3u32) { return "Margaret" }
    if(m == 4u32) { return "Alan" }
    return "Barbara"
}

impl ItemSource for BenchChat {
    func count(&self) : size_t { return self.total as size_t }
    func key(&self, index : size_t) : Key { return key_of("bench_chat", index as u64) }
    func extent(&self, index : size_t) : float { return 76.0f }
    func item(&self, b : &mut ViewBuilder, index : size_t) : NodeId {
        var id = index as u64
        var row = b.row(key_of("bench_chat_row", id),
            Style.new().width(Dim.Fill()).height(Dim.Px(72.0f)) .padding_all(Space.SM).gap(Space.SM).align_items(Align.Start))
        var avatar = b.column(key_of("bench_chat_avatar", id),
            Style.new().width(Dim.Px(32.0f)).height(Dim.Px(32.0f)) .radius(Radius.Full).background(ColorToken.Primary))
        b.child(row, avatar)
        var col = b.column(key_of("bench_chat_col", id),
            Style.new().width(Dim.Fill()).gap(Space.XXS))
        var name = b.text(key_of("bench_chat_name", id), bench_chat_name(index),
            Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface))
        b.child(col, name)
        var msg = b.text(key_of("bench_chat_body", id),
            "Deterministic virtualized message body for the chat benchmark scene.",
            Style.new().width(Dim.Fill()).text(TextRole.Body) .foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap))
        b.child(col, msg)
        b.child(row, col)
        return row
    }
}

@direct_init
public struct BenchApp {
    var cfg : BenchConfig
    var offset_y : float
    var now_ms : double
    var frame_idx : u32
    var last_tick : std::chrono::Instant
    var samples : vector<i64>
    var last_stats : FrameStats
    var chart : Chart
    var columns : vector<DataColumn>
}

func bench_card_color(index : u32) : ColorToken {
    var m = index % 4u32
    if(m == 0u32) { return ColorToken.SurfaceRaised }
    if(m == 1u32) { return ColorToken.SurfaceSunken }
    if(m == 2u32) { return ColorToken.Selection }
    return ColorToken.Surface
}

func bench_cover_color(index : u32) : ColorToken {
    var m = index % 6u32
    if(m == 0u32) { return ColorToken.Chart1 }
    if(m == 1u32) { return ColorToken.Chart2 }
    if(m == 2u32) { return ColorToken.Chart3 }
    if(m == 3u32) { return ColorToken.Chart4 }
    if(m == 4u32) { return ColorToken.Chart5 }
    return ColorToken.Chart6
}

func bench_album_label(index : u32) : string_view {
    var m = index % 5u32
    if(m == 0u32) { return "Northern Lights" }
    if(m == 1u32) { return "Paper Cities" }
    if(m == 2u32) { return "Quiet Machines" }
    if(m == 3u32) { return "Signal Bloom" }
    return "Field Notes"
}

public func make_bench_app(cfg : BenchConfig) : BenchApp {
    var columns = vector<DataColumn>()
    columns.push(DataColumn.make("release", "Release", Dim.Px(260.0f), TextAlign.Start, true, false))
    columns.push(DataColumn.make("service", "Service", Dim.Px(180.0f), TextAlign.Start, true, false))
    columns.push(DataColumn.make("status", "Status", Dim.Px(140.0f), TextAlign.Start, true, false))
    columns.push(DataColumn.make("duration", "Latency", Dim.Px(120.0f), TextAlign.End, true, false))

    var chart = Chart.make(ChartKind.Line, "10k sample series", 260.0f)
    if(cfg.scene == BenchScene.Chart10k) {
        var pts = vector<ChartPoint>()
        pts.reserve(cfg.nodes as size_t)
        var i : u32 = 0u32
        while(i < cfg.nodes) {
            var y = 50.0f + ((i * 13u32) % 97u32) as float + ((i % 7u32) as float) * 3.0f
            pts.push(ChartPoint.make(i as float, y))
            i = i + 1u32
        }
        chart.add_series(ChartSeries.make("Synthetic", pts, ColorToken.Chart1))
        chart.set_domain(0.0f, (cfg.nodes - 1u32) as float, 0.0f, 160.0f)
    }

    var app = BenchApp {
        cfg : cfg,
        offset_y : 0.0f,
        now_ms : 0.0,
        frame_idx : 0u32,
        last_tick : std::chrono::Instant.now(),
        samples : vector<i64>(),
        last_stats : headless_zero_stats(),
        chart : chart,
        columns : columns
    }
    app.samples.reserve(cfg.frames as size_t)
    return app
}

func bench_view_empty(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    return root
}

func bench_view_static(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var content = b.wrap(key_of("bench_static_root", 1u64),
        Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).gap(Space.XS).background(ColorToken.Surface))
    b.child(root, content)
    var i : u32 = 0u32
    while(i < app.cfg.nodes) {
        var card = b.column(key_of("bench_static_card", i as u64),
            Style.new().width(Dim.Px(48.0f)).height(Dim.Px(24.0f)).background(bench_card_color(i)).border(Border{width : 1.0f, color : ColorToken.Border}).radius(Radius.SM))
        b.child(content, card)
        i = i + 1u32
    }
    return root
}

func bench_view_table(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).background(ColorToken.Surface))
    var src = BenchRows{total : app.cfg.nodes}
    var vp = app.cfg.height as float - 96.0f
    if(vp < 120.0f) { vp = 120.0f }
    var tp = TableProps.make(app.columns.as_span(), CommandId.make(1000u32),
        app.cfg.row_height, 32.0f, vp, app.offset_y, 0.0f, 0u32, 4u32,
        SelectionMode.Single, "", false, "", false, false, "", "bench_table")
    var tv = table_view(b, key_of("bench_table", 2u64), &src, tp)
    b.child(root, tv)
    return root
}

func bench_view_chat(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).gap(Space.MD).background(ColorToken.Surface))
    var title = b.text(key_of("bench_chat_title", 2u64), "Messages",
        Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface))
    b.child(root, title)
    var src = BenchChat{total : app.cfg.nodes}
    var vp = app.cfg.height as float - 150.0f
    if(vp < 120.0f) { vp = 120.0f }
    var vp_props = VirtualListProps.make(76.0f, vp, app.offset_y, 0u32, 4u32, false, "bench_chat")
    var list = virtual_list_view(b, key_of("bench_chat_list", 3u64), &src, vp_props)
    b.child(root, list)
    return root
}

func bench_view_components(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var content = b.wrap(key_of("bench_components_root", 1u64),
        Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).gap(Space.SM).background(ColorToken.Surface))
    b.child(root, content)
    var i : u32 = 0u32
    while(i < app.cfg.nodes) {
        var k = key_of("bench_component", i as u64)
        var cmd = CommandId.make(i + 1u32)
        if((i % 3u32) == 0u32) {
            var btn = button(b, k, ButtonProps.make("Action", cmd, ButtonVariant.Secondary, ControlSize.Sm))
            b.child(content, btn)
        } else if((i % 3u32) == 1u32) {
            var tg = toggle(b, k, ToggleProps.make("Enabled", cmd, (i % 2u32) == 0u32))
            b.child(content, tg)
        } else {
            var card = b.column(k, Style.new().width(Dim.Px(180.0f)).height(Dim.Px(64.0f)).padding_all(Space.SM).gap(Space.XXS).background(ColorToken.SurfaceRaised).border(Border{width : 1.0f, color : ColorToken.Border}).radius(Radius.MD))
            var t = b.text(key_of("bench_component_text", i as u64), "Component",
                Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface))
            b.child(card, t)
            var d = b.text(key_of("bench_component_detail", i as u64), "Deterministic row",
                Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted))
            b.child(card, d)
            b.child(content, card)
        }
        i = i + 1u32
    }
    return root
}

func bench_view_chart(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).gap(Space.MD).background(ColorToken.Surface))
    var title = b.text(key_of("bench_chart_title", 2u64), "Chart",
        Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface))
    b.child(root, title)
    var cv = chart_view(b, key_of("bench_chart_view", 3u64), &app.chart)
    b.child(root, cv)
    return root
}

func bench_view_media(app : &BenchApp, b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var content = b.wrap(key_of("bench_media_root", 1u64),
        Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.MD).gap(Space.MD).background(ColorToken.Surface))
    b.child(root, content)
    var i : u32 = 0u32
    while(i < app.cfg.nodes) {
        var k = key_of("bench_album", i as u64)
        var card = b.column(k, Style.new().width(Dim.Px(160.0f)).height(Dim.Px(180.0f)).gap(Space.XS).padding_all(Space.XS).background(ColorToken.SurfaceRaised).border(Border{width : 1.0f, color : ColorToken.Border}).radius(Radius.MD))
        var cover = b.column(key_of("bench_cover", i as u64),
            Style.new().width(Dim.Fill()).height(Dim.Px(120.0f)).background(bench_cover_color(i)).radius(Radius.SM))
        b.child(card, cover)
        var title = b.text(key_of("bench_album_title", i as u64), bench_album_label(i),
            Style.new().width(Dim.Fill()).text(TextRole.BodyStrong).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis))
        b.child(card, title)
        var sub = b.text(key_of("bench_album_sub", i as u64), "Various Artists",
            Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).text_overflow(TextOverflow.Ellipsis))
        b.child(card, sub)
        b.child(content, card)
        i = i + 1u32
    }
    return root
}

impl Application for BenchApp {
    func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit, UiError> {
        self.last_tick = std::chrono::Instant.now()
        return Result.Ok<Unit,UiError>(Unit{})
    }

    func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId, UiError> {
        var root = zeroed<NodeId>()
        if(self.cfg.scene == BenchScene.Empty) { root = bench_view_empty(self, b) }
        else if(self.cfg.scene == BenchScene.Static1k) { root = bench_view_static(self, b) }
        else if(self.cfg.scene == BenchScene.List100k) { root = bench_view_table(self, b) }
        else if(self.cfg.scene == BenchScene.Components1k) { root = bench_view_components(self, b) }
        else if(self.cfg.scene == BenchScene.Chart10k) { root = bench_view_chart(self, b) }
        else if(self.cfg.scene == BenchScene.Chat10k) { root = bench_view_chat(self, b) }
        else { root = bench_view_media(self, b) }
        return Result.Ok<NodeId,UiError>(root)
    }

    func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit, UiError> {
        var now = std::chrono::Instant.now()
        var dt = now.duration_since(&self.last_tick).as_micros()
        self.last_tick = now
        if(self.frame_idx >= self.cfg.warmup && self.samples.size() < self.cfg.frames as size_t) {
            // Counters are captured on the first post-warmup frame so they are
            // independent of the number of wall-clock samples requested (the
            // nightly longer sample pass must not move the counter baseline).
            if(self.samples.size() == 0u) { self.last_stats = ctx.stats() }
            self.samples.push(dt)
        }
        self.frame_idx = self.frame_idx + 1u32
        self.now_ms = self.now_ms + 16.0
        if(self.cfg.velocity != 0.0f && (self.cfg.scene == BenchScene.List100k || self.cfg.scene == BenchScene.Chat10k)) {
            self.offset_y = self.offset_y - self.cfg.velocity * 0.016f
            if(self.offset_y < 0.0f) { self.offset_y = 0.0f }
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }

    func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit, UiError> {
        if(self.cfg.scene == BenchScene.Chart10k) { chart_paint(&self.chart, canvas, p) }
        return Result.Ok<Unit,UiError>(Unit{})
    }

    func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

func bench_eq(a : *char, b : *char) : bool {
    unsafe { return strcmp(a, b) == 0 }
}

func bench_parse_u32(arg : *char) : u32 {
    unsafe { return atoi(arg) as u32 }
}

func bench_parse_float(arg : *char) : float {
    unsafe {
        var end = arg as *mut char
        return strtod(arg as *mut char, &raw mut end) as float
    }
}

func bench_scene_name(scene : BenchScene) : string_view {
    if(scene == BenchScene.Empty) { return "empty" }
    if(scene == BenchScene.Static1k) { return "static-1k" }
    if(scene == BenchScene.List100k) { return "list-100k" }
    if(scene == BenchScene.Components1k) { return "components-1k" }
    if(scene == BenchScene.Chart10k) { return "chart-10k" }
    if(scene == BenchScene.Chat10k) { return "chat-10k" }
    return "media-grid"
}

func bench_append_i64(s : &mut string, v : i64) {
    s.append_integer(v as bigint)
}

func bench_append_counters(s : &mut string, st : &FrameStats) {
    s.append_view("{\"build_us\":")
    s.append_double(st.build_us, 3)
    s.append_view(",\"layout_us\":")
    s.append_double(st.layout_us, 3)
    s.append_view(",\"paint_us\":")
    s.append_double(st.paint_us, 3)
    s.append_view(",\"nodes\":")
    s.append_uinteger(st.nodes as ubigint)
    s.append_view(",\"visited\":")
    s.append_uinteger(st.visited as ubigint)
    s.append_view(",\"relaid_out\":")
    s.append_uinteger(st.relaid_out as ubigint)
    s.append_view(",\"layout_nodes\":")
    s.append_uinteger(st.layout_nodes as ubigint)
    s.append_view(",\"commands\":")
    s.append_uinteger(st.commands as ubigint)
    s.append_view(",\"glyphs\":")
    s.append_uinteger(st.glyphs as ubigint)
    s.append_view(",\"paint_bytes\":")
    s.append_uinteger(st.paint_bytes as ubigint)
    s.append_view(",\"frames\":")
    s.append_uinteger(st.settle_frames as ubigint)
    s.append('}')
}

func bench_emit_json(app : &BenchApp, scenario : string_view, scene_hash : string_view,
                     profile : string_view, build : string_view, run_total_us : i64) {
    var s = string()
    s.append_view("{\"scenario\":\"")
    s.append_view(&scenario)
    s.append_view("\",\"profile\":\"")
    s.append_view(&profile)
    s.append_view("\",\"build\":\"")
    s.append_view(&build)
    s.append_view("\",\"renderer\":\"cpu\",\"scene_hash\":\"")
    s.append_view(&scene_hash)
    s.append_view("\",\"frames\":")
    s.append_uinteger(app.cfg.frames as ubigint)
    s.append_view(",\"warmup_frames\":")
    s.append_uinteger(app.cfg.warmup as ubigint)
    s.append_view(",\"run_total_us\":")
    bench_append_i64(&mut s, run_total_us)
    s.append_view(",\"samples_us\":[")
    var i : size_t = 0u
    while(i < app.samples.size()) {
        if(i > 0u) { s.append(',') }
        var v = unsafe(app.samples.get_ptr(i)[0])
        bench_append_i64(&mut s, v)
        i = i + 1u
    }
    s.append_view("],\"counters\":")
    bench_append_counters(&mut s, &app.last_stats)
    s.append_view(",\"scene\":{\"width\":")
    s.append_uinteger(app.cfg.width as ubigint)
    s.append_view(",\"height\":")
    s.append_uinteger(app.cfg.height as ubigint)
    s.append_view(",\"scale\":")
    s.append_float(app.cfg.scale, 3)
    s.append_view(",\"node_count\":")
    s.append_uinteger(app.cfg.nodes as ubigint)
    s.append_view(",\"row_height\":")
    s.append_float(app.cfg.row_height, 3)
    s.append_view(",\"font_px\":")
    s.append_uinteger(app.cfg.font_px as ubigint)
    s.append_view(",\"text\":")
    if(app.cfg.text) { s.append_view("true") } else { s.append_view("false") }
    s.append_view(",\"velocity\":")
    s.append_float(app.cfg.velocity, 3)
    s.append_view(",\"seed\":")
    s.append_uinteger(app.cfg.seed as ubigint)
    s.append_view("},\"runner\":\"ui_bench/1\"}")
    var out = s.data()
    unsafe { printf("%s\n", out) }
}

public func main(argc : int, argv : **char) : int {
    var scenario : string_view = "empty"
    var scene_hash : string_view = ""
    var profile : string_view = "debug_quick-tcc-linux-x86_64"
    var build : string_view = "debug_quick"
    var cfg = BenchConfig {
        scene : BenchScene.Empty,
        width : 960,
        height : 640,
        scale : 1.0f,
        nodes : 0u32,
        frames : 1u32,
        warmup : 0u32,
        row_height : 0.0f,
        font_px : 0u32,
        text : false,
        velocity : 0.0f,
        seed : 0u32,
        font_file : "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    }
    var json = false
    var i = 1
    while(i < argc) {
        var arg = unsafe(argv[i])
        if(bench_eq(arg, "--json")) {
            json = true
        } else if(bench_eq(arg, "--scenario")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --scenario needs a name"); return 2 }
            scenario = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        } else if(bench_eq(arg, "--scene-hash")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --scene-hash needs a value"); return 2 }
            scene_hash = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        } else if(bench_eq(arg, "--profile")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --profile needs a value"); return 2 }
            profile = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        } else if(bench_eq(arg, "--build")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --build needs a value"); return 2 }
            build = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        } else if(bench_eq(arg, "--width")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --width needs a value"); return 2 }
            cfg.width = bench_parse_u32(unsafe(argv[i])) as i32
        } else if(bench_eq(arg, "--height")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --height needs a value"); return 2 }
            cfg.height = bench_parse_u32(unsafe(argv[i])) as i32
        } else if(bench_eq(arg, "--scale")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --scale needs a value"); return 2 }
            cfg.scale = bench_parse_float(unsafe(argv[i]))
        } else if(bench_eq(arg, "--nodes")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --nodes needs a value"); return 2 }
            cfg.nodes = bench_parse_u32(unsafe(argv[i]))
        } else if(bench_eq(arg, "--frames")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --frames needs a value"); return 2 }
            cfg.frames = bench_parse_u32(unsafe(argv[i]))
        } else if(bench_eq(arg, "--warmup")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --warmup needs a value"); return 2 }
            cfg.warmup = bench_parse_u32(unsafe(argv[i]))
        } else if(bench_eq(arg, "--row-height")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --row-height needs a value"); return 2 }
            cfg.row_height = bench_parse_float(unsafe(argv[i]))
        } else if(bench_eq(arg, "--font-px")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --font-px needs a value"); return 2 }
            cfg.font_px = bench_parse_u32(unsafe(argv[i]))
        } else if(bench_eq(arg, "--velocity")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --velocity needs a value"); return 2 }
            cfg.velocity = bench_parse_float(unsafe(argv[i]))
        } else if(bench_eq(arg, "--seed")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --seed needs a value"); return 2 }
            cfg.seed = bench_parse_u32(unsafe(argv[i]))
        } else if(bench_eq(arg, "--text")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --text needs 0|1"); return 2 }
            cfg.text = bench_parse_u32(unsafe(argv[i])) != 0u32
        } else if(bench_eq(arg, "--font")) {
            i = i + 1
            if(i >= argc) { println("ui_bench: --font needs a path"); return 2 }
            cfg.font_file = unsafe(std::string_view.make_no_len(unsafe(argv[i])))
        } else if(bench_eq(arg, "--help")) {
            println("ui_bench --scenario <name> --scene-hash H [--json] [--profile P] [--build B]")
            println("         [--width W --height H --scale S --nodes N --frames F --warmup W]")
            println("         [--row-height R --font-px P --text 0|1 --velocity V --seed S --font PATH]")
            return 0
        } else {
            println("ui_bench: unknown argument")
            return 2
        }
        i = i + 1
    }
    var scene : BenchScene
    if(scenario.equals_with_len("empty", 5u)) { scene = BenchScene.Empty }
    else if(scenario.equals_with_len("static-1k", 9u)) { scene = BenchScene.Static1k }
    else if(scenario.equals_with_len("list-100k", 9u)) { scene = BenchScene.List100k }
    else if(scenario.equals_with_len("components-1k", 13u)) { scene = BenchScene.Components1k }
    else if(scenario.equals_with_len("chart-10k", 9u)) { scene = BenchScene.Chart10k }
    else if(scenario.equals_with_len("chat-10k", 8u)) { scene = BenchScene.Chat10k }
    else if(scenario.equals_with_len("media-grid", 10u)) { scene = BenchScene.MediaGrid }
    else {
        println("ui_bench: unknown scenario (empty|static-1k|list-100k|components-1k|chart-10k|chat-10k|media-grid)")
        return 2
    }
    cfg.scene = scene
    var app = make_bench_app(cfg)
    var opts = Options.make()
    opts.width = cfg.width
    opts.height = cfg.height
    opts.scale = cfg.scale
    opts.headless = true
    opts.fixed_time = true
    opts.theme = ThemeMode.Light
    opts.max_frames = cfg.warmup + cfg.frames
    opts.font_file = cfg.font_file
    var start = std::chrono::Instant.now()
    var r = run_headless(&mut app, opts)
    var total_us = start.elapsed().as_micros()
    if(r is Result.Err) {
        unsafe { printf("ui_bench: run failed\n") }
        return 1
    }
    if(json) {
        bench_emit_json(&app, scenario, scene_hash, profile, build, total_us)
    } else {
        unsafe {
            printf("ui_bench: %s frames=%u samples=%u nodes=%u commands=%u glyphs=%u total_us=%ld\n",
                   scenario.data(), app.cfg.frames, app.samples.size() as u32,
                   app.last_stats.nodes, app.last_stats.commands, app.last_stats.glyphs, total_us)
        }
    }
    return 0
}
