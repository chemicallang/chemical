// P4.1 component framework, metadata, keyed lists and gallery goldens.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace kit_tests {
func fail(name : *char) : bool { unsafe { printf("kit FAIL %s\n", name) }; return false }
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a);var pb=path::PathBuf.from(b);var ra=fs::read(&pa.as_path());var rb=fs::read(&pb.as_path())
    if(ra is Result.Err||rb is Result.Err){return false};var Ok(da)=ra else return false;var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false};var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u};return true
}
func meta_checks() : bool {
    var cs=components()
    if(cs.size()!=3u32){return fail("meta-count")}
    var found_badge=false;var found_div=false;var found_card=false
    var i:size_t=0u
    while(i<cs.size()){
        unsafe {
        var c=cs.get_ptr(i)
        if(c.name.equals_with_len("Badge",5u)){found_badge=true;if(c.props.size()!=4u||c.examples.size()<2u||c.required_a11y.size()==0u){return fail("badge-meta")}}
        if(c.name.equals_with_len("Divider",7u)){found_div=true;if(c.props.size()!=3u||c.examples.size()<2u){return fail("divider-meta")}}
        if(c.name.equals_with_len("Card",4u)){found_card=true;if(!c.children||c.props.size()!=4u||c.examples.size()<2u){return fail("card-meta")}}
        if(c.a11y.role==Role.Unknown){return fail("a11y-role")}
        }
        i=i+1u
    }
    if(!found_badge||!found_div||!found_card){return fail("meta-names")}
    var bp=BadgeProps.make("New");if(bp.tone!=BadgeTone.Neutral||bp.size!=BadgeSize.Md){return fail("badge-defaults")}
    var dp=DividerProps.make();if(dp.axis!=DividerAxis.Horizontal||dp.inset){return fail("divider-defaults")}
    var cp=CardProps.make();if(cp.padding!=Space.LG||cp.elevation!=Elevation.Low){return fail("card-defaults")}
    return true
}
func builder_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,320.0f,240.0f);var root=ui_internal::view_root(&b)
    var c=card(&mut b,key("card"),CardProps.make("Account"))
    var t=b.text(key("body"),"Body",Style.new().text(TextRole.Body));b.child(c,t)
    var badge_n=badge(&mut b,key("badge"),BadgeProps.make("New",BadgeTone.Primary));b.child(c,badge_n)
    var div=divider(&mut b,key("div"),DividerProps.make());b.child(c,div)
    var list=b.column(key("list"),Style.new().gap(Space.XS));b.child(c,list)
    var i:u32=0u32
    while(i<12u32){var n=badge(&mut b,key_of("item",i as u64),BadgeProps.make("Item",BadgeTone.Neutral,BadgeSize.Sm));b.child(list,n);i=i+1u}
    b.child(root,c)
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return fail("builder-diag")}
    if(ui_internal::view_node_count(&b)<20u32){return fail("builder-count")}
    if(!ui_internal::view_has_semantics(&b,c)){return fail("card-semantics")}
    var lbl=ui_internal::view_semantics_label(&b,c);if(lbl is Option.None){return fail("card-label")}
    return true
}
@direct_init
public struct KitApp { var dark : bool }
impl Application for KitApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var page=b.column(key("page"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.MD));b.child(root,page)
        var head=b.row(key("head"),Style.new().gap(Space.SM).align_items(Align.Center))
        var bt=b.text(key("title"),"Component gallery",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(head,bt)
        var badge_n=badge(b,key("head_badge"),BadgeProps.make("P4.1",BadgeTone.Primary));b.child(head,badge_n);b.child(page,head)
        var tones=b.row(key("tones"),Style.new().gap(Space.SM).align_items(Align.Center))
        var _1=badge(b,key("b1"),BadgeProps.make("Neutral",BadgeTone.Neutral));b.child(tones,_1)
        var _2=badge(b,key("b2"),BadgeProps.make("Success",BadgeTone.Success));b.child(tones,_2)
        var _3=badge(b,key("b3"),BadgeProps.make("Warning",BadgeTone.Warning));b.child(tones,_3)
        var _4=badge(b,key("b4"),BadgeProps.make("Danger",BadgeTone.Danger));b.child(tones,_4);b.child(page,tones)
        var c=card(b,key("card"),CardProps.make("Card surface"));b.style(c,Style.new().width(Dim.Fill()));b.child(page,c)
        var body=b.text(key("card_body"),"Token-styled surface with a free-form child slot.",Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(c,body)
        var d=divider(b,key("card_div"),DividerProps.make());b.child(c,d)
        var row=b.row(key("row"),Style.new().gap(Space.SM).align_items(Align.Center));var _5=badge(b,key("card_b"),BadgeProps.make("Keyed list",BadgeTone.Success));b.child(row,_5);b.child(c,row)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func render_gallery(name:string_view,dark:bool,scale:float,update:bool) : bool {
    var app=KitApp{dark:dark};var o=Options.make();o.width=480;o.height=360;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark}
    var out=path::PathBuf.from("/tmp/kit_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected}
    var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("gallery-shot")};if(!update && !same_file(out.as_view(),expected.as_view())){return fail("gallery-golden")};return true
}
func gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!render_gallery("gallery_light_1x.png",false,1.0f,up)){return false}
    if(!render_gallery("gallery_light_2x.png",false,2.0f,up)){return false}
    if(!render_gallery("gallery_dark_1x.png",true,1.0f,up)){return false}
    if(!render_gallery("gallery_dark_2x.png",true,2.0f,up)){return false}
    return true
}
public func run() : bool {
    if(!catalog_snippets::check()){return false}
    if(!meta_checks()){return false}
    if(!builder_checks()){return false}
    if(!gallery()){return false}
    return true
}
}
