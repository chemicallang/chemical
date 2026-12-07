// P4.8 virtual list, table and tree tests.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace data_tests {
@thread_local
var g_item_calls:u32=0u32
@thread_local
var g_cell_calls:u32=0u32
func tfail(name:*char):bool{unsafe{printf("table FAIL %s\n",name)};return false}
func mods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}}
public struct BigList { var n:size_t }
impl ItemSource for BigList {
    func count(&self):size_t{return self.n}
    func key(&self,index:size_t):Key{return key_of("list_row",index as u64)}
    func item(&self,b:&mut ViewBuilder,index:size_t):NodeId{unsafe{g_item_calls=g_item_calls+1u32};var n=b.row(key_of("list_item",index as u64),Style.new().width(Dim.Fill()).height(Dim.Px(28.0f)));var t=b.text(key_of("list_text",index as u64),"Row",Style.new().text(TextRole.Body));b.child(n,t);return n}
    func extent(&self,index:size_t):float{return 28.0f}
}
public struct BigTable { var n:size_t }
impl TableSource for BigTable {
    func count(&self):size_t{return self.n}
    func row_key(&self,index:size_t):Key{return key_of("table_row",index as u64)}
    func row_extent(&self,index:size_t):float{return 32.0f}
    func cell(&self,b:&mut ViewBuilder,row:size_t,col:string_view):NodeId{unsafe{g_cell_calls=g_cell_calls+1u32};var s=string("Row ");s.append_uinteger(row as ubigint);var t=b.text(key_of(col,row as u64), s.to_view(), Style.new().text(TextRole.Body));return t}
    func sort(&mut self,spec:SortSpec){ }
    func filter(&mut self,query:string_view){ }
}
// P7.4a fixed-pane probe: pinned id column + two scrollable Px columns.
public struct PinnedTable { var n:size_t }
impl TableSource for PinnedTable {
    func count(&self):size_t{return self.n}
    func row_key(&self,index:size_t):Key{return key_of("pin_row",index as u64)}
    func row_extent(&self,index:size_t):float{return 32.0f}
    func cell(&self,b:&mut ViewBuilder,row:size_t,col:string_view):NodeId{
        unsafe{g_cell_calls=g_cell_calls+1u32}
        var cid:u64=2u64
        if(col.equals("id")){cid=0u64}else if(col.equals("name")){cid=1u64}
        var s=string();s.append_view(&col);s.append_uinteger(row as ubigint)
        var t=b.text(key_of("pin_cell",((row as u64)<<8u64)|cid),s.to_view(),Style.new().height(Dim.Px(20.0f)).text(TextRole.Body))
        return t
    }
    func sort(&mut self,spec:SortSpec){ }
    func filter(&mut self,query:string_view){ }
}
func near(a:float,b:float) : bool { var d=a-b;if(d<0.0f){d=0.0f-d};return d<0.05f }
func pinned_probe(offset:float) : [8]float {
    g_cell_calls=0u32
    var b=ui_internal::new_view_builder(256u32,500.0f,300.0f)
    var root=ui_internal::view_root(&b)
    var cols=vector<DataColumn>()
    cols.push(DataColumn.make("id","ID",Dim.Px(120.0f),TextAlign.Start,false,true))
    cols.push(DataColumn.make("name","Name",Dim.Px(180.0f),TextAlign.Start,false,false))
    cols.push(DataColumn.make("status","Status",Dim.Px(140.0f),TextAlign.Start,false,false))
    var src=PinnedTable{n:3u64}
    var p=TableProps.make(cols.as_span(),CommandId.make(7000u32),32.0f,32.0f,160.0f,0.0f,offset,0u32,0u32,SelectionMode.Single,"",false,"",false,false,"")
    var tv=table_view(&mut b,key("ptable"),&src,p);b.child(root,tv)
    var diag=ui_internal::view_diagnostic_count(&b)
    var fs=ui_internal::text_font_set_new()
    var _f=ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf")
    var lc=ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut fs),500.0f,300.0f)
    var ls=ui_internal::new_layout_state(256u32)
    var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light())
    var ds=ui_internal::DisplayState.new(1024u32)
    var _n=ui_internal::display_build(&mut ds,&b,&ls,&Theme.light(),&lc.text,Size.new(500.0f,300.0f))
    var hx0=-1.0f;var hx1=-1.0f;var cx0=-1.0f;var cx1=-1.0f;var clipx=-1.0f;var hasclip=0.0f
    var i:size_t=0u
    while(i<ds.list.commands.size()){
        unsafe{
            var cmd=ds.list.commands.get_ptr(i)[0]
            if(cmd.kind==ui_internal::DisplayCommandKind.Text){
                if(cmd.text.equals("ID")){hx0=cmd.rect.x}
                else if(cmd.text.equals("Status")){hx1=cmd.rect.x;if(cmd.has_clip){clipx=cmd.clip.x;hasclip=1.0f}}
                else if(cmd.text.equals("id0")){cx0=cmd.rect.x}
                else if(cmd.text.equals("status0")){cx1=cmd.rect.x}
            }
        }
        i=i+1u
    }
    fs.close()
    return [hx0,hx1,cx0,cx1,diag as float,clipx,hasclip,g_cell_calls as float]
}
public struct BigTree { var n:size_t; var expanded_flag:bool; var row_height:float = 26.0f }
impl TreeSource for BigTree {
    func count(&self):size_t{return self.n}
    func row_key(&self,index:size_t):Key{return key_of("tree_row",index as u64)}
    func depth(&self,index:size_t):u32{return index as u32%4u32}
    func has_children(&self,index:size_t):bool{return index%3u==0u}
    func expanded(&self,index:size_t):bool{return self.expanded_flag}
    func extent(&self,index:size_t):float{return 26.0f}
    func item(&self,b:&mut ViewBuilder,index:size_t):NodeId{unsafe{g_item_calls=g_item_calls+1u32};var dep=(index%4u32) as float;var n=b.row(key_of("tree_item",index as u64),Style.new().width(Dim.Fill()).height(Dim.Px(self.row_height)).padding(Insets{left:dep*16.0f,top:0.0f,right:0.0f,bottom:0.0f}));var pre=string();if(self.has_children(index)){if(self.expanded(index)){pre.append_view("v ")}else{pre.append_view("> ")}}else{pre.append_view("- ")};pre.append_view("Node");var t=b.text(key_of("tree_text",index as u64),pre.to_view(),Style.new().text(TextRole.Body));b.child(n,t);return n}
}
@direct_init public struct TableApp { var n:size_t; var offset:float; var selected:u32; var focus:bool; var commands:u32 }
impl Application for TableApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{if(self.focus){ctx.focus(key_of("table_row",0u64))};return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Fill()));cols.push(DataColumn.make("owner","Owner",Dim.Fill()));var p=TableProps.make(cols.as_span(),CommandId.make(2000u32),32.0f,32.0f,320.0f,self.offset,0.0f,self.selected,2u32,SelectionMode.Single,"",false,"",false,false,"");var src=BigTable{n:self.n};var t=table_view(b,key("table"),&src,p);b.child(root,t);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{if(ev.kind==EventKind.Scroll){self.offset=self.offset-ev.scroll_dy;if(self.offset<0.0f){self.offset=0.0f};if(self.offset>3000000.0f){self.offset=3000000.0f}};if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{if(p.id.raw()>=3000u32){self.selected=p.id.raw()-3000u32}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
@direct_init public struct ListApp { var n:size_t; var offset:float }
impl Application for ListApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var src=BigList{n:self.n};var p=VirtualListProps.make(28.0f,280.0f,self.offset,0u32,2u32,false);var v=virtual_list_view(b,key("list"),&src,p);b.child(root,v);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
@direct_init public struct TreeApp { var source:BigTree; var focus:bool; var commands:u32 }
impl Application for TreeApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{if(self.focus){ctx.focus(key_of("tree_item",0u64))};return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var p=TreeProps.make(CommandId.make(4000u32),26.0f,260.0f,0.0f,0u32,2u32,SelectionMode.Single);var t=tree_view(b,key("tree"),&self.source,p);b.child(root,t);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{if(ev.kind==EventKind.KeyDown && (ev.key_code==KeyCode.Left||ev.key_code==KeyCode.Right)){self.source.expanded_flag=!self.source.expanded_flag};if(ev.kind==EventKind.Command){self.commands=self.commands+1u32};return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func opts(h:i32):Options{var o=Options.make();o.width=900;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o}
func counts_check():bool{var a=TableApp{n:100000u64,offset:0.0f,selected:0u32,focus:false,commands:0u32};g_cell_calls=0u32;if(!(run_headless(&mut a,opts(420)) is Result.Ok)){return tfail("table-run")};if(g_cell_calls>100u32){return tfail("table-offscreen")};var l=ListApp{n:100000u64,offset:0.0f};g_item_calls=0u32;if(!(run_headless(&mut l,opts(320)) is Result.Ok)){return tfail("list-run")};if(g_item_calls>100u32){return tfail("list-offscreen")};var t=TreeApp{source:BigTree{n:100000u64,expanded_flag:true},focus:false,commands:0u32};g_item_calls=0u32;if(!(run_headless(&mut t,opts(300)) is Result.Ok)){return tfail("tree-run")};if(g_item_calls>100u32){return tfail("tree-offscreen")};return true}
func variable_check():bool{var b=ui_internal::new_view_builder(64u32,400.0f,200.0f);var root=ui_internal::view_root(&b);var src=BigList{n:1000u64};var p=VirtualListProps.make(10.0f,100.0f,50.0f,0u32,1u32,true);var v=virtual_list_view(&mut b,key("varlist"),&src,p);b.child(root,v);if(ui_internal::view_diagnostic_count(&b)!=0u32){return tfail("variable-diagnostic")};return true}
func pinned_check():bool{
    var a=pinned_probe(0.0f)
    var z=pinned_probe(40.0f)
    if(a[4]!=0.0f||z[4]!=0.0f){return tfail("pinned-diagnostic")}
    if(a[7]!=9.0f||z[7]!=9.0f){return tfail("pinned-cell-calls")}
    if(!near(a[0],z[0])){return tfail("pinned-header-fixed")}
    if(!near(a[1]-z[1],40.0f)){return tfail("pinned-header-scroll")}
    if(!near(a[2],z[2])){return tfail("pinned-body-fixed")}
    if(!near(a[3]-z[3],40.0f)){return tfail("pinned-body-scroll")}
    if(z[6]!=1.0f){return tfail("pinned-clip-present")}
    if(!near(z[5],120.0f)){return tfail("pinned-clip")}
    return true
}
func perf():bool{var a=TableApp{n:100000u64,offset:0.0f,selected:0u32,focus:false,commands:0u32};var times:[5]i64;var i:size_t=0u;while(i<5u){var t=std::chrono::Instant.now();var r=run_headless_shot(&mut a,opts(420),"/tmp/table_scroll.png");if(r is Result.Err){return tfail("perf-run")};times[i]=t.elapsed().as_micros();i=i+1u};var p=0u;while(p<5u){var q=p+1u;while(q<5u){if(times[q]<times[p]){var z=times[p];times[p]=times[q];times[q]=z};q=q+1u};p=p+1u};unsafe{printf("table_100k_scroll_us p50=%ld p95=%ld p99=%ld\n",times[2],times[4],times[4])};return true}
func interaction_checks():bool{
    var a=TableApp{n:100000u64,offset:0.0f,selected:0u32,focus:true,commands:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Down,mods(),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Enter,mods(),false,"");if(!(run_headless(&mut a,opts(420)) is Result.Ok)){return tfail("table-interact-run")};if(a.selected!=1u32||a.commands!=1u32){return tfail("table-row-key")}
    var pg=TableApp{n:100000u64,offset:0.0f,selected:0u32,focus:true,commands:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.PageDown,mods(),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Enter,mods(),false,"");if(!(run_headless(&mut pg,opts(420)) is Result.Ok)){return tfail("table-page-run")};if(pg.selected!=12u32){return tfail("table-page-key")}
    var t=TreeApp{source:BigTree{n:100000u64,expanded_flag:true},focus:true,commands:0u32};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,mods(),false,"");if(!(run_headless(&mut t,opts(300)) is Result.Ok)){return tfail("tree-interact-run")};if(t.source.expanded_flag){return tfail("tree-toggle")}
    var b=ui_internal::new_view_builder(256u32,900.0f,420.0f);var root=ui_internal::view_root(&b);var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Fill(),TextAlign.Start,true,true));cols.push(DataColumn.make("owner","Owner",Dim.Fill(),TextAlign.Start,false,false));var src=BigTable{n:100000u64};var p=TableProps.make(cols.as_span(),CommandId.make(2000u32),32.0f,32.0f,320.0f,0.0f,0.0f,0u32,2u32,SelectionMode.Single,"name",false,"row",true,false,"");var tv=table_view(&mut b,key("table"),&src,p);b.child(root,tv);if(ui_internal::view_diagnostic_count(&b)!=0u32){return tfail("table-builder")}
    var h=ui_internal::view_child_at(&b,tv,1u32);var Some(hn)=h else return tfail("table-header");var hc=ui_internal::view_child_at(&b,hn,0u32);var Some(hcn)=hc else return tfail("table-col");if(!ui_internal::view_has_semantics(&b,hcn)){return tfail("table-header-sem")};if(!ui_internal::view_has_command(&b,hcn)){return tfail("table-sort-command")}
    if(table_resize(100.0f,20.0f)!=120.0f){return tfail("table-resize")};if(table_ensure_visible(10u32,0.0f,32.0f,100.0f)!=252.0f){return tfail("table-scroll-into-view")}
    return true
}
public func run():bool{if(!counts_check()){return false};if(!variable_check()){return false};if(!interaction_checks()){return false};if(!pinned_check()){return false};if(!perf()){return false};return true}
}
