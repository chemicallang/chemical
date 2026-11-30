// P2.11 runtime theme switching without restart; no OS query for System.
using std::Option;
using std::Result;
using std::Unit;

public namespace theme_runtime_tests {
@thread_local @never_destructed
var g_dark_views : u32 = 0u32
@thread_local @never_destructed
var g_scaled_views : u32 = 0u32
@thread_local @never_destructed
var g_hc_views : u32 = 0u32
func fail(name : *char) : bool { unsafe { printf("theme-runtime FAIL %s\n", name) }; return false }
func close(a : float, b : float) : bool { var d=a-b;if(d<0.0f){d=-d};return d<0.0001f }
@direct_init
public struct RuntimeThemeApp { var updates : u32 }
impl Application for RuntimeThemeApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        if(frame.theme==ThemeMode.Dark){unsafe{g_dark_views=g_dark_views+1u32}}
        if(frame.theme==ThemeMode.HighContrast){unsafe{g_hc_views=g_hc_views+1u32}}
        if(close(frame.text_scale,1.25f)){unsafe{g_scaled_views=g_scaled_views+1u32}}
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var box=b.row(key("runtime_box"),Style.new().width(Dim.Px(80.0f)).height(Dim.Px(40.0f)).background(ColorToken.Primary));b.child(root,box)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        self.updates=self.updates+1u32
        if(self.updates==1u32){ctx.set_theme_mode(ThemeMode.Dark);ctx.request_view()}
        else if(self.updates==2u32){ctx.set_text_scale(1.25f);ctx.request_view()}
        else if(self.updates==3u32){ctx.set_theme_mode(ThemeMode.HighContrast);ctx.request_view()}
        else if(self.updates==4u32){ctx.request_quit()}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func runtime_switch() : bool {
    unsafe{g_dark_views=0u32;g_scaled_views=0u32;g_hc_views=0u32}
    var app=RuntimeThemeApp{updates:0u32};var o=Options.make();o.width=160;o.height=100;o.headless=true;o.fixed_time=true;o.max_frames=6u32;o.theme=ThemeMode.Light
    var p=path::PathBuf.from("/tmp/ui_theme_runtime.png");var r=run_headless_shot(&mut app,o,p.as_view());if(r is Result.Err){return fail("run")}
    if(unsafe(g_dark_views)==0u32||unsafe(g_scaled_views)==0u32||unsafe(g_hc_views)==0u32){return fail("frames")}
    var rd=fs::read(&p.as_path());if(rd is Result.Err){return fail("read")};var Ok(data)=rd else return false
    var dec=image::Image.from_png(data.as_span());if(dec is Result.Err){return fail("decode")};var Ok(im)=dec else return false
    var px=im.pixels();if(unsafe(px[0])!=0u8||unsafe(px[1])!=0u8||unsafe(px[2])!=0u8||unsafe(px[3])!=255u8){return fail("stale-theme")}
    return true
}
func direct_switches() : bool {
    var t=Theme.light()
    if(t.color(ColorToken.Surface).r!=248u8){return fail("light")}
    var d=Theme.dark();if(d.color(ColorToken.Surface).r!=11u8){return fail("dark")}
    var h=Theme.high_contrast();if(h.color(ColorToken.Surface).r!=0u8||h.color(ColorToken.OnSurface).r!=255u8){return fail("hc")}
    h.set_density(Density.Compact);h.set_text_scale(2.0f)
    if(h.density()!=Density.Compact||!close(h.text_scale(),2.0f)||!close(h.text(TextRole.Body).size,28.0f)){return fail("density-scale")}
    var c=RuntimeThemeApp{updates:0u32}
    var o=Options.make();o.width=40;o.height=40;o.headless=true;o.fixed_time=true;o.max_frames=1u32
    var p=path::PathBuf.from("/tmp/ui_theme_direct.png");var r=run_headless_shot(&mut c,o,p.as_view());if(r is Result.Err){return fail("direct-run")}
    return true
}
public func run() : bool {
    if(!direct_switches()){return false}
    if(!runtime_switch()){return false}
    return true
}
}
