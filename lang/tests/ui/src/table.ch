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
// P7.4b multi/range selection model and pointer resize probes.
func no_mods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}}
func shift_mods():Modifiers{return Modifiers{shift:true,ctrl:false,alt:false,meta:false,caps:false}}
func ctrl_mods():Modifiers{return Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false}}
func meta_mods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:true,caps:false}}
func rv1(a:u32):vector<u32>{var v=vector<u32>();v.push(a);return v}
func rv3(a:u32,b:u32,c:u32):vector<u32>{var v=vector<u32>();v.push(a);v.push(b);v.push(c);return v}
func rv4(a:u32,b:u32,c:u32,d:u32):vector<u32>{var v=vector<u32>();v.push(a);v.push(b);v.push(c);v.push(d);return v}
func rows_eq(s:&TableSelection,e:vector<u32>):bool{var r=s.selected_rows();if(r.size()!=e.size()){return false};var i:size_t=0u;while(i<r.size()){if(r.at(i)!=e.at(i)){return false};i=i+1u};return true}
func selection_model_check():bool{
    var s=TableSelection.make(SelectionMode.Multiple,0u32)
    if(!rows_eq(&s,rv1(0u32))){return tfail("sel-init")}
    s.apply(0u32,no_mods());if(!rows_eq(&s,rv1(0u32))||s.anchor!=0u32||s.primary!=0u32){return tfail("sel-click")}
    s.apply(3u32,shift_mods());if(!rows_eq(&s,rv4(0u32,1u32,2u32,3u32))){return tfail("sel-shift")};if(s.anchor!=0u32||s.primary!=3u32){return tfail("sel-shift-anchor")}
    s.apply(1u32,ctrl_mods());if(!rows_eq(&s,rv3(0u32,2u32,3u32))){return tfail("sel-ctrl")};if(s.anchor!=1u32||s.primary!=1u32){return tfail("sel-ctrl-anchor")}
    s.apply(5u32,meta_mods());if(!rows_eq(&s,rv4(0u32,2u32,3u32,5u32))){return tfail("sel-meta")}
    s.apply(4u32,no_mods());if(!rows_eq(&s,rv1(4u32))){return tfail("sel-replace")}
    var single=TableSelection.make(SelectionMode.Single,2u32);single.apply(5u32,shift_mods());if(!rows_eq(&single,rv1(5u32))){return tfail("sel-single")}
    var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Fill()));var p=TableProps.make(cols.as_span(),CommandId.make(9000u32));p.selected=1u32;p.selection=SelectionMode.Multiple;p.selection_anchor=3u32
    if(!table_row_selected(&p,Option.None<&TableSelection>(),1u32)){return tfail("sel-span-first")}
    if(!table_row_selected(&p,Option.None<&TableSelection>(),3u32)){return tfail("sel-span-last")}
    if(table_row_selected(&p,Option.None<&TableSelection>(),0u32)){return tfail("sel-span-before")}
    if(table_row_selected(&p,Option.None<&TableSelection>(),4u32)){return tfail("sel-span-after")}
    if(table_row_index(CommandId.make(9000u32),table_row_command(CommandId.make(9000u32),7u32)) is Option.None){return tfail("row-command-none")}
    var ri=table_row_index(CommandId.make(9000u32),table_row_command(CommandId.make(9000u32),7u32))
    var Some(rv)=ri else return tfail("row-command");if(rv!=7u32){return tfail("row-command-index")}
    var rr=table_resize_column_for_command(CommandId.make(9000u32),table_resize_command(CommandId.make(9000u32),2u32))
    var Some(rcol)=rr else return tfail("resize-command");if(rcol!=2u32){return tfail("resize-command-index")}
    return true
}
@direct_init public struct MultiSelectApp { var selection:TableSelection;var commands:u32;var last:u32 }
impl Application for MultiSelectApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Fill()));cols.push(DataColumn.make("owner","Owner",Dim.Fill()));var p=TableProps.make(cols.as_span(),CommandId.make(9000u32),32.0f,32.0f,320.0f,0.0f,0.0f,0u32,2u32,SelectionMode.Multiple,"",false,"",false,false,"","multiselect");var src=BigTable{n:100u64};var t=table_view_selected(b,key("mtable"),&src,p,&self.selection);b.child(root,t);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{switch(table_row_index(CommandId.make(9000u32),p.id)){Some(row)=>{self.selection.apply(row,ev.modifiers);self.commands=self.commands+1u32;self.last=p.id.raw()}None()=>{}}}default=>{}}};return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func row_rect(row:u32) : Rect {
    var b=ui_internal::new_view_builder(256u32,900.0f,420.0f);var root=ui_internal::view_root(&b);var cols=vector<DataColumn>();cols.push(DataColumn.make("name","Name",Dim.Fill()));cols.push(DataColumn.make("owner","Owner",Dim.Fill()));var p=TableProps.make(cols.as_span(),CommandId.make(9000u32),32.0f,32.0f,320.0f,0.0f,0.0f,0u32,2u32,SelectionMode.Multiple,"",false,"",false,false,"","multiselect");var src=BigTable{n:100u64};var t=table_view(&mut b,key("mtable"),&src,p);b.child(root,t)
    var lc=ui_internal::new_layout_context(ui_internal::empty_text_context(),900.0f,420.0f);var ls=ui_internal::new_layout_state(256u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());var rk=key_of("table_row",(key("mtable").id()<<32u64)|(row as u64));var o=ui_internal::layout_rect_for_key(&ls,rk);switch(o){Some(r)=>{return r}None()=>{}};return Rect.new(0.0f,0.0f,0.0f,0.0f)
}
func click_at(r:Rect,mods:Modifiers){var x=r.x+r.w*0.5f;var y=r.y+r.h*0.5f;headless_input_pointer(EventKind.Press,x,y,1u8,mods);headless_input_pointer(EventKind.Release,x,y,1u8,mods)}
func selection_pointer_check():bool{
    var app=MultiSelectApp{selection:TableSelection.make(SelectionMode.Multiple,0u32),commands:0u32,last:0u32}
    headless_input_reset()
    click_at(row_rect(0u32),no_mods())
    click_at(row_rect(3u32),shift_mods())
    click_at(row_rect(1u32),ctrl_mods())
    click_at(row_rect(5u32),meta_mods())
    g_cell_calls=0u32
    if(!(run_headless(&mut app,opts(420)) is Result.Ok)){return tfail("sel-run")}
    if(!rows_eq(&app.selection,rv4(0u32,2u32,3u32,5u32))){return tfail("sel-pointer-set")}
    if(app.selection.anchor!=5u32||app.selection.primary!=5u32){return tfail("sel-pointer-anchor")}
    if(app.commands!=4u32){return tfail("sel-pointer-commands")}
    if(g_cell_calls>40u32){return tfail("sel-cell-calls")}
    return true
}
@direct_init public struct ResizeApp { var w0:float;var w1:float;var w2:float;var resize:TableResizeState;var moved:bool;var drag_consumed:bool;var commands:u32;var last:u32 }
impl Application for ResizeApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var cols=vector<DataColumn>();cols.push(DataColumn.make("id","ID",Dim.Px(self.w0),TextAlign.Start,false,true));cols.push(DataColumn.make("name","Name",Dim.Px(self.w1),TextAlign.Start,false,false));cols.push(DataColumn.make("status","Status",Dim.Px(self.w2),TextAlign.Start,false,false));var rc=TABLE_NO_ROW;if(self.resize.active){rc=self.resize.column};var p=TableProps.make(cols.as_span(),CommandId.make(9100u32),32.0f,32.0f,160.0f,0.0f,0.0f,0u32,0u32,SelectionMode.Single,"",false,"",false,false,"","rtable",TABLE_NO_ROW,10.0f,rc);var src=PinnedTable{n:3u64};var t=table_view(b,key("rtable"),&src,p);b.child(root,t);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{
        if(ev.kind==EventKind.Press && ev.pointer_button==1u8){switch(table_resize_column_for_key(key("rtable"),ev.key,3u32)){Some(col)=>{self.resize.begin(col,ev.local_x,self.width_at_col(col));self.moved=false;self.drag_consumed=false}None()=>{}}}
        if(ev.kind==EventKind.PointerMove && self.resize.active){var col=self.resize.column;if(col<3u32){var w=self.resize.width_at(ev.local_x,48.0f,300.0f);if(w!=self.width_at_col(col)){self.set_width(col,w);self.moved=true};ctx.request_view()}}
        if(ev.kind==EventKind.Release && self.resize.active){var col=self.resize.column;if(col<3u32){var w=self.resize.width_at(ev.local_x,48.0f,300.0f);if(w!=self.width_at_col(col)){self.set_width(col,w);self.moved=true}};self.drag_consumed=self.moved;self.resize.end()}
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{switch(table_resize_column_for_command(CommandId.make(9100u32),p.id)){Some(col)=>{self.commands=self.commands+1u32;self.last=p.id.raw();if(self.drag_consumed){self.drag_consumed=false}else{self.set_width(col,table_resize_clamp(self.width_at_col(col)+20.0f,48.0f,300.0f))}}None()=>{}}}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func width_at_col(&self,col:u32) : float { if(col==0u32){return self.w0};if(col==1u32){return self.w1};return self.w2 }
    public func set_width(&mut self,col:u32,w:float) { if(col==0u32){self.w0=w}else if(col==1u32){self.w1=w}else{self.w2=w} }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func resize_probe(w0:float,w1:float,w2:float) : [6]float {
    var b=ui_internal::new_view_builder(512u32,500.0f,300.0f);var root=ui_internal::view_root(&b);var cols=vector<DataColumn>();cols.push(DataColumn.make("id","ID",Dim.Px(w0),TextAlign.Start,false,true));cols.push(DataColumn.make("name","Name",Dim.Px(w1),TextAlign.Start,false,false));cols.push(DataColumn.make("status","Status",Dim.Px(w2),TextAlign.Start,false,false));var p=TableProps.make(cols.as_span(),CommandId.make(9100u32),32.0f,32.0f,160.0f,0.0f,0.0f,0u32,0u32,SelectionMode.Single,"",false,"",false,false,"","rtable",TABLE_NO_ROW,10.0f,TABLE_NO_ROW);var src=PinnedTable{n:3u64};var t=table_view(&mut b,key("rtable"),&src,p);b.child(root,t)
    var diag=ui_internal::view_diagnostic_count(&b);var fs=ui_internal::text_font_set_new();var _f=ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf");var lc=ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut fs),500.0f,300.0f);var ls=ui_internal::new_layout_state(512u32);var _=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());var warn=ui_internal::layout_warning_count(&ls);fs.close()
    var hx=-1.0f;var hy=-1.0f;var hw=-1.0f;var hh=-1.0f;var px=-1.0f;var rw=-1.0f
    var hrec=ui_internal::layout_rect_for_key(&ls,table_resize_handle_key(key("rtable"),1u32));switch(hrec){Some(r)=>{hx=r.x;hy=r.y;hw=r.w;hh=r.h}None()=>{}}
    var prec=ui_internal::layout_rect_for_key(&ls,key_of("table_col_label",(key("rtable").id()<<16u64)|0u64));switch(prec){Some(r)=>{px=r.x}None()=>{}}
    var rrec=ui_internal::layout_rect_for_key(&ls,key("rtable"));switch(rrec){Some(r)=>{rw=r.x+r.w}None()=>{}}
    return [hx,hy,hw,hh,px,rw+diag as float+warn as float*100.0f]
}
func resize_pointer_check(w0:float,w1:float,w2:float,delta:float,expected:float,name:*char):bool{
    var app=ResizeApp{w0:w0,w1:w1,w2:w2,resize:TableResizeState.make(),moved:false,drag_consumed:false,commands:0u32,last:0u32}
    var pr=resize_probe(w0,w1,w2);if(pr[2]<=0.0f){return tfail(name)}
    var x=pr[0]+pr[2]*0.5f;var y=pr[1]+pr[3]*0.5f
    headless_input_reset();headless_input_pointer(EventKind.Press,x,y,1u8,no_mods());headless_input_pointer(EventKind.PointerMove,x+delta,y,1u8,no_mods());headless_input_pointer(EventKind.PointerMove,x+delta,y,1u8,no_mods());headless_input_pointer(EventKind.Release,x+delta,y,1u8,no_mods())
    if(!(run_headless(&mut app,opts(300)) is Result.Ok)){return tfail(name)}
    var d=app.w1-expected;if(d<0.0f){d=0.0f-d};if(d>0.05f){return tfail(name)}
    if(app.w0!=w0){return tfail(name)}
    if(!app.moved){return tfail(name)}
    var after=resize_probe(app.w0,app.w1,app.w2);if(after[4]!=pr[4]){return tfail(name)}
    if(after[5]>500.0f){return tfail(name)}
    return true
}
func resize_checks():bool{
    var s=TableResizeState.make();s.begin(1u32,100.0f,180.0f);if(s.width_at(140.0f,48.0f,300.0f)!=220.0f){return tfail("resize-drag-delta")};if(s.width_at(-200.0f,48.0f,300.0f)!=48.0f){return tfail("resize-min")};if(s.width_at(1000.0f,48.0f,300.0f)!=300.0f){return tfail("resize-max")};s.end();if(s.active){return tfail("resize-end")}
    if(!resize_pointer_check(120.0f,180.0f,140.0f,40.0f,220.0f,"resize-drag")){return false}
    if(!resize_pointer_check(120.0f,180.0f,140.0f,-200.0f,48.0f,"resize-min-drag")){return false}
    if(!resize_pointer_check(120.0f,180.0f,140.0f,300.0f,300.0f,"resize-max-drag")){return false}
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
public func run():bool{if(!counts_check()){return false};if(!variable_check()){return false};if(!interaction_checks()){return false};if(!pinned_check()){return false};if(!selection_model_check()){return false};if(!selection_pointer_check()){return false};if(!resize_checks()){return false};if(!perf()){return false};return true}
}
