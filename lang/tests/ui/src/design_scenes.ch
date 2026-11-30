// P2.11 primitive-composed design conformance scenes. No Stage 4 components.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace design_scenes {

func fail(name : *char) : bool { unsafe { printf("design-scene FAIL %s\n", name) }; return false }
func same_file(a : &path::Path, b : &path::Path) : bool {
    var ra=fs::read(a);var rb=fs::read(b);if(ra is Result.Err||rb is Result.Err){return false}
    var Ok(da)=ra else return false;var Ok(db)=rb else return false
    var ia=image::Image.from_png(da.as_span());var ib=image::Image.from_png(db.as_span());if(ia is Result.Err||ib is Result.Err){return false}
    var Ok(aa)=ia else return false;var Ok(bb)=ib else return false
    if(aa.width()!=bb.width()||aa.height()!=bb.height()||aa.channels()!=bb.channels()){return false}
    var ap=aa.pixels();var bp=bb.pixels();var n=(aa.width() as size_t)*(aa.height() as size_t)*(aa.channels() as size_t)
    var i:size_t=0u;while(i<n){if(unsafe(ap[i])!=unsafe(bp[i])){return false};i=i+1u};return true
}
func assert_font() : string_view { return "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf" }
func avatar_path() : string_view { return "lang/tests/ui/fixtures/images/images_light_1x.png" }

func nav_item(b : &mut ViewBuilder, parent : NodeId, k : Key, label : string_view, active : bool) {
    var bg=ColorToken.Transparent;var fg=ColorToken.OnSurfaceMuted
    if(active){bg=ColorToken.Primary;fg=ColorToken.OnPrimary}
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var row=b.row(k,Style.new().height(Dim.Px(30.0f*ts)).padding_all(Space.SM).gap(Space.SM).align_items(Align.Center).background(bg).radius(Radius.SM).foreground(fg))
    var dot=b.row(key_of("dot",k.id()),Style.new().width(Dim.Px(8.0f)).height(Dim.Px(8.0f)).radius(Radius.Full).background(fg));b.child(row,dot)
    var t=b.text(key_of("txt",k.id()),label,Style.new().height(Dim.Px(30.0f*ts)).text(TextRole.Label).foreground(fg));b.child(row,t)
    b.child(parent,row)
}
func title_block_role(b : &mut ViewBuilder, parent : NodeId, k : Key, title : string_view, sub : string_view, role : TextRole) {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var c=b.column(k,Style.new().gap(Space.XXS))
    var th=44.0f*ts;if(role!=TextRole.H1){th=30.0f*ts}
    var h=b.text(key_of("h",k.id()),title,Style.new().height(Dim.Px(th)).text(role).foreground(ColorToken.OnSurface));b.child(c,h)
    var s=b.text(key_of("s",k.id()),sub,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,s)
    b.child(parent,c)
}
func title_block(b : &mut ViewBuilder, parent : NodeId, k : Key, title : string_view, sub : string_view) {
    title_block_role(b,parent,k,title,sub,TextRole.H1)
}
func button(b : &mut ViewBuilder, parent : NodeId, k : Key, label : string_view, primary : bool) {
    var bg=ColorToken.Secondary;var fg=ColorToken.OnSecondary
    if(primary){bg=ColorToken.Primary;fg=ColorToken.OnPrimary}
    var st=Style.new().padding(Insets.all(10.0f)).gap(Space.XS).align_items(Align.Center).justify(Justify.Center).background(bg).radius(Radius.MD).foreground(fg)
    if(!primary){st=st.border(Border{width:1.0f,color:ColorToken.Border})}
    var r=b.row(k,st)
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var t=b.text(key_of("bt",k.id()),label,Style.new().height(Dim.Px(30.0f*ts)).text(TextRole.Label).foreground(fg).width(Dim.Fill()).text_align(TextAlign.Center));b.child(r,t)
    b.child(parent,r)
}
func field(b : &mut ViewBuilder, parent : NodeId, k : Key, label : string_view, value : string_view) {
    var c=b.column(k,Style.new().gap(Space.XXS).grow(1.0f))
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var l=b.text(key_of("fl",k.id()),label,Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,l)
    var box=b.row(key_of("ff",k.id()),Style.new().padding(Insets.all(10.0f)).background(ColorToken.Surface).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.SM))
    var v=b.text(key_of("fv",k.id()),value,Style.new().height(Dim.Px(30.0f*b.frame_data.text_scale)).text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(box,v);b.child(c,box)
    b.child(parent,c)
}
func card(b : &mut ViewBuilder, parent : NodeId, k : Key, width : Dim, grow : float) : NodeId {
    var c=b.column(k,Style.new().width(width).grow(grow).padding_all(Space.LG).gap(Space.SM).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG).shadow(Elevation.Low))
    b.child(parent,c);return c
}
func card_title(b : &mut ViewBuilder, card : NodeId, k : Key, title : string_view, note : string_view) {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var r=b.row(k,Style.new().height(Dim.Px(34.0f*ts)).justify(Justify.SpaceBetween).align_items(Align.Center).gap(Space.SM))
    var t=b.text(key_of("ct",k.id()),title,Style.new().height(Dim.Px(34.0f*ts)).text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(r,t)
    if(note.size()>0u){var n=b.text(key_of("cn",k.id()),note,Style.new().height(Dim.Px(34.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(r,n)}
    b.child(card,r)
}
func chip(b : &mut ViewBuilder, parent : NodeId, k : Key, label : string_view, token : ColorToken) {
    var fg=ColorToken.OnPrimary
    if(token==ColorToken.Secondary){fg=ColorToken.OnSecondary}else if(token==ColorToken.Success){fg=ColorToken.OnSuccess}else if(token==ColorToken.Danger){fg=ColorToken.OnDanger}else if(token==ColorToken.Warning){fg=ColorToken.OnWarning}
    var r=b.row(k,Style.new().padding(Insets.all(4.0f)).background(token).radius(Radius.XS))
    var t=b.text(key_of("cht",k.id()),label,Style.new().height(Dim.Px(20.0f*b.frame_data.text_scale)).text(TextRole.Caption).foreground(fg));b.child(r,t);b.child(parent,r)
}
func metric(b : &mut ViewBuilder, parent : NodeId, k : Key, label : string_view, value : string_view, delta : string_view, token : ColorToken) {
    var c=card(b,parent,k,Dim.Fill(),1.0f)
    var l=b.text(key_of("ml",k.id()),label,Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,l)
    var v=b.text(key_of("mv",k.id()),value,Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(c,v)
    var d=b.text(key_of("md",k.id()),delta,Style.new().text(TextRole.Caption).foreground(token));b.child(c,d)
    var bars=b.row(key_of("mb",k.id()),Style.new().height(Dim.Px(26.0f)).gap(Space.XXS).align_items(Align.End).justify(Justify.Start))
    var i:u32=0u32;while(i<9u32){var h=6.0f+(i%4u32) as float*5.0f;var br=b.row(key_of("bar",((k.id()<<8u64)|(i as u64))),Style.new().width(Dim.Px(5.0f)).height(Dim.Px(h)).background(token).radius(Radius.XS));b.child(bars,br);i=i+1u}
    b.child(c,bars)
}
func rowline(b : &mut ViewBuilder, parent : NodeId, k : Key, label : string_view, value : string_view, token : ColorToken) {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var r=b.row(k,Style.new().height(Dim.Px(30.0f*ts)).padding(Insets.all(4.0f)).gap(Space.SM).align_items(Align.Center).justify(Justify.SpaceBetween))
    var l=b.text(key_of("rl",k.id()),label,Style.new().height(Dim.Px(26.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(r,l)
    var v=b.text(key_of("rv",k.id()),value,Style.new().height(Dim.Px(26.0f*ts)).text(TextRole.Caption).foreground(token));b.child(r,v);b.child(parent,r)
}
func toggle(b : &mut ViewBuilder, parent : NodeId, k : Key, on : bool) {
    var bg=ColorToken.Secondary;var j=Justify.Start;if(on){bg=ColorToken.Primary;j=Justify.End}
    var t=b.row(k,Style.new().width(Dim.Px(36.0f)).height(Dim.Px(20.0f)).radius(Radius.Full).background(bg).padding(Insets.all(2.0f)).justify(j))
    var knob=b.row(key_of("knob",k.id()),Style.new().width(Dim.Px(16.0f)).height(Dim.Px(16.0f)).radius(Radius.Full).background(ColorToken.OnPrimary));b.child(t,knob);b.child(parent,t)
}
func settings_scene(b : &mut ViewBuilder, root : NodeId) {
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var shell=b.row(key("settings_shell"),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.None));b.child(root,shell)
    var side=b.column(key("settings_side"),Style.new().width(Dim.Px(240.0f)).height(Dim.Px(800.0f)).padding_all(Space.LG).gap(Space.XS).background(ColorToken.SurfaceSunken));b.child(shell,side)
    var brand=b.row(key("brand"),Style.new().gap(Space.SM).align_items(Align.Center).padding(Insets.all(4.0f)))
    var logo=b.row(key("logo"),Style.new().width(Dim.Px(28.0f)).height(Dim.Px(28.0f)).radius(Radius.SM).background(ColorToken.Primary));b.child(brand,logo)
    var bt=b.text(key("brand_t"),"Chemical",Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(brand,bt);b.child(side,brand)
    var search=b.row(key("search"),Style.new().width(Dim.Fill()).padding(Insets.all(8.0f)).background(ColorToken.Surface).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.SM));var st=b.text(key("search_t"),"Search workspace...",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(search,st);b.child(side,search)
    var nav=b.column(key("settings_nav"),Style.new().gap(Space.XXS).padding(Insets.all(2.0f)));b.child(side,nav)
    nav_item(b,nav,key("nav_overview"),"Overview",false);nav_item(b,nav,key("nav_profile"),"Profile & settings",true);nav_item(b,nav,key("nav_notify"),"Notifications",false);nav_item(b,nav,key("nav_security"),"Security",false)
    var content=b.column(key("settings_content"),Style.new().width(Dim.Px(1000.0f)).height(Dim.Fill()).padding_all(Space.XL).gap(Space.LG));b.child(shell,content)
    var head=b.row(key("settings_head"),Style.new().justify(Justify.SpaceBetween).align_items(Align.Center).gap(Space.LG))
    title_block(b,head,key("settings_title"),"Settings","Manage your profile, workspace preferences and security.")
    var actions=b.row(key("settings_actions"),Style.new().gap(Space.SM));button(b,actions,key("discard"),"Discard",false);button(b,actions,key("save"),"Save changes",true);b.child(head,actions);b.child(content,head)
    var banner=b.row(key("saved"),Style.new().padding_all(Space.MD).gap(Space.SM).align_items(Align.Center).background(ColorToken.Selection).radius(Radius.MD));chip(b,banner,key("saved_chip"),"Saved",ColorToken.Success);var sv=b.text(key("saved_t"),"All changes are saved. Last updated 2 minutes ago.",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(banner,sv);b.child(content,banner)
    var cards=b.row(key("settings_cards"),Style.new().width(Dim.Fill()).gap(Space.LG).align_items(Align.Start))
    var left=card(b,cards,key("profile_card"),Dim.Px(650.0f),0.0f);card_title(b,left,key("profile_title"),"Profile","Verified");var prow=b.row(key("profile_row"),Style.new().width(Dim.Fill()).gap(Space.LG));field(b,prow,key("display_name"),"Display name","Ada Chen");field(b,prow,key("email"),"Email","ada@chemical.dev");b.child(left,prow)
    var prow2=b.row(key("profile_row2"),Style.new().width(Dim.Fill()).gap(Space.LG));field(b,prow2,key("role"),"Role","Owner");field(b,prow2,key("timezone"),"Time zone","America/Los_Angeles");b.child(left,prow2)
    var right=b.column(key("settings_right"),Style.new().width(Dim.Px(300.0f)).gap(Space.LG));b.child(cards,right)
    var appearance=card(b,right,key("appearance_card"),Dim.Px(300.0f),0.0f);card_title(b,appearance,key("appearance_t"),"Appearance","");var theme_row=b.row(key("theme_row"),Style.new().gap(Space.XS));var sw1=b.row(key("sw1"),Style.new().width(Dim.Px(34.0f)).height(Dim.Px(34.0f)).background(ColorToken.Surface).border(Border{width:2.0f,color:ColorToken.Primary}).radius(Radius.SM));b.child(theme_row,sw1);var sw2=b.row(key("sw2"),Style.new().width(Dim.Px(34.0f)).height(Dim.Px(34.0f)).background(ColorToken.Primary).radius(Radius.SM));b.child(theme_row,sw2);var sw3=b.row(key("sw3"),Style.new().width(Dim.Px(34.0f)).height(Dim.Px(34.0f)).background(ColorToken.OnSurface).radius(Radius.SM));b.child(theme_row,sw3);b.child(appearance,theme_row)
    rowline(b,appearance,key("density"),"Density","Comfortable",ColorToken.OnSurface)
    var motion=b.row(key("motion"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center));var mt=b.text(key("motion_t"),"Reduced motion",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurface));b.child(motion,mt);toggle(b,motion,key("motion_toggle"),false);b.child(appearance,motion)
    var security=card(b,right,key("security_card"),Dim.Px(300.0f),0.0f);card_title(b,security,key("security_t"),"Security","Strong");rowline(b,security,key("twofa"),"Two-factor authentication","Enabled",ColorToken.Success);rowline(b,security,key("sessions"),"Active sessions","3 devices",ColorToken.OnSurfaceMuted)
    b.child(content,cards)
    var danger=b.row(key("danger"),Style.new().width(Dim.Px(966.0f)).padding_all(Space.LG).gap(Space.MD).align_items(Align.Center).justify(Justify.SpaceBetween).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Danger}).radius(Radius.LG));title_block_role(b,danger,key("danger_t"),"Danger zone","These actions cannot be undone.",TextRole.H3);button(b,danger,key("leave"),"Leave workspace",true);b.child(content,danger)
}

func dashboard_scene(b : &mut ViewBuilder, root : NodeId) {
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var shell=b.column(key("dash_shell"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.XL).gap(Space.LG));b.child(root,shell)
    var head=b.row(key("dash_head"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center));title_block(b,head,key("dash_title"),"Dashboard","Release health across 12 services, refreshed 40 seconds ago.");var acts=b.row(key("dash_actions"),Style.new().gap(Space.SM));button(b,acts,key("export"),"Export",false);button(b,acts,key("alert"),"New alert",true);b.child(head,acts);b.child(shell,head)
    var tabs=b.row(key("tabs"),Style.new().gap(Space.XS).align_items(Align.Center));nav_item(b,tabs,key("tab_all"),"All services",true);nav_item(b,tabs,key("tab_web"),"Web",false);nav_item(b,tabs,key("tab_workers"),"Workers",false);nav_item(b,tabs,key("tab_data"),"Data",false);b.child(shell,tabs)
    var metrics=b.row(key("metrics"),Style.new().width(Dim.Fill()).gap(Space.LG).align_items(Align.Stretch));metric(b,metrics,key("m1"),"Requests","2.84M","+12.4% vs. yesterday",ColorToken.Success);metric(b,metrics,key("m2"),"p95 latency","184ms","-8.1% within budget",ColorToken.Success);metric(b,metrics,key("m3"),"Error rate","0.42%","+0.06% 3 new signatures",ColorToken.Danger);metric(b,metrics,key("m4"),"Deploy success","98.7%","+1.2% 42 releases",ColorToken.Success);b.child(shell,metrics)
    var main=b.row(key("dash_main"),Style.new().width(Dim.Px(1000.0f)).gap(Space.LG).align_items(Align.Start));var releases=card(b,main,key("releases_card"),Dim.Px(640.0f),0.0f);card_title(b,releases,key("releases_t"),"Recent releases","Production / Last 24h")
    rowline(b,releases,key("rel_h"),"Service / Version","Status / Deployed",ColorToken.OnSurfaceMuted)
    rowline(b,releases,key("rel1"),"edge-router v2.14.3","Healthy   12 min ago",ColorToken.Success);rowline(b,releases,key("rel2"),"auth-api v8.2.0","Healthy   38 min ago",ColorToken.Success);rowline(b,releases,key("rel3"),"worker-pool v5.9.1","Canary   1 hr ago",ColorToken.Warning);rowline(b,releases,key("rel4"),"search-index v1.21.4","Healthy   2 hr ago",ColorToken.Success);rowline(b,releases,key("rel5"),"billing v3.7.2","Rolled back   3 hr ago",ColorToken.Danger);rowline(b,releases,key("rel6"),"notifications v4.0.0","Healthy   4 hr ago",ColorToken.Success)
    var right=b.column(key("dash_right"),Style.new().width(Dim.Px(340.0f)).gap(Space.LG));b.child(main,right)
    b.child(shell,main)
    var chart=card(b,right,key("chart_card"),Dim.Fill(),0.0f);card_title(b,chart,key("chart_t"),"Request volume","2.84M total")
    var plot=b.row(key("plot_frame"),Style.new().width(Dim.Px(300.0f)).height(Dim.Px(152.0f)).background(ColorToken.SurfaceSunken).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.SM));var cv=b.canvas(key("chart"),Style.new().width(Dim.Px(300.0f)).height(Dim.Px(150.0f)),CanvasId.zero());b.child(plot,cv);b.child(chart,plot)
    var xaxis=b.row(key("xaxis"),Style.new().width(Dim.Px(300.0f)).justify(Justify.SpaceBetween).align_items(Align.Center));var x0=b.text(key("x0"),"00:00",Style.new().height(Dim.Px(18.0f*b.frame_data.text_scale)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(xaxis,x0);var x1=b.text(key("x1"),"12:00",Style.new().height(Dim.Px(18.0f*b.frame_data.text_scale)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(xaxis,x1);var x2=b.text(key("x2"),"24:00",Style.new().height(Dim.Px(18.0f*b.frame_data.text_scale)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(xaxis,x2);b.child(chart,xaxis)
    var yinfo=b.text(key("yinfo"),"Requests per 5 min · p95 184ms",Style.new().height(Dim.Px(18.0f*b.frame_data.text_scale)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(chart,yinfo)
    var activity=card(b,right,key("activity_card"),Dim.Fill(),0.0f);card_title(b,activity,key("activity_t"),"Activity","Live");var a1=b.row(key("act1"),Style.new().gap(Space.SM).align_items(Align.Center));var im1=b.image_ex(key("act_im1"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(24.0f)).height(Dim.Px(24.0f)).radius(Radius.Full));b.child(a1,im1);var at1=b.text(key("act_t1"),"Mina Lee promoted v2.14.3",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(a1,at1);b.child(activity,a1)
    var a2=b.row(key("act2"),Style.new().gap(Space.SM).align_items(Align.Center));var im2=b.image_ex(key("act_im2"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(24.0f)).height(Dim.Px(24.0f)).radius(Radius.Full));b.child(a2,im2);var at2=b.text(key("act_t2"),"Jon Rivera opened an incident",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(a2,at2);b.child(activity,a2)
}

func chat_scene(b : &mut ViewBuilder, root : NodeId) {
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var shell=b.row(key("chat_shell"),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(root,shell)
    var side=b.column(key("chat_side"),Style.new().width(Dim.Px(230.0f)).height(Dim.Px(800.0f)).padding_all(Space.LG).gap(Space.XS).background(ColorToken.SurfaceSunken));b.child(shell,side)
    var search=b.row(key("chat_search"),Style.new().width(Dim.Fill()).padding(Insets.all(8.0f)).background(ColorToken.Surface).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.SM));b.child(side,search)
    var st=b.text(key("chat_search_t"),"Search messages...",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(search,st)
    var ch=b.text(key("channels"),"CHANNELS",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(side,ch)
    nav_item(b,side,key("ch_design"),"# design-system",true);nav_item(b,side,key("ch_releases"),"# releases",false);nav_item(b,side,key("ch_random"),"# random",false)
    var dm=b.text(key("dms"),"DIRECT MESSAGES",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(side,dm);nav_item(b,side,key("dm_mina"),"Mina Lee",false);nav_item(b,side,key("dm_jon"),"Jon Rivera",false)
    var main=b.column(key("chat_main"),Style.new().width(Dim.Px(790.0f)).height(Dim.Fill()));b.child(shell,main)
    var head=b.row(key("chat_head"),Style.new().width(Dim.Fill()).padding_all(Space.LG).justify(Justify.SpaceBetween).align_items(Align.Center));var ht=b.row(key("chat_ht"),Style.new().gap(Space.SM).align_items(Align.Center));var h1=b.text(key("chat_h1"),"# design-system",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(ht,h1);chip(b,ht,key("members"),"24 members",ColorToken.Secondary);b.child(head,ht);var hb=b.row(key("chat_hb"),Style.new().gap(Space.SM));button(b,hb,key("threads"),"Threads",false);button(b,hb,key("invite"),"Invite",true);b.child(head,hb);b.child(main,head)
    var stream=b.column(key("stream"),Style.new().width(Dim.Fill()).height(Dim.Px(600.0f)).padding_all(Space.LG).gap(Space.LG).overflow(Overflow.Clip));b.child(main,stream)
    var m1=b.row(key("msg1"),Style.new().gap(Space.SM).align_items(Align.Start));var av1=b.image_ex(key("av1"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(32.0f)).height(Dim.Px(32.0f)).radius(Radius.Full));b.child(m1,av1);var mc1=b.column(key("mc1"),Style.new().width(Dim.Fill()).gap(Space.XXS).grow(1.0f));var mh1=b.row(key("mh1"),Style.new().height(Dim.Px(22.0f*b.frame_data.text_scale)).gap(Space.SM).align_items(Align.Center));var mn1=b.text(key("mn1"),"Mina Lee",Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(mh1,mn1);var mt1=b.text(key("mt1"),"10:42",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(mh1,mt1);b.child(mc1,mh1);var body1=b.text(key("body1"),"The token sheet is ready for review. I used the exact spacing scale for the dashboard cards and one semantic token for the chart color.",Style.new().width(Dim.Px(740.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(mc1,body1);b.child(m1,mc1);b.child(stream,m1)
    var m2=b.row(key("msg2"),Style.new().gap(Space.SM).align_items(Align.Start));var av2=b.image_ex(key("av2"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(32.0f)).height(Dim.Px(32.0f)).radius(Radius.Full));b.child(m2,av2);var mc2=b.column(key("mc2"),Style.new().width(Dim.Fill()).gap(Space.XXS).grow(1.0f));var mh2=b.row(key("mh2"),Style.new().height(Dim.Px(22.0f*b.frame_data.text_scale)).gap(Space.SM).align_items(Align.Center));var mn2=b.text(key("mn2"),"Jon Rivera",Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(mh2,mn2);var mt2=b.text(key("mt2"),"10:44",Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(mh2,mt2);b.child(mc2,mh2);var body2=b.text(key("body2"),"Focus rings are 2px with a 2px offset. High contrast raises the ring to 3px while keeping token roles unchanged.",Style.new().width(Dim.Px(740.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(mc2,body2);b.child(m2,mc2);b.child(stream,m2)
    var m3=b.row(key("msg3"),Style.new().gap(Space.SM).align_items(Align.Start));var av3=b.image_ex(key("av3"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(32.0f)).height(Dim.Px(32.0f)).radius(Radius.Full));b.child(m3,av3);var mc3=b.column(key("mc3"),Style.new().width(Dim.Fill()).gap(Space.XXS).grow(1.0f));var mh3=b.row(key("mh3"),Style.new().height(Dim.Px(22.0f*b.frame_data.text_scale)).gap(Space.SM).align_items(Align.Center));var mn3=b.text(key("mn3"),"Priya Nair",Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(mh3,mn3);b.child(mc3,mh3);var body3=b.text(key("body3"),"One request: show the compact density next to comfortable in the token sheet, so reviewers do not mix the two scales.",Style.new().width(Dim.Px(740.0f)).text(TextRole.Body).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(mc3,body3);b.child(m3,mc3);b.child(stream,m3)
    var composer=b.row(key("composer"),Style.new().width(Dim.Px(790.0f)).padding_all(Space.LG).gap(Space.SM).align_items(Align.Center).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}));var input=b.row(key("composer_input"),Style.new().grow(1.0f).padding_all(Space.SM).background(ColorToken.Surface).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.SM));var it=b.text(key("composer_t"),"Message #design-system",Style.new().text(TextRole.Body).foreground(ColorToken.OnSurfaceFaint));b.child(input,it);b.child(composer,input);button(b,composer,key("send"),"Send",true);b.child(main,composer)
    var members=b.column(key("members"),Style.new().width(Dim.Px(240.0f)).height(Dim.Px(800.0f)).padding_all(Space.LG).gap(Space.SM).background(ColorToken.SurfaceSunken));b.child(shell,members)
    var mh=b.text(key("members_h"),"MEMBERS  24",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceFaint));b.child(members,mh)
    var mr1=b.row(key("member1"),Style.new().height(Dim.Px(32.0f)).gap(Space.SM).align_items(Align.Center));var mi1=b.image_ex(key("member_i1"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(24.0f)).height(Dim.Px(24.0f)).radius(Radius.Full));b.child(mr1,mi1);var mtt1=b.text(key("member_t1"),"Mina Lee",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(mr1,mtt1);b.child(members,mr1)
    var mr2=b.row(key("member2"),Style.new().height(Dim.Px(32.0f)).gap(Space.SM).align_items(Align.Center));var mi2=b.image_ex(key("member_i2"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(24.0f)).height(Dim.Px(24.0f)).radius(Radius.Full));b.child(mr2,mi2);var mtt2=b.text(key("member_t2"),"Jon Rivera",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(mr2,mtt2);b.child(members,mr2)
    var mr3=b.row(key("member3"),Style.new().height(Dim.Px(32.0f)).gap(Space.SM).align_items(Align.Center));var mi3=b.image_ex(key("member_i3"),ImageSource.Path(avatar_path()),ImageFit.Cover,ImageFilter.Bilinear,NineSlice.none(),Style.new().width(Dim.Px(24.0f)).height(Dim.Px(24.0f)).radius(Radius.Full));b.child(mr3,mi3);var mt3=b.text(key("member_t3"),"Priya Nair",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(mr3,mt3);b.child(members,mr3)
    var thread=card(b,members,key("thread_card"),Dim.Px(208.0f),0.0f);card_title(b,thread,key("thread_t"),"Threads","3 open");var tht=b.text(key("thread_body"),"P0.4 token review · due today",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(thread,tht)
}

func type_scale_scene(b : &mut ViewBuilder, root : NodeId) {
    b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var c=b.column(key("type_scale"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.XL).gap(Space.SM));b.child(root,c)
    var h=b.row(key("type_head"),Style.new().height(Dim.Px(52.0f*ts)).align_items(Align.Center));var ht=b.text(key("type_title"),"Type scale and spacing",Style.new().text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(h,ht);b.child(c,h)
    var roles:[8]TextRole=[TextRole.H2,TextRole.H3,TextRole.H4,TextRole.Body,TextRole.BodyStrong,TextRole.Label,TextRole.Caption,TextRole.Code]
    var names:[8]string_view=["H2 24/32","H3 20/28","H4 16/24","Body 14/20","BodyStrong 14/20","Label 13/18","Caption 12/16","Code 13/20"]
    var i:size_t=0u
    while(i<8u){var r=b.row(key_of("type_row",i as u64),Style.new().width(Dim.Fill()).height(Dim.Px(56.0f*ts)).gap(Space.LG).align_items(Align.Center).background(ColorToken.SurfaceRaised).padding_all(Space.MD).radius(Radius.SM));var l=b.text(key_of("type_label",i as u64),names[i],Style.new().width(Dim.Px(180.0f)).height(Dim.Px(56.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(r,l);var t=b.text(key_of("type_text",i as u64),names[i],Style.new().height(Dim.Px(56.0f*ts)).text(roles[i]).foreground(ColorToken.OnSurface));b.child(r,t);var sw=b.row(key_of("type_sw",i as u64),Style.new().width(Dim.Px(120.0f*ts)).height(Dim.Px(28.0f*ts)).background(ColorToken.Primary).radius(Radius.SM));b.child(r,sw);b.child(c,r);i=i+1u}
}

func build_scene(app_scene : u8, b : &mut ViewBuilder) : Result<NodeId,UiError> {
    var root=ui_internal::view_root(b)
    if(app_scene==0u8){settings_scene(b,root)}else if(app_scene==1u8){dashboard_scene(b,root)}else if(app_scene==2u8){chat_scene(b,root)}else{type_scale_scene(b,root)}
    return Result.Ok<NodeId,UiError>(root)
}

@direct_init
public struct SceneApp { var scene : u8 }
impl Application for SceneApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var r=build_scene(self.scene,b)
        return r
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> {
        if(canvas.key.equals_key(key("chart"))) {
            var theme=Theme.light();if(frame.theme==ThemeMode.Dark){theme=Theme.dark()}else if(frame.theme==ThemeMode.HighContrast){theme=Theme.high_contrast()}
            var stops=vector<GradientStop>();stops.push(GradientStop{offset:0.0f,color:theme.color(ColorToken.Chart1)});stops.push(GradientStop{offset:1.0f,color:theme.color(ColorToken.Chart6)})
            p.gradient_rect(canvas.bounds,Gradient.Linear(Point.new(canvas.bounds.x,canvas.bounds.y),Point.new(canvas.bounds.x2(),canvas.bounds.y),stops))
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func variant_theme(mode : ThemeMode, density : Density, scale : float) : Theme {
    var t=Theme.light()
    if(mode==ThemeMode.Dark){t=Theme.dark()}else if(mode==ThemeMode.HighContrast){t=Theme.high_contrast()}
    t.set_density(density);t.set_text_scale(scale);return t
}
func render_one(scene : u8, name : string, mode : ThemeMode, density : Density, scale : float, w : i32, h : i32, update : bool) : bool {
    var out=string("lang/tests/ui/fixtures/design/");out.append_view(&name.to_view());out.append_view(".png")
    var dest=path::PathBuf.from(out.to_view());var tmp=path::PathBuf.from("/tmp/ui_design_scene.png");var target=tmp;if(update){target=dest}
    var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.theme=mode;o.theme_override=Option.Some<Theme>(variant_theme(mode,density,scale));o.font_size_scale=scale;o.font_file=assert_font()
    var app=SceneApp{scene:scene};var shot=run_headless_shot(&mut app,o,target.as_view());if(shot is Result.Err){var Err(e)=shot else return false;unsafe{printf("render fail scene=%d code=%d\n",scene as int,e.code() as int)};return fail("render")};var Ok(s)=shot else return false;if(!update && s.hash != design_hashes::expected(name.to_view())){return fail("golden")};return true
}
func layout_contract() : bool {
    var fs=ui_internal::text_font_set_new()
    if(!ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")){return false}
    var tc=ui_internal::text_context_from_set(&raw mut fs);var theme=Theme.light()
    var b=ui_internal::new_view_builder(32u32,400.0f,400.0f);var root=ui_internal::view_root(&b)
    var c=b.column(key("c"),Style.new().width(Dim.Px(300.0f)).gap(Space.XXS));b.child(root,c)
    var l=b.text(key("label"),"Display name",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,l)
    var box=b.row(key("box"),Style.new().height(Dim.Px(30.0f)).background(ColorToken.Surface));b.child(c,box)
    var ls=ui_internal::new_layout_state(32u32);var lc=ui_internal::new_layout_context(tc,400.0f,400.0f);var _=ui_internal::layout_run(&mut ls,&b,&lc,&theme)
    var rl=ui_internal::layout_rect_for_key(&ls,key("label"));var rb=ui_internal::layout_rect_for_key(&ls,key("box"))
    if(rl is Option.None||rb is Option.None){fs.close();return false}
    var Some(a)=rl else return false;var Some(z)=rb else return false
    fs.close()
    if(a.h < 19.0f){return false}
    if(z.y < a.y + a.h){return false}
    return true
}
public func run_design_scenes() : bool {
    if(!layout_contract()){return false}
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!render_one(3u8,string("type_scale_light"),ThemeMode.Light,Density.Comfortable,1.0f,1280,800,up)){return false}
    if(!render_one(3u8,string("type_scale_dark_125"),ThemeMode.Dark,Density.Comfortable,1.25f,1280,900,up)){return false}
    if(!render_one(3u8,string("type_scale_high_contrast_2x"),ThemeMode.HighContrast,Density.Comfortable,2.0f,1600,1400,up)){return false}
    var s:u8=0u8
    while(s<3u8){
        var n=string("settings");if(s==1u8){n=string("dashboard")}else if(s==2u8){n=string("chat")}
        if(!render_one(s,n_view(n.to_view(),"_light"),ThemeMode.Light,Density.Comfortable,1.0f,1280,800,up)){return false}
        if(!render_one(s,n_view(n.to_view(),"_dark"),ThemeMode.Dark,Density.Comfortable,1.0f,1280,800,up)){return false}
        if(!render_one(s,n_view(n.to_view(),"_high_contrast"),ThemeMode.HighContrast,Density.Comfortable,1.0f,1280,800,up)){return false}
        if(!render_one(s,n_view(n.to_view(),"_light_compact"),ThemeMode.Light,Density.Compact,1.0f,1280,800,up)){return false}
        s=s+1u8
    }
    return true
}
func n_view(a : string_view, b : string_view) : string { var s=string();s.append_view(&a);s.append_view(&b);return s }
}
