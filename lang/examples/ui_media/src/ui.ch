// P7.8a Media Library view and Canvas visualizer.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_media {

func mk(id:u64) : Key { return key_of("media_key",id) }
func input_props(label:string_view,value:string_view,placeholder:string_view,submit:CommandId,change:CommandId,clear:CommandId,test_id:string_view) : TextInputProps {
    return TextInputProps.make(label,value,submit,change,clear,placeholder,"","","","",0u32,false,false,false,false,false,false,false,test_id)
}
func panel(b:&mut ViewBuilder,key:Key,title:string_view,subtitle:string_view) : NodeId {
    var c=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.MD).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG))
    if(title.size()>0u){var t=b.text(key_of("panel_title",key.id()+100000u64),title,Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(c,t)}
    if(subtitle.size()>0u){var st=b.text(key_of("panel_sub",key.id()+200000u64),subtitle,Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(c,st)}
    return c
}
func content_width(bp:Breakpoint,viewport_w:float) : float { var navw=220.0f;if(bp==Breakpoint.Sm){navw=168.0f}else if(bp==Breakpoint.Md){navw=196.0f}else if(bp==Breakpoint.Xl){navw=240.0f};var pad=16.0f;if(bp==Breakpoint.Sm){pad=12.0f};var w=viewport_w-navw-pad*2.0f;if(w<220.0f){w=220.0f};return w }
func (app:&MediaApp) header_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var stack=bp==Breakpoint.Sm || bp==Breakpoint.Md
    var head=b.column(mk(1000u64),Style.new().width(Dim.Fill()).gap(Space.SM));var tr=b.row(mk(1001u64),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Center).gap(Space.MD));var tc=b.column(mk(1002u64),Style.new().width(Dim.Fill()).gap(Space.XXS));var title=string_view("Albums");if(app.section==1u8){title=string_view("Playlist")};var h=b.text(mk(1003u64),title,Style.new().height(Dim.Px(40.0f*app.text_scale)).text(TextRole.H2).foreground(ColorToken.OnSurface));b.child(tc,h);var sub=string();if(app.section==0u8){sub.append_view("Six local albums · real PNG covers")}else{sub.append_view("10,000 local demo tracks · simulated transport")};var st=b.text(mk(1004u64),sub.to_view(),Style.new().width(Dim.Fill()).height(Dim.Px(22.0f*app.text_scale)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(tc,st);b.child(tr,tc)
    var badge_node=b.text(mk(1005u64),"Local audio demo",Style.new().height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));if(stack){b.child(tc,badge_node)}else{b.child(tr,badge_node)};b.child(head,tr)
    var controls=b.row(mk(1006u64),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center));if(stack){controls=b.column(mk(1006u64),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Start))}
    var search=search_field(b,sk_search(),input_props("Search tracks",app.search_query.to_view(),"",CommandId.make(0u32),CommandId.make(CMD_SEARCH_CHANGE),CommandId.make(CMD_SEARCH_CLEAR),"media_search"));b.child(controls,search)
    var br=b.row(mk(1007u64),Style.new().gap(Space.SM).align_items(Align.Center));var pb=button(b,mk(11000u64),ButtonProps.make("Play/Pause",CommandId.make(CMD_PLAYPAUSE),ButtonVariant.Primary,ControlSize.Sm));b.child(br,pb);var pal=button(b,mk(11001u64),ButtonProps.make("Commands",CommandId.make(CMD_PALETTE),ButtonVariant.Secondary,ControlSize.Sm));b.child(br,pal);b.child(controls,br);b.child(head,controls)
    if(app.status_message.size()>0u){var msg=b.text(mk(1010u64),app.status_message.to_view(),Style.new().text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(head,msg)}
    b.child(parent,head)
}
func (app:&MediaApp) album_grid(b:&mut ViewBuilder,parent:NodeId) {
    var c=panel(b,mk(1100u64),"Albums","Choose an album to start a local simulated queue.")
    var grid=b.wrap(mk(1101u64),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start))
    var i:u8=0u8;while(i<ALBUM_TOTAL){var card_key=mk(1200u64+i as u64);var borderw=0.0f;var borderc=ColorToken.Transparent;if(app.album_filter==i){borderw=2.0f;borderc=ColorToken.FocusRing};var card=b.column(card_key,Style.new().width(Dim.Px(158.0f)).gap(Space.XS).padding_all(Space.XS).background(ColorToken.Surface).border(Border{width:borderw,color:borderc}).radius(Radius.MD));var cp=cover_path(i);var img=b.image(mk(1300u64+i as u64),ImageSource.Path(cp.to_view()),Style.new().width(Dim.Px(142.0f)).height(Dim.Px(142.0f)).radius(Radius.MD).background(ColorToken.SurfaceSunken));b.semantics(img,kit_sem(Role.Image,album_name(i)));b.child(card,img);var name=album_name(i);var nt=b.text(mk(1400u64+i as u64),name,Style.new().height(Dim.Px(22.0f)).text(TextRole.Label).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis));b.child(card,nt);var artist=album_artist(i);var at=b.text(mk(1500u64+i as u64),artist,Style.new().height(Dim.Px(18.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).text_overflow(TextOverflow.Ellipsis));b.child(card,at);b.focusable(card,0i32);b.command(card,CommandId.make(CMD_ALBUM_BASE+i as u32));var sem=control_sem(Role.Button,name,false,false,app.album_filter==i);sem.description=artist;b.semantics(card,sem);b.child(grid,card);i=i+1u8}
    b.child(c,grid);b.child(parent,c)
}
func seek_bar(b:&mut ViewBuilder,parent:NodeId,key:Key,pct:float,value_text:string_view) {
    var p=pct;if(p<0.0f){p=0.0f};if(p>100.0f){p=100.0f}
    var track=b.row(key,Style.new().width(Dim.Fill()).min_width(120.0f).height(Dim.Px(8.0f)).background(ColorToken.SurfaceSunken).radius(Radius.Full))
    var fill=b.row(key_of("seek_fill",key.id()),Style.new().width(Dim.Percent(p/100.0f)).height(Dim.Fill()).background(ColorToken.Primary).radius(Radius.Full));b.child(track,fill)
    var sem=kit_sem(Role.ProgressBar,"Playback progress");sem.value=value_text;b.semantics(track,sem);b.child(parent,track)
}
func (app:&MediaApp) now_playing(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var c=panel(b,mk(1600u64),"Now playing","Simulated transport · no audio is played.")
    var ai=track_album_id(app.current_track);var now_title=track_title(app.current_track);var now_tv=now_title.to_view();var cp=cover_path(ai);var cover=b.image(mk(1601u64),ImageSource.Path(cp.to_view()),Style.new().width(Dim.Fill()).height(Dim.Px(150.0f)).radius(Radius.LG).background(ColorToken.SurfaceSunken));b.semantics(cover,kit_sem(Role.Image,now_tv));b.child(c,cover)
    var title=track_title(app.current_track);var tv=title.to_view();var tt=b.text(mk(1602u64),tv,Style.new().width(Dim.Fill()).text(TextRole.H3).foreground(ColorToken.OnSurface).wrap(WrapMode.Wrap));b.child(c,tt)
    var artist=album_artist(ai);var album=album_name(ai);var line=string();var arv=artist;var alv=album;line.append_view(&arv);line.append_view(" · ");line.append_view(&alv);var at=b.text(mk(1603u64),line.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(c,at)
    var dur=track_duration(app.current_track);var ratio=0.0f;if(dur>0u32){ratio=(app.position as float)/(dur as float)};var pct=ratio*100.0f;var ptxt=duration_text(app.position);var pv=ptxt.to_view();seek_bar(b,c,mk(1604u64),pct,pv)
    var seekrow=b.row(mk(1605u64),Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Center));var back=button(b,mk(11002u64),ButtonProps.make("-10s",CommandId.make(CMD_SEEK_BACK),ButtonVariant.Ghost,ControlSize.Sm));b.child(seekrow,back);var fwd=button(b,mk(11003u64),ButtonProps.make("+10s",CommandId.make(CMD_SEEK_FWD),ButtonVariant.Ghost,ControlSize.Sm));b.child(seekrow,fwd);var pt=duration_text(app.position);var dt=duration_text(dur);var ptv=pt.to_view();var dtv=dt.to_view();var time=string();time.append_view(&ptv);time.append_view(" / ");time.append_view(&dtv);var tl=b.text(mk(1608u64),time.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(seekrow,tl);b.child(c,seekrow)
    var transport:NodeId
    if(app.text_scale>1.25f){transport=b.wrap(mk(1609u64),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center).justify(Justify.Center))}else{transport=b.row(mk(1609u64),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center).justify(Justify.Center))}var prev=button(b,mk(11004u64),ButtonProps.make("Prev",CommandId.make(CMD_PREV),ButtonVariant.Secondary,ControlSize.Md));b.child(transport,prev);var play_label=string_view("Play");if(app.playing){play_label=string_view("Pause")};var play=button(b,mk(1611u64),ButtonProps.make(play_label,CommandId.make(CMD_PLAYPAUSE),ButtonVariant.Primary,ControlSize.Md));b.child(transport,play);var next=button(b,mk(11006u64),ButtonProps.make("Next",CommandId.make(CMD_NEXT),ButtonVariant.Secondary,ControlSize.Md));b.child(transport,next);b.child(c,transport)
    var volrow:NodeId
    if(app.text_scale>1.25f){volrow=b.wrap(mk(1613u64),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))}else{volrow=b.row(mk(1613u64),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))}var vl=string("Volume ");vl.append_uinteger(app.volume as ubigint);var vlt=b.text(mk(1614u64),vl.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(volrow,vlt);var vd=button(b,mk(11007u64),ButtonProps.make("-",CommandId.make(CMD_VOL_DOWN),ButtonVariant.Ghost,ControlSize.Sm));b.child(volrow,vd);var vu=button(b,mk(11008u64),ButtonProps.make("+",CommandId.make(CMD_VOL_UP),ButtonVariant.Ghost,ControlSize.Sm));b.child(volrow,vu);b.child(c,volrow)
    var visual=panel(b,mk(1617u64),"Visualizer","CPU waveform · animated while playing.")
    if(b.frame_data.scale>1.0f || b.frame_data.viewport.size.width<900.0f){visualizer_fallback(b,visual)}else{var cv=b.canvas(k_visualizer(),Style.new().width(Dim.Fill()).height(Dim.Px(68.0f)).background(ColorToken.SurfaceSunken).radius(Radius.MD),CanvasId.zero());b.child(visual,cv);if(app.playing && !app.reduced){var spec=AnimationSpec{duration:Duration{ms:900.0f},easing:Easing.Linear,delay:Duration{ms:0.0f},repeat:1000u32,alternate:false};b.animate_spec(cv,AnimProperty.Opacity,1.0f,spec)}};b.child(c,visual);b.child(parent,c)
}
func (app:&MediaApp) playlist_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) : NodeId {
    var c=panel(b,mk(1700u64),"Playlist",playlist_subtitle(app));var vp=app.viewport_height(b.frame_data.viewport.size.height,b.frame_data.viewport.size.width);var src=TrackSource{app:app,width=b.frame_data.viewport.size.width-360.0f};if(b.frame_data.viewport.size.width<700.0f){src=TrackSource{app:app,width:b.frame_data.viewport.size.width-40.0f}}
    var list=virtual_list_view(b,mk(1701u64),&src,VirtualListProps.make(TRACK_ROW_H,vp,app.playlist_offset,app.selected_pos,2u32,false,"media_tracks"));b.style(list,Style.new().clip(true).overflow(Overflow.Clip));b.child(c,list);b.child(parent,c);return c
}
func playlist_subtitle(app:&MediaApp) : string_view { if(app.search_query.size()>0u){return "Filtered local tracks"}return "10,000 tracks · virtualized · local demo" }
func (app:&MediaApp) state_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var pw=content_width(bp,b.frame_data.viewport.size.width);var c=panel(b,mk(1900u64),"Library status","");b.style(c,Style.new().width(Dim.Px(pw)))
    if(app.data_state==STATE_LOADING){var sp=spinner(b,mk(1901u64),SpinnerProps.make(28.0f,"Loading library",FeedbackTone.Info,true));b.child(c,sp);var msg=b.text(mk(1902u64),"Loading local demo covers and tracks…",Style.new().text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(c,msg);var sk=b.row(mk(1903u64),Style.new().width(Dim.Fill()).gap(Space.SM));var s1=skeleton(b,mk(1904u64),SkeletonProps.make(180.0f,100.0f,Radius.MD,"",false));b.child(sk,s1);var s2=skeleton(b,mk(1905u64),SkeletonProps.make(180.0f,100.0f,Radius.MD,"",false));b.child(sk,s2);b.child(c,sk)}
    else if(app.data_state==STATE_EMPTY || (app.data_state==STATE_READY && app.order.size()==0u)){var e=empty_state(b,mk(1906u64),EmptyStateProps.make("No tracks match",CommandId.make(0u32),"Clear the search to restore the local library.","○","","media_empty"));b.child(c,e);var er=b.row(mk(1907u64),Style.new().width(Dim.Fill()).justify(Justify.Center));var ab=button(b,mk(1908u64),ButtonProps.make("Clear search",CommandId.make(CMD_SEARCH_CLEAR),ButtonVariant.Primary,ControlSize.Md));b.child(er,ab);b.child(c,er)}
    else {var e=error_state(b,mk(1909u64),ErrorStateProps.make("Library unavailable",CommandId.make(CMD_REFRESH),"The local demo library returned an error. No network request was made.","","Retry","media_error"));b.child(c,e)}
    b.child(parent,c)
}
func visualizer_fallback(b:&mut ViewBuilder,parent:NodeId) {
    var r=b.row(key_of("media_visualizer_bars",700000u64),Style.new().width(Dim.Fill()).height(Dim.Px(68.0f)).padding_all(Space.XS).gap(Space.XXS).align_items(Align.End).background(ColorToken.SurfaceSunken).radius(Radius.MD))
    var i:u32=0u32
    while(i<28u32){var h=8.0f+((i*17u32)%52u32) as float;var col=ColorToken.Chart1;if(i%3u32==1u32){col=ColorToken.Chart2}else if(i%3u32==2u32){col=ColorToken.Chart4};var bar=b.row(key_of("media_vbar",700001u64+i as u64),Style.new().width(Dim.Fill()).height(Dim.Px(h)).background(col).radius(Radius.XS));b.child(r,bar);i=i+1u32}
    b.child(parent,r)
}
public func (app:&MediaApp) paint_visualizer(canvas:CanvasPaint,p:&mut Painter,now_ms:double) {
    var r=canvas.bounds;if(r.w<=0.0f||r.h<=0.0f){return};var n:u32=28u32;var gap=3.0f;var bw=(r.w-(n as float-1.0f)*gap)/(n as float);if(bw<=1.0f){return};var phase=now_ms/90.0;if(app.reduced){phase=0.0};var i:u32=0u32
    while(i<n){var x=r.x+(i as float)*(bw+gap);var h1=((i*37u32+app.position*7u32)%100u32) as float;var h2=(h1/100.0f)*r.h*0.82f;var pulse=1.0f;if(!app.reduced){var tick:u32=(phase/80.0) as u32;var k=(i+tick)%5u32;var jitter=(k as float)*0.04f;pulse=0.9f+jitter};var hh=h2*pulse;if(hh<2.0f){hh=2.0f};var top=r.y2()-hh;var col=ColorToken.Chart1;if(i%3u32==1u32){col=ColorToken.Chart2}else if(i%3u32==2u32){col=ColorToken.Chart4};p.rounded_rect(Rect.new(x,top,bw,hh),1.5f,p.color(col));i=i+1u32}
    p.line(Point.new(r.x,r.y2()),Point.new(r.x2(),r.y2()),1.0f,p.color(ColorToken.Chart5))
}
impl Application for MediaApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { self.apply_theme(ctx);if(self.start_focus==1u8){ctx.focus(sk_search());var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}else if(self.start_focus==2u8){ctx.focus(key_of("media_track",0u64))}else if(self.start_focus==3u8){ctx.focus(mk(1611u64))}else if(self.start_focus==4u8){ctx.focus(mk(1200u64))};return Result.Ok<Unit,UiError>(Unit{}) }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus){if(ev.key.equals_key(sk_search())){var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}else if(ev.key.equals_key(sk_palette_search())){var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32)}}
        if(ev.kind==EventKind.TextInput || ev.kind==EventKind.KeyDown){self.sync_fields(ctx)}
        if(ev.kind==EventKind.KeyDown){if(ev.modifiers.ctrl&&ev.key_code==KeyCode.K){self.open_palette(ctx)}else if(ev.modifiers.ctrl&&ev.key_code==KeyCode.Equal){self.step_text_scale(1i32,ctx)}else if(ev.modifiers.ctrl&&ev.key_code==KeyCode.Minus){self.step_text_scale(-1i32,ctx)}else if(ev.key_code==KeyCode.Space && ctx.focused_key().is_none()){self.toggle_play()}else if(ev.modifiers.ctrl&&ev.key_code==KeyCode.Right){self.next_track()}else if(ev.modifiers.ctrl&&ev.key_code==KeyCode.Left){self.prev_track()}else if(ev.modifiers.alt&&ev.key_code==KeyCode.Up){self.move_track(-1i32)}else if(ev.modifiers.alt&&ev.key_code==KeyCode.Down){self.move_track(1i32)}else if(ev.modifiers.alt&&ev.key_code==KeyCode.Digit1){self.section=0u8}else if(ev.modifiers.alt&&ev.key_code==KeyCode.Digit2){self.section=1u8}else if(ev.modifiers.ctrl&&ev.modifiers.shift&&ev.key_code==KeyCode.M){self.context_open=true}else if(ev.modifiers.ctrl&&ev.modifiers.shift&&ev.key_code==KeyCode.D){if(self.theme_mode==ThemeMode.Dark){self.theme_mode=ThemeMode.Light}else{self.theme_mode=ThemeMode.Dark};self.apply_theme(ctx)}else if(ev.key_code==KeyCode.Escape){self.context_open=false;self.palette_open=false}else if(!ctx.is_focused(sk_search())){if(ev.key_code==KeyCode.Down){self.move_selection(1i32)}else if(ev.key_code==KeyCode.Up){self.move_selection(-1i32)}else if(ev.key_code==KeyCode.PageDown){self.move_selection(8i32)}else if(ev.key_code==KeyCode.PageUp){self.move_selection(-8i32)}}}
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{self.handle_command(p.id.raw(),ctx)}default=>{}}}
        if(ev.kind==EventKind.Scroll){self.scroll_by(ev.scroll_dy,self.viewport_height(ctx.frame_info().viewport.size.height,ctx.frame_info().viewport.size.width))}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var bp=frame.viewport.breakpoint;var body=b.row(mk(2000u64),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(root,body)
        var items=vector<SidebarItem>();items.push(SidebarItem.make("Albums",CommandId.make(CMD_SECTION_LIBRARY),self.section==0u8,false,0u32,"","media_nav_albums"));items.push(SidebarItem.make("Playlist",CommandId.make(CMD_SECTION_PLAYLIST),self.section==1u8,false,0u32,"10k","media_nav_playlist"));var secs=vector<SidebarSection>();secs.push(SidebarSection.make("Library",items.as_span()));var navw=220.0f;if(bp==Breakpoint.Sm){navw=168.0f}else if(bp==Breakpoint.Md){navw=196.0f}else if(bp==Breakpoint.Xl){navw=240.0f};var sb=sidebar(b,mk(2002u64),SidebarProps.make(self.sidebar_collapsed,secs.as_span(),CommandId.make(CMD_TOGGLE_SIDEBAR),navw,"media_sidebar","Resonance"));b.child(body,sb.root)
        var pad=Space.LG;if(bp==Breakpoint.Sm){pad=Space.MD};var ts=self.text_scale;if(ts<=0.0f){ts=1.0f};var now_w=340.0f*ts;if(ts>1.25f){var avail=content_width(bp,b.frame_data.viewport.size.width);var now_cap=avail*0.58f;if(now_w>now_cap){now_w=now_cap};if(now_w<300.0f){now_w=300.0f}}
        var main:NodeId;var surface:NodeId
        // P6.6b: HiDPI/device scale also needs the scroll path so transport and
        // volume controls remain reachable by keyboard at a small viewport.
        if(ts>1.25f || frame.scale>1.0f){
            main=b.scroll(mk(2001u64),Style.new().width(Dim.Fill()).height(Dim.Fill()),Axis.Vertical)
            // P6.6b: constrain the scrolled surface to the viewport content
            // width. A Fill column inside a ScrollView sizes to its widest
            // child, so the album wrap never wrapped and off-screen cards were
            // unreachable by keyboard.
            var surface_w=content_width(bp,frame.viewport.size.width)
            surface=b.column(mk(2003u64),Style.new().width(Dim.Px(surface_w)).padding_all(pad).gap(Space.SM));b.child(main,surface);b.child(body,main)
        }else{
            main=b.column(mk(2001u64),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pad).gap(Space.SM));surface=main;b.child(body,main)
        }
        self.header_view(b,surface,bp)
        var menu_anchor=root
        if(self.data_state==STATE_READY && self.order.size()>0u){if(self.section==0u8){var content=b.row(mk(1800u64),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.MD));if(bp==Breakpoint.Sm || bp==Breakpoint.Md || frame.viewport.size.width<1000.0f){content=b.column(mk(1800u64),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.MD))};var albums=b.column(mk(1102u64),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.SM));self.album_grid(b,albums);b.child(content,albums);var now=b.column(mk(1802u64),Style.new().width(Dim.Px(now_w)).gap(Space.SM));self.now_playing(b,now,bp);b.child(content,now);b.child(surface,content)}else{var content=b.row(mk(1801u64),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.MD));if(bp==Breakpoint.Sm || bp==Breakpoint.Md || frame.viewport.size.width<1000.0f){content=b.column(mk(1801u64),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.MD))};var left=b.column(mk(1702u64),Style.new().width(Dim.Fill()).height(Dim.Fill()));var pl=self.playlist_view(b,left,bp);menu_anchor=pl;b.child(content,left);var now=b.column(mk(1803u64),Style.new().width(Dim.Px(now_w)).gap(Space.SM));self.now_playing(b,now,bp);b.child(content,now);b.child(surface,content)}}else{self.state_view(b,surface,bp)}
        if(self.context_open){var entries=vector<MenuEntry>();entries.push(MenuEntry.Item(MenuItemProps.make("Play track",CommandId.make(CMD_PLAY_TRACK),"Space",0u32,false,false,false,"media_menu_play")));entries.push(MenuEntry.Item(MenuItemProps.make("Queue track",CommandId.make(CMD_QUEUE_TRACK),"",0u32,false,false,false,"media_menu_queue")));entries.push(MenuEntry.Item(MenuItemProps.make("Favorite",CommandId.make(CMD_FAVORITE),"",0u32,false,false,false,"media_menu_fav")));entries.push(MenuEntry.Separator());entries.push(MenuEntry.Item(MenuItemProps.make("Move up",CommandId.make(CMD_MOVE_UP),"Alt+Up")));entries.push(MenuEntry.Item(MenuItemProps.make("Move down",CommandId.make(CMD_MOVE_DOWN),"Alt+Down")));var mn=menu(b,mk(2100u64),MenuProps.make(menu_anchor,true,entries.as_span(),CommandId.make(CMD_CLOSE_MENU),0u32,220.0f,OverlayPlacement.BottomStart,"media_context"));if(mn.is_valid()){b.child(root,mn)}}
        if(self.toast_open){var toasts=vector<ToastData>();toasts.push(ToastData.make(self.toast_text.to_view(),"Local demo only.",ToastTone.Success,"",CommandId.make(0u32),CommandId.make(CMD_TOAST_CLOSE),7000u32,frame.now_ms,false,"media_toast"));var th=toast_host(b,mk(2101u64),ToastHostProps.make(toasts.as_span(),3u32,OverlayPlacement.TopEnd,"media_toast_host"));if(th.is_valid()){b.child(root,th)}}
        if(self.palette_open){var pcs=vector<PaletteCommand>();pcs.push(PaletteCommand.make("Albums",CommandId.make(CMD_SECTION_LIBRARY),"Library","Alt+1"));pcs.push(PaletteCommand.make("Playlist",CommandId.make(CMD_SECTION_PLAYLIST),"Library","Alt+2"));pcs.push(PaletteCommand.make("Play/Pause",CommandId.make(CMD_PLAYPAUSE),"Transport","Space"));pcs.push(PaletteCommand.make("Next",CommandId.make(CMD_NEXT),"Transport","Ctrl+Right"));pcs.push(PaletteCommand.make("Previous",CommandId.make(CMD_PREV),"Transport","Ctrl+Left"));pcs.push(PaletteCommand.make("Refresh library",CommandId.make(CMD_REFRESH),"Actions"));pcs.push(PaletteCommand.make("Show loading",CommandId.make(CMD_STATE+1u32),"Demo state"));pcs.push(PaletteCommand.make("Show empty",CommandId.make(CMD_STATE+2u32),"Demo state"));pcs.push(PaletteCommand.make("Show error",CommandId.make(CMD_STATE+3u32),"Demo state"));var pal=command_palette(b,sk_palette(),CommandPaletteProps.make(true,self.palette_query.to_view(),pcs.as_span(),root,0u32,420.0f,OverlayPlacement.Center,"media_palette"));if(pal.is_valid()){b.child(root,pal)}}
        return Result.Ok<NodeId,UiError>(root)
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { if(canvas.key.equals_key(k_visualizer())){self.paint_visualizer(canvas,p,frame.now_ms)};return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}

} // namespace ui_media
