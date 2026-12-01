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
    if(cs.size()!=14u32){return fail("meta-count")}
    var found_badge=false;var found_div=false;var found_card=false
    var found_text=false;var found_heading=false;var found_label=false;var found_icon=false;var found_image=false
    var found_avatar=false;var found_spacer=false;var found_surface=false;var found_skeleton=false;var found_link=false;var found_code=false
    var i:size_t=0u
    while(i<cs.size()){
        unsafe {
        var c=cs.get_ptr(i)
        if(c.name.equals_with_len("Badge",5u)){found_badge=true;if(c.props.size()!=4u||c.examples.size()<2u||c.required_a11y.size()==0u){return fail("badge-meta")}}
        if(c.name.equals_with_len("Divider",7u)){found_div=true;if(c.props.size()!=3u||c.examples.size()<2u){return fail("divider-meta")}}
        if(c.name.equals_with_len("Card",4u)){found_card=true;if(!c.children||c.props.size()!=4u||c.examples.size()<2u){return fail("card-meta")}}
        if(c.name.equals_with_len("Text",4u)){found_text=true}
        if(c.name.equals_with_len("Heading",7u)){found_heading=true}
        if(c.name.equals_with_len("Label",5u)){found_label=true}
        if(c.name.equals_with_len("Icon",4u)){found_icon=true}
        if(c.name.equals_with_len("Image",5u)){found_image=true}
        if(c.name.equals_with_len("Avatar",6u)){found_avatar=true}
        if(c.name.equals_with_len("Spacer",6u)){found_spacer=true}
        if(c.name.equals_with_len("Surface",7u)){found_surface=true}
        if(c.name.equals_with_len("Skeleton",8u)){found_skeleton=true}
        if(c.name.equals_with_len("Link",4u)){found_link=true}
        if(c.name.equals_with_len("Code",4u)){found_code=true}
        if(c.a11y.role==Role.Unknown && !c.name.equals_with_len("Spacer",6u)){return fail("a11y-role")}
        }
        i=i+1u
    }
    if(!found_badge||!found_div||!found_card||!found_text||!found_heading||!found_label||!found_icon||!found_image||!found_avatar||!found_spacer||!found_surface||!found_skeleton||!found_link||!found_code){return fail("meta-names")}
    var bp=BadgeProps.make("New");if(bp.tone!=BadgeTone.Neutral||bp.size!=BadgeSize.Md){return fail("badge-defaults")}
    var dp=DividerProps.make();if(dp.axis!=DividerAxis.Horizontal||dp.inset){return fail("divider-defaults")}
    var cp=CardProps.make();if(cp.padding!=Space.LG||cp.elevation!=Elevation.Low){return fail("card-defaults")}
    return true
}
func missing_checks() : bool {
    var b=ui_internal::new_view_builder(32u32,200.0f,120.0f);var root=ui_internal::view_root(&b)
    var c=b.column(key("m"),Style.new());b.child(root,c)
    var im=kit_image(&mut b,key("missing_image"),ImageProps.make(ImageSource.Path("missing.png"),"Missing"));b.child(c,im)
    var ic=icon(&mut b,key("missing_icon"),IconProps.make(IconId.zero(),"Missing"));b.child(c,ic)
    // Missing image records a typed diagnostic and renders a safe placeholder; it must not panic.
    if(ui_internal::view_diagnostic_count(&b)==0u32){return fail("missing-image-diagnostic")}
    if(ui_internal::view_node_count(&b)<4u32){return fail("missing-count")}
    return true
}
func builder_checks() : bool {
    var b=ui_internal::new_view_builder(128u32,320.0f,240.0f);var root=ui_internal::view_root(&b)
    var c=card(&mut b,key("card"),CardProps.make("Account"))
    var t=b.text(key("body"),"Body",Style.new().text(TextRole.Body));b.child(c,t)
    var badge_n=badge(&mut b,key("badge"),BadgeProps.make("New",BadgeTone.Primary));b.child(c,badge_n)
    var div=divider(&mut b,key("div"),DividerProps.make());b.child(c,div)
    var tx=kit_text(&mut b,key("text"),TextProps.make("Text"));b.child(c,tx)
    var hd=heading(&mut b,key("heading"),HeadingProps.make("Heading"));b.child(c,hd)
    var lb=label(&mut b,key("label"),LabelProps.make("Label"));b.child(c,lb)
    var ic=icon(&mut b,key("icon"),IconProps.make(IconId.make(1u32),"Icon"));b.child(c,ic)
    var im=kit_image(&mut b,key("image"),ImageProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Image",ImageFit.Cover,64.0f,48.0f));b.child(c,im)
    var av=avatar(&mut b,key("avatar"),AvatarProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Avatar"));b.child(c,av)
    var sp=spacer(&mut b,key("spacer"),SpacerProps.make());b.child(c,sp)
    var su=surface(&mut b,key("surface"),SurfaceProps.make());var stx=b.text(key("surface_text"),"Surface",Style.new().text(TextRole.Body));b.child(su,stx);b.child(c,su)
    var sk=skeleton(&mut b,key("skeleton"),SkeletonProps.make());b.child(c,sk)
    var lk=link(&mut b,key("link"),LinkProps.make("Link","https://example.com"));b.child(c,lk)
    var cd=code(&mut b,key("code"),CodeProps.make("fn()"));b.child(c,cd)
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
        var head=b.row(key("head"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center).justify(Justify.SpaceBetween))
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
        var prim=b.row(key("prim"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Center));var _6=icon(b,key("g_icon"),IconProps.make(IconId.make(1u32),"Settings",Space.LG));b.child(prim,_6);var _7=avatar(b,key("g_avatar"),AvatarProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Ada",40.0f));b.child(prim,_7);var _8=badge(b,key("g_badge"),BadgeProps.make("Primitive",BadgeTone.Success));b.child(prim,_8);b.child(page,prim)
        var txt=b.column(key("txt"),Style.new().width(Dim.Fill()).gap(Space.XS));var _9=heading(b,key("g_heading"),HeadingProps.make("Heading",3u8));b.child(txt,_9);var _10=kit_text(b,key("g_text"),TextProps.make("Token-styled body text with a link and code.",TextRole.Body));b.child(txt,_10);var _11=label(b,key("g_label"),LabelProps.make("Label"));b.child(txt,_11);b.child(page,txt)
        var media=b.row(key("media"),Style.new().gap(Space.MD).align_items(Align.Start));var _12=kit_image(b,key("g_image"),ImageProps.make(ImageSource.Path("lang/tests/ui/fixtures/images/images_light_1x.png"),"Preview",ImageFit.Cover,96.0f,64.0f));b.child(media,_12);var right=b.column(key("media_right"),Style.new().gap(Space.XS));var _13=link(b,key("g_link"),LinkProps.make("Documentation","https://example.com"));b.child(right,_13);var _14=code(b,key("g_code"),CodeProps.make("--focus-width: 2px;"));b.child(right,_14);b.child(media,right);b.child(page,media)
        var su=surface(b,key("g_surface"),SurfaceProps.make(SurfaceTone.Sunken,Space.MD,Radius.MD));var _15=skeleton(b,key("g_skeleton"),SkeletonProps.make(160.0f,10.0f));b.child(su,_15);var _16=spacer(b,key("g_spacer"),SpacerProps.make(Axis.Horizontal,Space.MD));b.child(su,_16);b.child(page,su)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func expected_gallery_hash(name:string_view) : u64 {
    if(name.equals_with_len("gallery_light_1x.png",20u)){return 0xc6e011991b594b13u64}
    if(name.equals_with_len("gallery_light_2x.png",20u)){return 0x236e9bc67d98a791u64}
    if(name.equals_with_len("gallery_dark_1x.png",19u)){return 0xf62f0218331401a6u64}
    if(name.equals_with_len("gallery_dark_2x.png",19u)){return 0xf2dc988aa28a567fu64}
    if(name.equals_with_len("gallery_light_compact_1x.png",28u)){return 0x3a7a5e2abecbb576u64}
    if(name.equals_with_len("gallery_light_compact_2x.png",28u)){return 0xdebc97d5a1a7dc28u64}
    if(name.equals_with_len("gallery_dark_compact_1x.png",27u)){return 0x10a7a92acd445883u64}
    if(name.equals_with_len("gallery_dark_compact_2x.png",27u)){return 0x0d41018cee8c7c4au64}
    return 0u64
}

func render_gallery(name:string_view,dark:bool,compact:bool,scale:float,update:bool) : bool {
    var app=KitApp{dark:dark};var o=Options.make();o.width=480;o.height=560;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/kit_gallery.png");var dir=string("lang/tests/ui/fixtures/kit/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());if(update){out=expected}
    var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return fail("gallery-shot")};var Ok(s)=shot else return false;if(!update && s.hash!=expected_gallery_hash(name)){unsafe{printf("gallery %s got=%llx want=%llx\n",name.data(),s.hash,expected_gallery_hash(name))};return fail("gallery-golden")};return true
}
func gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!render_gallery("gallery_light_1x.png",false,false,1.0f,up)){return false}
    if(!render_gallery("gallery_light_2x.png",false,false,2.0f,up)){return false}
    if(!render_gallery("gallery_dark_1x.png",true,false,1.0f,up)){return false}
    if(!render_gallery("gallery_dark_2x.png",true,false,2.0f,up)){return false}
    if(!render_gallery("gallery_light_compact_1x.png",false,true,1.0f,up)){return false}
    if(!render_gallery("gallery_light_compact_2x.png",false,true,2.0f,up)){return false}
    if(!render_gallery("gallery_dark_compact_1x.png",true,true,1.0f,up)){return false}
    if(!render_gallery("gallery_dark_compact_2x.png",true,true,2.0f,up)){return false}
    return true
}
public func run() : bool {
    if(!catalog_snippets::check()){return false}
    if(!meta_checks()){return false}
    if(!builder_checks()){return false}
    if(!missing_checks()){return false}
    if(!gallery()){return false}
    return true
}
}
