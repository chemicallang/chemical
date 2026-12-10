// P7.8a Media Library example. Local demo; no audio or network.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_media {

const STATE_READY : u8 = 0u8
const STATE_LOADING : u8 = 1u8
const STATE_EMPTY : u8 = 2u8
const STATE_ERROR : u8 = 3u8
const TRACK_TOTAL : u32 = 10000u32
const TRACK_ROW_H : float = 58.0f
const ALBUM_TOTAL : u8 = 6u8

const CMD_SECTION_LIBRARY : u32 = 100u32
const CMD_SECTION_PLAYLIST : u32 = 101u32
const CMD_ALBUM_BASE : u32 = 110u32
const CMD_SEARCH : u32 = 120u32
const CMD_SEARCH_CHANGE : u32 = 121u32
const CMD_SEARCH_CLEAR : u32 = 122u32
const CMD_PLAYPAUSE : u32 = 130u32
const CMD_NEXT : u32 = 131u32
const CMD_PREV : u32 = 132u32
const CMD_SEEK_BACK : u32 = 133u32
const CMD_SEEK_FWD : u32 = 134u32
const CMD_VOL_UP : u32 = 135u32
const CMD_VOL_DOWN : u32 = 136u32
const CMD_PALETTE : u32 = 140u32
const CMD_CONTEXT : u32 = 141u32
const CMD_CLOSE_MENU : u32 = 142u32
const CMD_PLAY_TRACK : u32 = 143u32
const CMD_QUEUE_TRACK : u32 = 144u32
const CMD_FAVORITE : u32 = 145u32
const CMD_MOVE_UP : u32 = 146u32
const CMD_MOVE_DOWN : u32 = 147u32
const CMD_TOAST_CLOSE : u32 = 148u32
const CMD_REFRESH : u32 = 149u32
const CMD_THEME : u32 = 300u32
const CMD_DENSITY : u32 = 310u32
const CMD_SCALE : u32 = 320u32
const CMD_STATE : u32 = 330u32
const CMD_TOGGLE_SIDEBAR : u32 = 340u32
const CMD_TRACK_BASE : u32 = 10000u32

func sk_search() : Key { return key_of("media_search",5u64) }
func sk_palette() : Key { return key_of("media_palette",6u64) }
func sk_palette_search() : Key { return key_of("palette_search",sk_palette().id()) }
func k_playlist() : Key { return key_of("media_playlist",7u64) }
public func k_visualizer() : Key { return key_of("media_visualizer",900000u64) }
func cover_path(i:u8) : string {
    var idx=i
    if(idx>=ALBUM_TOTAL){idx=0u8}
    var rel=string("covers/cover_")
    rel.append_uinteger(idx as ubigint)
    rel.append_view(".png")
    var r=ui_assets::resolve("ui_media",rel.to_view())
    if(r is Result.Ok) { var Ok(p)=r else return string(); return p }
    return string()
}
func album_name(i:u8) : string_view { if(i==0u8){return "Midnight Signals"};if(i==1u8){return "Glass Garden"};if(i==2u8){return "Violet Static"};if(i==3u8){return "Ember Lines"};if(i==4u8){return "Blue Current"};return "Soft Machine" }
func album_artist(i:u8) : string_view { if(i==0u8){return "Nova Fields"};if(i==1u8){return "Mira Sol"};if(i==2u8){return "The Attic"};if(i==3u8){return "Rook & Ash"};if(i==4u8){return "Northbound"};return "Paper Lanterns" }
func track_album_id(id:u32) : u8 { return (id%6u32) as u8 }
func track_title(id:u32) : string { var s=string();s.append_view("Track ");s.append_uinteger((id+1u32) as ubigint);return s }
func track_duration(id:u32) : u32 { return 150u32+(id*17u32)%180u32 }
func duration_text(seconds:u32) : string { var m=seconds/60u32;var s=seconds%60u32;var out=string();out.append_uinteger(m as ubigint);out.append(':');if(s<10u32){out.append('0')};out.append_uinteger(s as ubigint);return out }
func track_matches(id:u32,q:string_view,album_filter:u8) : bool {
    if(album_filter<6u8 && track_album_id(id)!=album_filter){return false}
    if(q.size()==0u){return true}
    var title=track_title(id);var tv=title.to_view();if(tv.contains(&q)){return true}
    var al=album_name(track_album_id(id));if(al.contains(&q)){return true}
    var ar=album_artist(track_album_id(id));if(ar.contains(&q)){return true}
    return false
}
func format_count(v:u64) : string { var s=string();s.append_uinteger(v as ubigint);return s }

@direct_init
public struct MediaApp {
    var section : u8
    var data_state : u8
    var theme_mode : ThemeMode
    var density : Density
    var text_scale : float
    var reduced : bool
    var sidebar_collapsed : bool
    var search_query : string
    var album_filter : u8
    var order : vector<u32>
    var selected_pos : u32
    var playlist_offset : float
    var current_track : u32
    var playing : bool
    var position : u32
    var volume : u32
    var context_open : bool
    var palette_open : bool
    var palette_query : string
    var toast_open : bool
    var toast_text : string
    var status_message : string
    var start_focus : u8
    var command_count : u32
    var last_command : u32

    @make func make() : MediaApp {
        var order=vector<u32>();order.reserve(TRACK_TOTAL);var i:u32=0u32;while(i<TRACK_TOTAL){order.push(i);i=i+1u32}
        return MediaApp{section:0u8,data_state:STATE_READY,theme_mode:ThemeMode.Light,density:Density.Comfortable,text_scale:1.0f,reduced:false,sidebar_collapsed:false,
            search_query:string(),album_filter:255u8,order:order,selected_pos:0u32,playlist_offset:0.0f,current_track:0u32,playing:false,position:42u32,volume:70u32,
            context_open:false,palette_open:false,palette_query:string(),toast_open:false,toast_text:string(),status_message:string(),start_focus:0u8,command_count:0u32,last_command:0u32}
    }
    public func theme_index(&self) : u32 { if(self.theme_mode==ThemeMode.Dark){return 1u32};if(self.theme_mode==ThemeMode.HighContrast){return 2u32};return 0u32 }
    public func scale_index(&self) : u32 { if(self.text_scale>=1.75f){return 2u32};if(self.text_scale>=1.1f){return 1u32};return 0u32 }
    public func make_theme(&self) : Theme { var t=Theme.light();if(self.theme_mode==ThemeMode.Dark){t=Theme.dark()}else if(self.theme_mode==ThemeMode.HighContrast){t=Theme.high_contrast();t.set_color(ColorToken.Selection,Color.rgba(31u8,41u8,55u8,255u8))};t.set_density(self.density);t.set_text_scale(self.text_scale);return t }
    public func apply_theme(&self,ctx:&mut UiCtx) { var t=self.make_theme();ctx.set_theme_mode(self.theme_mode);ctx.set_theme(t);ctx.set_text_scale(self.text_scale) }
    public func step_text_scale(&mut self,direction:i32,ctx:&mut UiCtx) {
        if(direction>0i32){if(self.text_scale<1.1f){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else{if(self.text_scale>1.75f){self.text_scale=1.25f}else{self.text_scale=1.0f}}
        self.apply_theme(ctx)
    }
    public func viewport_height(&self,frame_h:float,frame_w:float) : float { var avail=frame_h-300.0f;if(frame_w<700.0f){avail=avail-120.0f};var n:u32=(avail/TRACK_ROW_H) as u32;if(n<3u32){n=3u32};if(n>8u32){n=8u32};return (n as float)*TRACK_ROW_H-1.0f }
    public func scroll_by(&mut self,dy:float,vp:float) { var max=(self.order.size() as float)*TRACK_ROW_H-vp;if(max<0.0f){max=0.0f};self.playlist_offset=self.playlist_offset-dy;if(self.playlist_offset<0.0f){self.playlist_offset=0.0f};if(self.playlist_offset>max){self.playlist_offset=max} }
    public func rebuild_order(&mut self) { self.order.clear();self.order.reserve(TRACK_TOTAL);var q=self.search_query.to_view();var i:u32=0u32;while(i<TRACK_TOTAL){if(track_matches(i,q,self.album_filter)){self.order.push(i)};i=i+1u32};if(self.order.size()==0u){self.selected_pos=0u32;self.playlist_offset=0.0f}else{if(self.selected_pos>=self.order.size() as u32){self.selected_pos=(self.order.size() as u32)-1u32};self.playlist_offset=table_ensure_visible(self.selected_pos,self.playlist_offset,TRACK_ROW_H,self.viewport_height(900.0f,1440.0f))} }
    public func selected_track(&self) : u32 { if(self.order.size()==0u){return 0u32};var p=self.selected_pos;if(p>=self.order.size() as u32){p=(self.order.size() as u32)-1u32};return self.order.at(p as size_t) }
    public func play_track(&mut self,id:u32) { self.current_track=id;self.position=0u32;self.playing=true;self.status_message=string("Playing locally (simulated).");self.toast_open=true;self.toast_text=string("Now playing ");var t=track_title(id);self.toast_text.append_view(t.to_view()) }
    public func play_album(&mut self,a:u8) { self.album_filter=a;self.rebuild_order();self.section=1u8;var i:u32=0u32;while(i<TRACK_TOTAL){if(track_album_id(i)==a){self.play_track(i);break};i=i+1u32} }
    public func toggle_play(&mut self) { self.playing=!self.playing;self.status_message=string("Transport toggled locally.") }
    public func next_track(&mut self) { self.current_track=(self.current_track+1u32)%TRACK_TOTAL;self.position=0u32;self.playing=true;self.status_message=string("Next track (simulated).") }
    public func prev_track(&mut self) { if(self.current_track==0u32){self.current_track=TRACK_TOTAL-1u32}else{self.current_track=self.current_track-1u32};self.position=0u32;self.playing=true;self.status_message=string("Previous track (simulated).") }
    public func seek(&mut self,delta:i32) { var p=self.position as i64+delta as i64;var dur=track_duration(self.current_track) as i64;if(p<0i64){p=0i64};if(p>dur){p=dur};self.position=p as u32;self.status_message=string("Seek updated.") }
    public func change_volume(&mut self,delta:i32) { var v=self.volume as i64+delta as i64;if(v<0i64){v=0i64};if(v>100i64){v=100i64};self.volume=v as u32;self.status_message=string("Volume updated.") }
    public func move_selection(&mut self,delta:i32) { if(self.order.size()==0u){return};var p=self.selected_pos as i64+delta as i64;if(p<0i64){p=0i64};var n=(self.order.size() as i64)-1i64;if(p>n){p=n};self.selected_pos=p as u32;self.playlist_offset=table_ensure_visible(self.selected_pos,self.playlist_offset,TRACK_ROW_H,self.viewport_height(900.0f,1440.0f)) }
    public func move_track(&mut self,delta:i32) { if(self.order.size()<2u){return};var p=self.selected_pos as i32+delta;if(p<0i32){p=0i32};var last=(self.order.size() as i32)-1i32;if(p>last){p=last};if(p==self.selected_pos as i32){return};var a=self.order.at(self.selected_pos as size_t);var b=self.order.at(p as size_t);self.order.set(self.selected_pos as size_t,b);self.order.set(p as size_t,a);self.selected_pos=p as u32;self.playlist_offset=table_ensure_visible(self.selected_pos,self.playlist_offset,TRACK_ROW_H,self.viewport_height(900.0f,1440.0f));self.status_message=string("Track reordered.") }
    public func open_palette(&mut self,ctx:&mut UiCtx) { self.palette_open=true;self.palette_query=string();ctx.focus(sk_palette_search());var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32) }
    public func dispatch_command(&mut self,id:u32) {
        self.command_count=self.command_count+1u32;self.last_command=id
        if(id==CMD_SECTION_LIBRARY){self.section=0u8}
        else if(id==CMD_SECTION_PLAYLIST){self.section=1u8}
        else if(id>=CMD_ALBUM_BASE && id<CMD_ALBUM_BASE+6u32){self.play_album((id-CMD_ALBUM_BASE) as u8)}
        else if(id==CMD_SEARCH){self.palette_open=true}
        else if(id==CMD_SEARCH_CLEAR){self.search_query=string();self.rebuild_order()}
        else if(id==CMD_PLAYPAUSE){self.toggle_play()}
        else if(id==CMD_NEXT){self.next_track()}
        else if(id==CMD_PREV){self.prev_track()}
        else if(id==CMD_SEEK_BACK){self.seek(-10i32)}
        else if(id==CMD_SEEK_FWD){self.seek(10i32)}
        else if(id==CMD_VOL_UP){self.change_volume(5i32)}
        else if(id==CMD_VOL_DOWN){self.change_volume(-5i32)}
        else if(id==CMD_PALETTE){self.palette_open=true;self.palette_query=string()}
        else if(id==CMD_CLOSE_MENU){self.context_open=false}
        else if(id==CMD_CONTEXT){self.context_open=true}
        else if(id==CMD_PLAY_TRACK){self.play_track(self.selected_track());self.context_open=false}
        else if(id==CMD_QUEUE_TRACK){self.context_open=false;self.status_message=string("Added to local queue.")}
        else if(id==CMD_FAVORITE){self.context_open=false;self.status_message=string("Favorite toggled locally.")}
        else if(id==CMD_MOVE_UP){self.move_track(-1i32);self.context_open=false}
        else if(id==CMD_MOVE_DOWN){self.move_track(1i32);self.context_open=false}
        else if(id==CMD_TOAST_CLOSE){self.toast_open=false}
        else if(id==CMD_REFRESH){self.data_state=STATE_READY;self.rebuild_order();self.status_message=string("Demo library refreshed.")}
        else if(id==CMD_THEME || id==CMD_THEME+1u32 || id==CMD_THEME+2u32){var w=id-CMD_THEME;if(w==0u32){self.theme_mode=ThemeMode.Light}else if(w==1u32){self.theme_mode=ThemeMode.Dark}else{self.theme_mode=ThemeMode.HighContrast}}
        else if(id==CMD_DENSITY || id==CMD_DENSITY+1u32){if(id==CMD_DENSITY){self.density=Density.Comfortable}else{self.density=Density.Compact}}
        else if(id>=CMD_SCALE && id<CMD_SCALE+3u32){var w=id-CMD_SCALE;if(w==0u32){self.text_scale=1.0f}else if(w==1u32){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else if(id>=CMD_STATE && id<CMD_STATE+4u32){self.data_state=(id-CMD_STATE) as u8}
        else if(id==CMD_TOGGLE_SIDEBAR){self.sidebar_collapsed=!self.sidebar_collapsed}
        else if(id>=CMD_TRACK_BASE && id<CMD_TRACK_BASE+TRACK_TOTAL){var tid=id-CMD_TRACK_BASE;var p:u32=0u32;while(p<self.order.size() as u32){if(self.order.at(p as size_t)==tid){self.selected_pos=p;break};p=p+1u32};self.play_track(tid);self.playlist_offset=table_ensure_visible(self.selected_pos,self.playlist_offset,TRACK_ROW_H,self.viewport_height(900.0f,1440.0f))}
        if(self.palette_open && id!=CMD_PALETTE && id!=CMD_SEARCH){self.palette_open=false}
    }
    public func handle_command(&mut self,id:u32,ctx:&mut UiCtx) {
        self.dispatch_command(id)
        if(id==CMD_SEARCH || id==CMD_PALETTE){self.open_palette(ctx)}
        if(id==CMD_SEARCH_CLEAR){var _=ctx.set_text(text_input_edit_key(sk_search()),"")}
        if(id==CMD_THEME || id==CMD_THEME+1u32 || id==CMD_THEME+2u32 || id==CMD_DENSITY || id==CMD_DENSITY+1u32 || (id>=CMD_SCALE && id<CMD_SCALE+3u32)){self.apply_theme(ctx)}
    }
    public func sync_fields(&mut self,ctx:&mut UiCtx) {
        var st=ctx.text_state(text_input_edit_key(sk_search()));if(st is Option.Some){var Some(v)=st else return;var q=string(v.text);if(!q.to_view().equals(&self.search_query.to_view())){self.search_query=q;self.rebuild_order()}}
        var sp=ctx.text_state(text_input_edit_key(sk_palette_search()));if(sp is Option.Some){var Some(p)=sp else return;self.palette_query=string(p.text)}
    }
}

public struct TrackSource { var app:&MediaApp; var width:float }
impl ItemSource for TrackSource {
    func count(&self) : size_t { return self.app.order.size() }
    func key(&self,index:size_t) : Key { return key_of("media_track",self.app.order.at(index) as u64) }
    func extent(&self,index:size_t) : float { return TRACK_ROW_H }
    func item(&self,b:&mut ViewBuilder,index:size_t) : NodeId {
        var id=self.app.order.at(index);var sel=index==self.app.selected_pos as size_t;var bg=ColorToken.Transparent;if(sel){bg=ColorToken.Selection}
        var row=b.row(key_of("media_track",id as u64),Style.new().width(Dim.Px(self.width-2.0f)).height(Dim.Px(TRACK_ROW_H)).padding_all(Space.XS).gap(Space.SM).align_items(Align.Center).background(bg).radius(Radius.SM))
        var num=string();num.append_uinteger((index+1u32) as ubigint);var nt=b.text(key_of("media_num",100000u64+id as u64),num.to_view(),Style.new().width(Dim.Px(34.0f)).height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(row,nt)
        var ai=track_album_id(id);var trtitle=track_title(id);var trtv=trtitle.to_view();var cp=cover_path(ai);var img=b.image(key_of("media_cover",200000u64+id as u64),ImageSource.Path(cp.to_view()),Style.new().width(Dim.Px(36.0f)).height(Dim.Px(36.0f)).radius(Radius.SM).background(ColorToken.SurfaceSunken));b.semantics(img,kit_sem(Role.Image,trtv));b.child(row,img)
        var col=b.column(key_of("media_track_text",300000u64+id as u64),Style.new().width(Dim.Fill()).gap(Space.XXS));var title=trtitle;var tv=trtv;var tt=b.text(key_of("media_title",400000u64+id as u64),tv,Style.new().width(Dim.Fill()).height(Dim.Px(20.0f)).text(TextRole.Label).foreground(ColorToken.OnSurface).text_overflow(TextOverflow.Ellipsis));b.child(col,tt);var artist=album_artist(ai);var at=b.text(key_of("media_artist",500000u64+id as u64),artist,Style.new().height(Dim.Px(18.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(col,at);b.child(row,col)
        var dur=track_duration(id);var dt=duration_text(dur);var dn=b.text(key_of("media_duration",600000u64+id as u64),dt.to_view(),Style.new().width(Dim.Px(48.0f)).height(Dim.Px(20.0f)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(row,dn)
        b.focusable(row,0i32);b.command(row,CommandId.make(CMD_TRACK_BASE+id));b.control_meta(row,ControlMeta.make(ControlKind.Menu,0.0f,0.0f,0.0f,0.0f,true));var sem=kit_sem(Role.ListItem,tv);sem.description=album_name(ai);sem.states.selected=sel;b.semantics(row,sem)
        return row
    }
}

} // namespace ui_media
