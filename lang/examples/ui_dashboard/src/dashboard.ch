// P7.2 Analytics dashboard example. Public first-party components only.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace ui_dashboard {

const STATE_READY : u8 = 0u8
const STATE_LOADING : u8 = 1u8
const STATE_EMPTY : u8 = 2u8
const STATE_ERROR : u8 = 3u8

const CMD_NAV_OVERVIEW : u32 = 101u32
const CMD_NAV_RELEASES : u32 = 102u32
const CMD_RANGE : u32 = 110u32
const CMD_RANGE_CUSTOM : u32 = 113u32
const CMD_CUSTOM_PREV : u32 = 114u32
const CMD_CUSTOM_NEXT : u32 = 115u32
const CMD_CUSTOM_APPLY : u32 = 116u32
const CMD_CUSTOM_CANCEL : u32 = 117u32
const CMD_CUSTOM_OPEN : u32 = 118u32
const CMD_CUSTOM_DAY : u32 = 150000u32
const CMD_REFRESH : u32 = 120u32
const CMD_EXPORT : u32 = 121u32
const CMD_SEARCH : u32 = 122u32
const CMD_SEARCH_CHANGE : u32 = 123u32
const CMD_SEARCH_CLEAR : u32 = 124u32
const CMD_THEME : u32 = 130u32
const CMD_DENSITY : u32 = 140u32
const CMD_SCALE : u32 = 145u32
const CMD_PALETTE : u32 = 150u32
const CMD_STATE : u32 = 160u32
const CMD_PIN : u32 = 170u32
const CMD_TOGGLE_SIDEBAR : u32 = 180u32
const CMD_CHART_SELECT : u32 = 190u32
const CMD_TABLE_BASE : u32 = 2000u32
const CMD_TABLE_RESIZE : u32 = 2200u32
const CMD_TABLE_ROW : u32 = 3000u32

func sk_search() : Key { return key_of("dashboard_search",5u64) }
func sk_palette() : Key { return key_of("dashboard_palette",6u64) }
func sk_palette_search() : Key { return key_of("palette_search",sk_palette().id()) }
func k_table() : Key { return key_of("dashboard_table",50u64) }
func k_chart_line() : Key { return key_of("dashboard_line_chart",60u64) }
func k_chart_area() : Key { return key_of("dashboard_area_chart",61u64) }
func k_chart_bar() : Key { return key_of("dashboard_bar_chart",62u64) }
func k_row(i:u64) : Key { return key_of("table_row",(k_table().id()<<32u64)|i) }
func k_sort_col(i:u64) : Key { return key_of("table_col",(k_table().id()<<16u64)|i) }

func release_number(id:u32) : u32 { return 100000u32+id }
func service_name(id:u32) : string_view {
    var m=id%8u32
    if(m==0u32){return "api"};if(m==1u32){return "web"};if(m==2u32){return "workers"};if(m==3u32){return "data"}
    if(m==4u32){return "auth"};if(m==5u32){return "search"};if(m==6u32){return "billing"};return "cache"
}
func status_code(id:u32) : u32 {
    var m=(id*7u32)%17u32
    if(m<2u32){return 2u32};if(m<5u32){return 1u32};return 0u32
}
func status_name(id:u32) : string_view {
    var s=status_code(id);if(s==2u32){return "Failed"};if(s==1u32){return "Degraded"};return "Healthy"
}
func status_tone(id:u32) : FeedbackTone {
    var s=status_code(id);if(s==2u32){return FeedbackTone.Danger};if(s==1u32){return FeedbackTone.Warning};return FeedbackTone.Success
}
func row_requests(id:u32) : u32 { return 240u32+(id*37u32)%9760u32 }
func row_errors(id:u32) : u32 { return (id*11u32)%19u32 }
func row_latency(id:u32) : u32 { return 38u32+(id*13u32)%182u32 }
func row_updated(id:u32) : u32 { return id%86400u32 }
func range_factor(r:u8) : u32 { if(r==0u8){return 1u32};if(r==1u8){return 7u32};return 30u32 }
func range_name(r:u8) : string_view { if(r==0u8){return "24h"};if(r==1u8){return "7d"};return "30d" }
func range_index(r:u8) : u32 { if(r==0u8){return 0u32};if(r==1u8){return 1u32};return 2u32 }

func format_u(v:u64) : string { var s=string();s.append_uinteger(v as ubigint);return s }
func format_compact(v:u64) : string {
    var s=string()
    if(v>=1000000u64){s.append_uinteger((v/1000000u64) as ubigint);s.append('.');s.append_uinteger(((v%1000000u64)/100000u64) as ubigint);s.append('M')}
    else if(v>=1000u64){s.append_uinteger((v/1000u64) as ubigint);s.append('.');s.append_uinteger(((v%1000u64)/100u64) as ubigint);s.append('K')}
    else{s.append_uinteger(v as ubigint)}
    return s
}
func format_pct(errors:u64,requests:u64) : string {
    var s=string();if(requests==0u64){s.append_view("0.00%");return s}
    var bp=(errors*10000u64)/requests;s.append_uinteger((bp/100u64) as ubigint);s.append('.');var frac=bp%100u64;if(frac<10u64){s.append('0')};s.append_uinteger(frac as ubigint);s.append('%');return s
}
func format_latency(total:u64,n:u64) : string { var s=string();if(n==0u64){s.append_view("—");return s};s.append_uinteger((total/n) as ubigint);s.append_view(" ms");return s }
func format_time(id:u32) : string {
    var s=string();var v=row_updated(id);var h=v/3600u32;var m=(v%3600u32)/60u32;if(h<10u32){s.append('0')};s.append_uinteger(h as ubigint);s.append(':');if(m<10u32){s.append('0')};s.append_uinteger(m as ubigint);return s
}

func release_text(id:u32) : string {
    var s=string();s.append_view("v2026.12.");s.append_uinteger(release_number(id) as ubigint);return s
}
func release_short(id:u32) : string {
    var s=string();s.append('v');s.append_uinteger(release_number(id) as ubigint);return s
}
func row_matches(id:u32,q:string_view) : bool {
    if(q.size()==0u){return true}
    var rel=release_text(id);if(rel.to_view().contains(&q)){return true}
    var sv=service_name(id);if(sv.contains(&q)){return true}
    var st=status_name(id);if(st.contains(&q)){return true}
    return false
}

func make_line_chart(r:u8) : Chart {
    var c=Chart.make(ChartKind.Line,"Request volume",214.0f);c.selected=-1i32
    var n:u32=24u32;if(r==1u8){n=28u32}else if(r==2u8){n=30u32}
    var pts=vector<ChartPoint>();var i:u32=0u32;var f=range_factor(r) as float
    while(i<n){var y=1200.0f+f*(160.0f+(i*37u32%420u32) as float)+((i*11u32)%73u32) as float;pts.push(ChartPoint.make(i as float,y));i=i+1u32}
    c.add_series(ChartSeries.make("Requests",pts,ColorToken.Chart1));c.selection_command=CommandId.make(CMD_CHART_SELECT);return c
}
func make_area_chart(r:u8) : Chart {
    var c=Chart.make(ChartKind.Area,"Error rate",214.0f);c.selected=-1i32
    var n:u32=24u32;if(r==1u8){n=28u32}else if(r==2u8){n=30u32}
    var pts=vector<ChartPoint>();var i:u32=0u32
    while(i<n){var y=0.4f+((i*13u32)%37u32) as float/10.0f;pts.push(ChartPoint.make(i as float,y));i=i+1u32}
    c.add_series(ChartSeries.make("Error %",pts,ColorToken.Chart4));c.set_domain(0.0f,(n-1u32) as float,0.0f,5.0f);c.selection_command=CommandId.make(CMD_CHART_SELECT);return c
}
func make_bar_chart(r:u8) : Chart {
    var c=Chart.make(ChartKind.Bar,"Requests by service",214.0f);c.bar_mode=ChartBarMode.Grouped;c.selected=-1i32
    var names=vector<string_view>();names.push("api");names.push("web");names.push("workers");names.push("data");names.push("auth");names.push("search");names.push("billing");names.push("cache")
    var i:u32=0u32;var pts=vector<ChartPoint>();var f=range_factor(r) as float
    while(i<8u32){c.labels.push(names.at(i));var y=500.0f+f*((i*173u32%900u32)+220u32) as float;pts.push(ChartPoint.make(i as float,y));i=i+1u32}
    c.add_series(ChartSeries.make("Requests",pts,ColorToken.Chart2));c.selection_command=CommandId.make(CMD_CHART_SELECT);return c
}
public func perf_chart(n:u32) : Chart {
    var c=Chart.make(ChartKind.Line,"10k synthetic",220.0f);var pts=vector<ChartPoint>();var i:u32=0u32
    while(i<n){var y=50.0f+((i%17u32) as float)+5.0f*((i%3u32) as float);pts.push(ChartPoint.make(i as float,y));i=i+1u32}
    c.add_series(ChartSeries.make("Synthetic",pts,ColorToken.Chart1));return c
}

@direct_init
public struct DashboardApp {
    var page : u8
    var range : u8
    var custom_active : bool
    var custom_open : bool
    var custom_month : UiDate
    var custom_start : UiDate
    var custom_end : UiDate
    var custom_hover : UiDate
    var data_state : u8
    var theme_mode : ThemeMode
    var density : Density
    var text_scale : float
    var reduced : bool
    var search_query : string
    var table_offset : float
    var table_selected : u32
    var table_selection : TableSelection
    var table_resize : TableResizeState
    var table_resize_dragged : bool
    var table_sort_col : u8
    var table_sort_desc : bool
    var table_widths : [4]float
    var order : vector<u32>
    var pinned_release : u32
    var has_pinned : bool
    var command_count : u32
    var last_command : u32
    var status_message : string
    var export_note : string
    var palette_open : bool
    var palette_query : string
    var sidebar_collapsed : bool
    var start_focus : u8
    var kpi_requests : u64
    var kpi_errors : u64
    var kpi_latency_total : u64
    var kpi_users : u64
    var line : Chart
    var area : Chart
    var bar : Chart

    public func scroll_by(&mut self,dy:float) {
        var vp=self.table_viewport();var max=(self.order.size() as float)*self.table_row_h()-vp;if(max<0.0f){max=0.0f};self.table_offset=self.table_offset-dy;if(self.table_offset<0.0f){self.table_offset=0.0f};if(self.table_offset>max){self.table_offset=max}
    }
    @make func make() : DashboardApp {
        var order=vector<u32>();order.reserve(100000u);var i:u32=0u32;while(i<100000u32){order.push(i);i=i+1u32}
        var app=DashboardApp {
            page:0u8,range:0u8,custom_active:false,custom_open:false,custom_month:UiDate.make(2026i32,11u8,1u8),custom_start:UiDate.make(2026i32,11u8,1u8),custom_end:UiDate.make(2026i32,11u8,30u8),custom_hover:UiDate.make(0i32,0u8,0u8),data_state:STATE_READY,theme_mode:ThemeMode.Light,density:Density.Comfortable,text_scale:1.0f,reduced:false,
            search_query:string(),table_offset:0.0f,table_selected:0u32,table_selection:TableSelection.make(SelectionMode.Multiple,0u32),table_resize:TableResizeState.make(),table_resize_dragged:false,table_sort_col:0u8,table_sort_desc:false,
            table_widths:[130.0f,190.0f,95.0f,95.0f],order:order,pinned_release:0u32,has_pinned:false,
            command_count:0u32,last_command:0u32,status_message:string(),export_note:string(),
            palette_open:false,palette_query:string(),sidebar_collapsed:false,start_focus:0u8,
            kpi_requests:0u64,kpi_errors:0u64,kpi_latency_total:0u64,kpi_users:0u64,
            line:make_line_chart(0u8),area:make_area_chart(0u8),bar:make_bar_chart(0u8)
        }
        app.recompute_metrics()
        return app
    }

    public func theme_index(&self) : u32 { if(self.theme_mode==ThemeMode.Dark){return 1u32};if(self.theme_mode==ThemeMode.HighContrast){return 2u32};return 0u32 }
    public func scale_index(&self) : u32 { if(self.text_scale>=1.75f){return 2u32};if(self.text_scale>=1.1f){return 1u32};return 0u32 }
    public func sort_column_id(&self) : string_view {
        if(self.table_sort_col==1u8){return "service"};if(self.table_sort_col==2u8){return "status"};if(self.table_sort_col==3u8){return "duration"};return "release"
    }
    public func table_row_h(&self) : float {
        var ts=self.text_scale;if(ts<=0.0f){ts=1.0f};return 36.0f*ts
    }
    public func table_header_h(&self) : float {
        var ts=self.text_scale;if(ts<=0.0f){ts=1.0f};return 32.0f*ts
    }
    public func table_viewport(&self) : float {
        if(self.page==1u8){return 360.0f}
        return 198.0f
    }
    public func make_theme(&self) : Theme {
        var t=Theme.light();if(self.theme_mode==ThemeMode.Dark){t=Theme.dark()}else if(self.theme_mode==ThemeMode.HighContrast){t=Theme.high_contrast()}
        t.set_density(self.density);t.set_text_scale(self.text_scale);return t
    }
    public func apply_theme(&self,ctx:&mut UiCtx) { var t=self.make_theme();ctx.set_theme_mode(self.theme_mode);ctx.set_theme(t);ctx.set_text_scale(self.text_scale) }
    public func rebuild_charts(&mut self) { self.line=make_line_chart(self.range);self.area=make_area_chart(self.range);self.bar=make_bar_chart(self.range) }
    public func recompute_metrics(&mut self) {
        var total:u64=0u64;var errs:u64=0u64;var lat:u64=0u64;var i:size_t=0u;var n=self.order.size()
        while(i<n){var id=self.order.at(i);var f=range_factor(self.range) as u64;total=total+(row_requests(id) as u64)*f;errs=errs+(row_errors(id) as u64)*f;lat=lat+(row_latency(id) as u64)*f;i=i+1u}
        self.kpi_requests=total;self.kpi_errors=errs;self.kpi_latency_total=lat;self.kpi_users=(n as u64)*3u64+1240u64
    }
    public func sort_key(&self,id:u32) : u32 {
        if(self.table_sort_col==1u8){return id%8u32};if(self.table_sort_col==2u8){return status_code(id)};if(self.table_sort_col==3u8){return row_latency(id)};return id
    }
    public func reverse_order(&mut self) {
        var n=self.order.size();var i:size_t=0u;while(i<n/2u){var j=n-1u-i;var a=self.order.at(i);var b=self.order.at(j);self.order.set(i,b);self.order.set(j,a);i=i+1u}
    }
    public func sort_order(&mut self) {
        var n=self.order.size();if(n<2u){return}
        if(self.table_sort_col==0u8){if(self.table_sort_desc){self.reverse_order()};return}
        var tmp=vector<u32>();tmp.resize(n)
        var counts:[256]u32
        var shift:u32=0u32
        while(shift<32u32){
            var c:u32=0u32;while(c<256u32){counts[c as size_t]=0u32;c=c+1u32}
            var i:size_t=0u;while(i<n){var id=self.order.at(i);var k=(self.sort_key(id)>>shift)&0xFFu32;counts[k as size_t]=counts[k as size_t]+1u32;i=i+1u}
            var total:u32=0u32;c=0u32;while(c<256u32){var cnt=counts[c as size_t];counts[c as size_t]=total;total=total+cnt;c=c+1u32}
            i=0u;while(i<n){var id=self.order.at(i);var k=(self.sort_key(id)>>shift)&0xFFu32;var pos=counts[k as size_t];tmp.set(pos as size_t,id);counts[k as size_t]=pos+1u32;i=i+1u}
            self.order.clear();var j:size_t=0u;while(j<n){self.order.push(tmp.at(j));j=j+1u};shift=shift+8u32
        }
        if(self.table_sort_desc){self.reverse_order()}
    }
    public func rebuild_order(&mut self) {
        self.order.clear();self.order.reserve(100000u);var q=self.search_query.to_view();var i:u32=0u32
        while(i<100000u32){if(row_matches(i,q)){self.order.push(i)};i=i+1u32}
        self.sort_order();self.recompute_metrics()
        if(self.order.size()==0u){self.table_selected=0u32;self.table_selection.clear();self.table_offset=0.0f}else{var clamped=self.table_selected;if(clamped>=self.order.size() as u32){clamped=(self.order.size() as u32)-1u32};if(!self.table_selection.is_selected(clamped)){self.table_selection.select_only(clamped)};self.table_selected=self.table_selection.primary;if(self.table_selected>=self.order.size() as u32){self.table_selected=clamped};self.table_offset=table_ensure_visible(self.table_selected,self.table_offset,self.table_row_h(),self.table_viewport())}
    }
    public func current_row(&self) : u32 {
        if(self.order.size()==0u){return 0u32};var p=self.table_selected;if(p>=self.order.size() as u32){p=(self.order.size() as u32)-1u32};return self.order.at(p as size_t)
    }
    public func selected_release(&self) : string {
        if(self.order.size()==0u){return string("No release selected")};var id=self.current_row();var s=release_text(id);if(self.has_pinned && self.pinned_release==id){var p=string();p.append_view("* ");var sv=s.to_view();p.append_view(&sv);return p};return s
    }
    public func dispatch_command(&mut self,id:u32) {
        self.dispatch_command_mods(id,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false})
    }
    public func dispatch_command_mods(&mut self,id:u32,mods:Modifiers) {
        self.command_count=self.command_count+1u32;self.last_command=id
        if(self.palette_open && id!=CMD_PALETTE){self.palette_open=false}
        if(id==CMD_NAV_OVERVIEW){self.page=0u8}
        else if(id==CMD_NAV_RELEASES){self.page=1u8}
        else if(id==CMD_TOGGLE_SIDEBAR){self.sidebar_collapsed=!self.sidebar_collapsed}
        else if(id>=CMD_RANGE && id<CMD_RANGE+3u32){self.custom_active=false;self.custom_open=false;self.range=(id-CMD_RANGE) as u8;self.rebuild_charts();self.recompute_metrics();self.status_message=string("Range updated.")}
        else if(id==CMD_RANGE_CUSTOM){self.custom_active=true;self.custom_open=true;self.status_message=string("Custom range selected.")}
        else if(id==CMD_CUSTOM_OPEN){self.custom_active=true;self.custom_open=true}
        else if(id==CMD_CUSTOM_PREV){self.custom_month=self.custom_month.add_months(-1i32)}
        else if(id==CMD_CUSTOM_NEXT){self.custom_month=self.custom_month.add_months(1i32)}
        else if(id==CMD_CUSTOM_CANCEL){self.custom_active=false;self.custom_open=false;self.status_message=string("Custom range cancelled.")}
        else if(id==CMD_CUSTOM_APPLY){if(date_range_valid(&self.custom_start,&self.custom_end)){self.custom_active=true;self.custom_open=false;var txt=date_range_text(&self.custom_start,&self.custom_end);var msg=string("Custom range applied: ");msg.append_view(&txt.to_view());self.status_message=msg}else{self.status_message=string("Custom range is invalid: end date must be on or after start date.")}}
        else if(id>=CMD_CUSTOM_DAY && id<CMD_CUSTOM_DAY+42u32){var d=calendar_cell_date(self.custom_month,id-CMD_CUSTOM_DAY);if(d.valid()){self.custom_hover=d;if(!self.custom_start.is_set() || (self.custom_start.is_set() && self.custom_end.is_set())){self.custom_start=d;self.custom_end=UiDate.make(0i32,0u8,0u8)}else{self.custom_end=d};self.status_message=string("Pick another day or apply the range.")}}
        else if(id==CMD_REFRESH){self.data_state=STATE_READY;self.rebuild_order();self.rebuild_charts();self.status_message=string("Demo data refreshed.")}
        else if(id==CMD_EXPORT){self.export_note=string("Export prepared locally: 100,000 deterministic demo rows.");self.status_message=string("Export command completed (demo).")}
        else if(id==CMD_SEARCH_CLEAR){self.search_query=string();self.rebuild_order();self.status_message=string("Search cleared.")}
        else if(id>=CMD_STATE && id<CMD_STATE+4u32){self.data_state=(id-CMD_STATE) as u8;if(self.data_state==STATE_EMPTY){self.status_message=string("Empty demo state.")}else if(self.data_state==STATE_ERROR){self.status_message=string("Demo source error.")}else if(self.data_state==STATE_LOADING){self.status_message=string("Loading demo data.")}else{self.status_message=string()}}
        else if(id==CMD_PIN){if(self.order.size()>0u){var rid=self.current_row();if(self.has_pinned && self.pinned_release==rid){self.has_pinned=false}else{self.has_pinned=true;self.pinned_release=rid};self.status_message=string("Pinned release updated.")}}
        else if(id>=CMD_THEME && id<CMD_THEME+3u32){var w=id-CMD_THEME;if(w==0u32){self.theme_mode=ThemeMode.Light}else if(w==1u32){self.theme_mode=ThemeMode.Dark}else{self.theme_mode=ThemeMode.HighContrast}}
        else if(id>=CMD_DENSITY && id<CMD_DENSITY+2u32){if(id==CMD_DENSITY){self.density=Density.Comfortable}else{self.density=Density.Compact}}
        else if(id>=CMD_SCALE && id<CMD_SCALE+3u32){var w=id-CMD_SCALE;if(w==0u32){self.text_scale=1.0f}else if(w==1u32){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else if(id>=CMD_TABLE_BASE && id<CMD_TABLE_BASE+4u32){var col=(id-CMD_TABLE_BASE) as u8;if(self.table_sort_col==col){self.table_sort_desc=!self.table_sort_desc}else{self.table_sort_col=col;self.table_sort_desc=false};self.sort_order();self.status_message=string("Table sorted.")}
        else if(id>=CMD_TABLE_RESIZE && id<CMD_TABLE_RESIZE+4u32){var col=(id-CMD_TABLE_RESIZE) as u32;if(self.table_resize_dragged){self.table_resize_dragged=false}else{self.table_widths[col as size_t]=table_resize_clamp(self.table_widths[col as size_t]+20.0f,56.0f,320.0f);self.status_message=string("Column resized.")}}
        else if(id>=CMD_TABLE_ROW && id<CMD_TABLE_ROW+100000u32){var pos=id-CMD_TABLE_ROW;if(pos<self.order.size() as u32){self.table_selection.apply(pos,mods);self.table_selected=self.table_selection.primary;self.table_offset=table_ensure_visible(pos,self.table_offset,self.table_row_h(),self.table_viewport())}}
        else if(id==CMD_PALETTE){self.palette_open=true;self.palette_query=string()}
    }
    public func handle_command(&mut self,id:u32,mods:Modifiers,ctx:&mut UiCtx) {
        var theme_before=self.theme_mode;var density_before=self.density;var scale_before=self.text_scale
        self.dispatch_command_mods(id,mods)
        if(id==CMD_PALETTE){self.open_palette(ctx)}
        if(id==CMD_SEARCH_CLEAR){var _=ctx.set_text(text_input_edit_key(sk_search()),"");ctx.focus(sk_search())}
        if(id>=CMD_THEME && id<CMD_THEME+3u32){self.apply_theme(ctx)}
        if(id>=CMD_DENSITY && id<CMD_DENSITY+2u32){self.apply_theme(ctx)}
        if(id>=CMD_SCALE && id<CMD_SCALE+3u32){self.apply_theme(ctx)}
    }
    public func sync_fields(&mut self,ctx:&mut UiCtx) {
        switch(ctx.text_state(text_input_edit_key(sk_search()))){Some(v)=>{var q=string(v.text);if(!q.to_view().equals(&self.search_query.to_view())){self.search_query=q;self.rebuild_order()}}None()=>{}}
        switch(ctx.text_state(text_input_edit_key(sk_palette_search()))){Some(p)=>{self.palette_query=string(p.text)}None()=>{}}
    }
    public func open_palette(&mut self,ctx:&mut UiCtx) {
        self.palette_open=true;self.palette_query=string();ctx.focus(sk_palette_search());var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32)
    }
    public func range_command(&self) : string_view { return range_name(self.range) }
    public func table_root_key(&self) : Key {
        if(self.page==1u8){return key_of("table",key_of("dashboard_full_table",72u64).id())}
        return key_of("table",key_of("dashboard_overview_table",71u64).id())
    }
    public func step_text_scale(&mut self,direction:i32,ctx:&mut UiCtx) {
        if(direction>0i32){if(self.text_scale<1.1f){self.text_scale=1.25f}else{self.text_scale=2.0f}}
        else{if(self.text_scale>1.75f){self.text_scale=1.25f}else{self.text_scale=1.0f}}
        self.apply_theme(ctx)
    }
}

// Read-only table source over the app's filtered/sorted row order. The table
// calls this only for visible + overscan rows.
public struct ReleaseSource { var app:&DashboardApp }
impl TableSource for ReleaseSource {
    func count(&self) : size_t { return self.app.order.size() }
    func row_key(&self,index:size_t) : Key { return key_of("dash_release",self.app.order.at(index) as u64) }
    func row_extent(&self,index:size_t) : float { return self.app.table_row_h() }
    func sort(&mut self,spec:SortSpec) { }
    func filter(&mut self,query:string_view) { }
    func cell(&self,b:&mut ViewBuilder,row:size_t,column:string_view) : NodeId {
        var id=self.app.order.at(row);var cidx:u64=0u64
        if(column.equals_with_len("release",7u)){cidx=0u64}else if(column.equals_with_len("service",7u)){cidx=1u64}else if(column.equals_with_len("status",6u)){cidx=2u64}else{cidx=3u64}
        var text=string()
        if(cidx==0u64){if(self.app.has_pinned && self.app.pinned_release==id){text.append_view("* ")};var rel=release_short(id);var rv=rel.to_view();text.append_view(&rv)}
        else if(cidx==1u64){var sv=service_name(id);text.append_view(&sv)}
        else if(cidx==2u64){text.append_view(status_name(id))}
        else{text.append_uinteger(row_latency(id) as ubigint);text.append_view(" ms")}
        var cell_fg=ColorToken.OnSurface;if(self.app.table_selection.is_selected(row as u32) && self.app.theme_mode==ThemeMode.HighContrast){cell_fg=ColorToken.OnPrimary};var n=b.text(key_of("dash_cell",(id as u64<<8u64)|cidx),text.to_view(),Style.new().height(Dim.Px(30.0f*self.app.text_scale)).width(Dim.Fill()).text(TextRole.Body).foreground(cell_fg).text_overflow(TextOverflow.Ellipsis))
        return n
    }
}

func input_props(label:string_view,value:string_view,placeholder:string_view,hint:string_view,error:string_view,required:bool,submit:CommandId,change:CommandId,clear:CommandId,test_id:string_view) : TextInputProps {
    return TextInputProps.make(label,value,submit,change,clear,placeholder,hint,error,"","",0u32,false,false,false,false,false,required,error.size()>0u,test_id)
}
func panel(b:&mut ViewBuilder,key:Key,title:string_view,subtitle:string_view) : NodeId {
    var c=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.MD).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG))
    if(title.size()>0u){var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f};var t=b.text(key_of("panel_title",key.id()),title,Style.new().text(TextRole.H3).foreground(ColorToken.OnSurface));dash_lift_text(b,t,16.0f*ts);b.child(c,t)}
    if(subtitle.size()>0u){var ts2=b.frame_data.text_scale;if(ts2<=0.0f){ts2=1.0f};var s=b.text(key_of("panel_sub",key.id()),subtitle,Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));dash_lift_text(b,s,9.5f*ts2);b.child(c,s)}
    return c
}
func kpi_card(b:&mut ViewBuilder,parent:NodeId,key:Key,label:string_view,value:string_view,delta:string_view,tone:StatDeltaTone) {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    if(ts<=1.0f){
        var c=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.MD).gap(Space.XXS).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.MD));var s=stat(b,key_of("stat",key.id()),StatProps.make(label,value,delta,tone,ControlSize.Md));b.child(c,s);b.child(parent,c)
    } else {
        var c=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.MD).gap(Space.XS).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.MD))
        var sk=key_of("stat",key.id())
        var l=b.text(key_of("stat_label",sk.id()),label,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,l)
        var v=b.text(key_of("stat_value",sk.id()),value,Style.new().height(Dim.Px(40.0f*ts)).text(TextRole.H3).foreground(ColorToken.OnSurface));b.child(c,v)
        if(delta.size()>0u){var d=b.text(key_of("stat_delta",sk.id()),delta,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(c,d)}
        var sem=kit_sem(Role.Status,label);sem.value=value;sem.description=delta;b.semantics(c,sem);b.child(parent,c)
    }
}
func chart_card(b:&mut ViewBuilder,parent:NodeId,key:Key,c:&Chart) {
    var card=b.column(key,Style.new().width(Dim.Fill()).padding_all(Space.MD).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG));var v=chart_view(b,key_of("chart",key.id()),c);b.child(card,v);b.child(parent,card)
}
func table_card(b:&mut ViewBuilder,parent:NodeId,key:Key,app:&DashboardApp,viewport:float,title:string_view,show_detail:bool,compact_cols:bool) {
    var c=panel(b,key,title,"");var src=ReleaseSource{app:app}
    var ts=app.text_scale;if(ts<=0.0f){ts=1.0f}
    var cols=vector<DataColumn>();var w0=app.table_widths[0]*ts;var w1=app.table_widths[1];var w2=app.table_widths[2];var w3=app.table_widths[3]
    if(compact_cols){if(b.frame_data.viewport.size.width<700.0f){w0=78.0f*ts;w1=68.0f;w2=68.0f;w3=68.0f}else{w0=94.0f*ts;w1=82.0f;w2=65.0f;w3=65.0f}}
    var usum=w1+w2+w3;if(usum<1.0f){usum=1.0f};var p1=w1/usum;var p2=w2/usum;var p3=1.0f-p1-p2;if(p3<0.05f){p3=0.05f}
    cols.push(DataColumn.make("release","Release",Dim.Px(w0),TextAlign.Start,true,true));cols.push(DataColumn.make("service","Service",Dim.Percent(p1),TextAlign.Start,true,false));cols.push(DataColumn.make("status","Status",Dim.Percent(p2),TextAlign.Start,true,false));cols.push(DataColumn.make("duration","Latency",Dim.Percent(p3),TextAlign.End,true,false))
    var ov=3u32;if(b.frame_data.scale>1.0f){ov=0u32};var rc=TABLE_NO_ROW;if(app.table_resize.active){rc=app.table_resize.column};var tp=TableProps.make(cols.as_span(),CommandId.make(CMD_TABLE_BASE),app.table_row_h(),app.table_header_h(),viewport,app.table_offset,0.0f,app.table_selected,ov,SelectionMode.Multiple,app.sort_column_id(),app.table_sort_desc,"",false,false,"","dashboard_table",app.table_selection.anchor,8.0f,rc)
    var tv=table_view_selected(b,key_of("table",key.id()),&src,tp,&app.table_selection);b.style(tv,Style.new().clip(true).overflow(Overflow.Clip));b.child(c,tv)
    if(show_detail){var sk=key.id()+1000u64;var selected_text=app.selected_release();var sel=panel(b,key_of("selected",sk),"Selected release",selected_text.to_view());var det=b.row(key_of("selected_row",sk),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Center));var id=app.current_row();var svc=service_name(id);var st=status_name(id);var line=string();line.append_view("Service ");line.append_view(&svc);line.append_view(" · ");line.append_view(&st);line.append_view(" · ");line.append_uinteger(row_requests(id) as ubigint);line.append_view(" requests");var dt=b.text(key_of("selected_text",sk),line.to_view(),Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurface));dash_lift_text(b,dt,10.5f*ts);b.child(det,dt);var pin=string_view("Pin release");if(app.has_pinned && app.pinned_release==id){pin=string_view("Unpin release")};var pb=dash_button(b,key_of("selected_pin",sk),ButtonProps.make(pin,CommandId.make(CMD_PIN),ButtonVariant.Secondary,ControlSize.Sm));b.child(det,pb);b.child(sel,det);b.child(c,sel)}
    b.child(parent,c)
}


func content_width(bp:Breakpoint,viewport_w:float) : float {
    var navw=220.0f;if(bp==Breakpoint.Sm){navw=168.0f}else if(bp==Breakpoint.Md){navw=196.0f}else if(bp==Breakpoint.Xl){navw=240.0f}
    var pad=16.0f;if(bp==Breakpoint.Sm){pad=12.0f};var w=viewport_w-navw-pad*2.0f;if(w<220.0f){w=220.0f};return w
}
@retained
func dash_lift_text(b:&mut ViewBuilder,n:NodeId,px:float) { if(px>0.0f && n.is_valid()){ b.transform(n,Transform2D.translate(0.0f,0.0f-px)) } }
@retained
func dash_lift_key(b:&mut ViewBuilder,k:Key,px:float) {
    if(px<=0.0f){return}
    switch(ui_internal::view_node_for_key(b,k)){Some(n)=>{dash_lift_text(b,n,px)}None()=>{}}
}
@retained
func dash_button(b:&mut ViewBuilder,key:Key,props:ButtonProps) : NodeId {
    var n=button(b,key,props)
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    dash_lift_key(b,key_of("btn_label",key.id()),10.2f*ts)
    return n
}
@retained
func dash_segmented(b:&mut ViewBuilder,key:Key,props:SegmentedControlProps) : NodeId {
    var n=segmented_control(b,key,props)
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var i:size_t=0u;while(i<props.options.size()){dash_lift_key(b,key_of("seg_t",(key.id()<<8u64)|(i as u64)),10.2f*ts);i=i+1u}
    return n
}
@retained
func dash_badge(b:&mut ViewBuilder,key:Key,props:BadgeProps) : NodeId {
    var n=badge(b,key,props)
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    dash_lift_key(b,key_of("badge_label",key.id()),8.0f*ts)
    return n
}
func dashboard_search_field(b:&mut ViewBuilder,key:Key,query:string_view) : NodeId {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var props=input_props("",query,"Search releases","","",false,CommandId.make(CMD_SEARCH),CommandId.make(CMD_SEARCH_CHANGE),CommandId.make(CMD_SEARCH_CLEAR),"dashboard_search")
    var root=search_field(b,key,props)
    b.style(root,Style.new().width(Dim.Px(280.0f*ts)))
    return root
}
func (app:&DashboardApp) header_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var sm=bp==Breakpoint.Sm || bp==Breakpoint.Md
    var head_gap=Space.SM;if(app.text_scale>=1.5f){head_gap=Space.LG}
    var head=b.column(key("dashboard_head"),Style.new().width(Dim.Fill()).gap(head_gap))
    var title_row=b.row(key("dashboard_title_row"),Style.new().width(Dim.Fill()).justify(Justify.SpaceBetween).align_items(Align.Start).gap(Space.MD))
    var hw0=content_width(bp,b.frame_data.viewport.size.width)
    var title_gap=Space.XS;if(app.text_scale>=1.5f){title_gap=Space.LG}
    var title_col=b.column(key("dashboard_title_col"),Style.new().width(Dim.Fill()).max_width(hw0).gap(title_gap))
    var title=b.text(key("dashboard_title"),"Analytics",Style.new().height(Dim.Px(48.0f*app.text_scale)).text(TextRole.H1).foreground(ColorToken.OnSurface));dash_lift_text(b,title,21.0f*app.text_scale);b.child(title_col,title)
    var subst=Style.new().width(Dim.Fill()).max_width(hw0).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap)
    if(app.text_scale<=1.25f){subst=subst.height(Dim.Px(22.0f*app.text_scale))}
    var sub=b.text(key("dashboard_sub"),"Release health and request telemetry from deterministic local demo data.",subst);dash_lift_text(b,sub,8.5f*app.text_scale);b.child(title_col,sub)
    var badge_node=dash_badge(b,key("dashboard_badge"),BadgeProps.make("Demo data",BadgeTone.Neutral))
    if(sm){b.child(title_col,badge_node);b.child(title_row,title_col)}else{b.child(title_row,title_col);b.child(title_row,badge_node)};b.child(head,title_row)
    var ranges=vector<string_view>();ranges.push("24h");ranges.push("7 days");ranges.push("30 days")
    var cv=ButtonVariant.Secondary;if(app.custom_active){cv=ButtonVariant.Primary}
    var search=dashboard_search_field(b,sk_search(),app.search_query.to_view())
    var min_row=690.0f*app.text_scale
    if(app.text_scale>=1.5f){min_row=980.0f}
    var stack_controls=sm || hw0<min_row
    if(stack_controls){
        var controls=b.column(key("dashboard_controls"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Start))
        var range=dash_segmented(b,key_of("dashboard_range",9u64),SegmentedControlProps.make(ranges.as_span(),range_index(app.range),CommandId.make(CMD_RANGE),false,"dashboard_range"));b.child(controls,range)
        if(sm && app.text_scale>=1.5f){
            var b1=b.row(key("dashboard_buttons"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
            var customb=dash_button(b,key_of("dashboard_custom",12u64),ButtonProps.make("Custom range",CommandId.make(CMD_RANGE_CUSTOM),cv,ControlSize.Sm));b.child(b1,customb)
            var refresh=dash_button(b,key_of("dashboard_refresh",10u64),ButtonProps.make("Refresh",CommandId.make(CMD_REFRESH),ButtonVariant.Primary,ControlSize.Sm));b.child(b1,refresh)
            b.child(controls,b1)
            var b2=b.row(key("dashboard_buttons_second"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
            var exportb=dash_button(b,key_of("dashboard_export",11u64),ButtonProps.make("Export",CommandId.make(CMD_EXPORT),ButtonVariant.Secondary,ControlSize.Sm));b.child(b2,exportb)
            b.child(controls,b2)
        } else {
            var buttons=b.row(key("dashboard_buttons"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
            var customb2=dash_button(b,key_of("dashboard_custom",12u64),ButtonProps.make("Custom range",CommandId.make(CMD_RANGE_CUSTOM),cv,ControlSize.Sm));b.child(buttons,customb2)
            var refresh2=dash_button(b,key_of("dashboard_refresh",10u64),ButtonProps.make("Refresh",CommandId.make(CMD_REFRESH),ButtonVariant.Primary,ControlSize.Sm));b.child(buttons,refresh2)
            var exportb2=dash_button(b,key_of("dashboard_export",11u64),ButtonProps.make("Export",CommandId.make(CMD_EXPORT),ButtonVariant.Secondary,ControlSize.Sm));b.child(buttons,exportb2)
            b.child(controls,buttons)
        }
        b.style(search,Style.new().width(Dim.Fill()));b.child(controls,search);b.child(head,controls)
    } else {
        var controls=b.row(key("dashboard_controls"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center).justify(Justify.SpaceBetween))
        var left=b.row(key("dashboard_controls_left"),Style.new().gap(Space.SM).align_items(Align.Center))
        var range=dash_segmented(b,key_of("dashboard_range",9u64),SegmentedControlProps.make(ranges.as_span(),range_index(app.range),CommandId.make(CMD_RANGE),false,"dashboard_range"));b.child(left,range)
        var customb=dash_button(b,key_of("dashboard_custom",12u64),ButtonProps.make("Custom range",CommandId.make(CMD_RANGE_CUSTOM),cv,ControlSize.Sm));b.child(left,customb)
        var refresh=dash_button(b,key_of("dashboard_refresh",10u64),ButtonProps.make("Refresh",CommandId.make(CMD_REFRESH),ButtonVariant.Primary,ControlSize.Sm));b.child(left,refresh)
        var exportb=dash_button(b,key_of("dashboard_export",11u64),ButtonProps.make("Export",CommandId.make(CMD_EXPORT),ButtonVariant.Secondary,ControlSize.Sm));b.child(left,exportb)
        if(app.text_scale>=1.5f){b.style(search,Style.new().width(Dim.Fill()))}
        b.child(controls,left);b.child(controls,search);b.child(head,controls)
    }
    if(app.custom_active){
        var dw=420.0f;if(hw0<dw){dw=hw0};if(dw<300.0f){dw=300.0f}
        var rp=DateRangePickerProps.make("Custom range",app.custom_start,app.custom_end,app.custom_hover,app.custom_month,app.custom_open,UiDate.make(0i32,0u8,0u8),UiDate.make(0i32,0u8,0u8),CommandId.make(CMD_CUSTOM_DAY),CommandId.make(CMD_CUSTOM_PREV),CommandId.make(CMD_CUSTOM_NEXT),CommandId.make(CMD_CUSTOM_OPEN),CommandId.make(CMD_CUSTOM_APPLY),CommandId.make(CMD_CUSTOM_CANCEL),true,false,false,"dashboard_custom_range")
        var rnode=date_range_picker(b,key("dashboard_custom_range"),rp);b.style(rnode,Style.new().width(Dim.Px(dw)));b.child(head,rnode)
    }
    if(app.status_message.size()>0u){var msg=b.text(key("dashboard_status"),app.status_message.to_view(),Style.new().height(Dim.Px(22.0f*app.text_scale)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(head,msg)}
    b.child(parent,head)
}
func (app:&DashboardApp) kpi_row(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var v0=format_compact(app.kpi_requests);var v1=format_pct(app.kpi_errors,app.kpi_requests);var v2=format_latency(app.kpi_latency_total,app.order.size() as u64);var v3=format_compact(app.kpi_users)
    if(bp==Breakpoint.Sm){
        var r0=b.row(key("kpi_row_0"),Style.new().width(Dim.Fill()).gap(Space.SM));kpi_card(b,r0,key_of("kpi",0u64),"Requests",v0.to_view(),"+8.4% vs prior",StatDeltaTone.Neutral);b.child(parent,r0)
        var r1=b.row(key("kpi_row_1"),Style.new().width(Dim.Fill()).gap(Space.SM));kpi_card(b,r1,key_of("kpi",1u64),"Error rate",v1.to_view(),"-0.12 pp",StatDeltaTone.Neutral);b.child(parent,r1)
        var r2=b.row(key("kpi_row_2"),Style.new().width(Dim.Fill()).gap(Space.SM));kpi_card(b,r2,key_of("kpi",2u64),"p95 latency",v2.to_view(),"-14 ms",StatDeltaTone.Neutral);b.child(parent,r2)
        var r3=b.row(key("kpi_row_3"),Style.new().width(Dim.Fill()).gap(Space.SM));kpi_card(b,r3,key_of("kpi",3u64),"Active users",v3.to_view(),"+3.1% vs prior",StatDeltaTone.Neutral);b.child(parent,r3)
    } else if(bp==Breakpoint.Md){
        var r0=b.row(key("kpi_row_0"),Style.new().width(Dim.Fill()).gap(Space.SM));kpi_card(b,r0,key_of("kpi",0u64),"Requests",v0.to_view(),"+8.4% vs prior",StatDeltaTone.Neutral);kpi_card(b,r0,key_of("kpi",1u64),"Error rate",v1.to_view(),"-0.12 pp",StatDeltaTone.Neutral);b.child(parent,r0)
        var r1=b.row(key("kpi_row_1"),Style.new().width(Dim.Fill()).gap(Space.SM));kpi_card(b,r1,key_of("kpi",2u64),"p95 latency",v2.to_view(),"-14 ms",StatDeltaTone.Neutral);kpi_card(b,r1,key_of("kpi",3u64),"Active users",v3.to_view(),"+3.1% vs prior",StatDeltaTone.Neutral);b.child(parent,r1)
    } else {
        var row=b.row(key("kpi_row_wide"),Style.new().width(Dim.Fill()).gap(Space.MD));kpi_card(b,row,key_of("kpi",0u64),"Requests",v0.to_view(),"+8.4% vs prior",StatDeltaTone.Neutral);kpi_card(b,row,key_of("kpi",1u64),"Error rate",v1.to_view(),"-0.12 pp",StatDeltaTone.Neutral);kpi_card(b,row,key_of("kpi",2u64),"p95 latency",v2.to_view(),"-14 ms",StatDeltaTone.Neutral);kpi_card(b,row,key_of("kpi",3u64),"Active users",v3.to_view(),"+3.1% vs prior",StatDeltaTone.Neutral);b.child(parent,row)
    }
}
func (app:&DashboardApp) overview_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var pw=content_width(bp,b.frame_data.viewport.size.width);var page=b.column(key("dashboard_overview"),Style.new().width(Dim.Px(pw)).gap(Space.LG));app.kpi_row(b,page,bp)
    var charts=b.row(key("dashboard_charts"),Style.new().width(Dim.Fill()).gap(Space.MD))
    if(bp==Breakpoint.Sm || bp==Breakpoint.Md){charts=b.column(key("dashboard_charts"),Style.new().width(Dim.Fill()).gap(Space.MD))}
    chart_card(b,charts,k_chart_line(),&app.line);chart_card(b,charts,k_chart_area(),&app.area);b.child(page,charts)
    var lower=b.row(key("dashboard_lower"),Style.new().width(Dim.Fill()).gap(Space.MD))
    if(bp==Breakpoint.Sm || bp==Breakpoint.Md){lower=b.column(key("dashboard_lower"),Style.new().width(Dim.Fill()).gap(Space.MD))}
    chart_card(b,lower,k_chart_bar(),&app.bar)
    var tv_h=198.0f;table_card(b,lower,key_of("dashboard_overview_table",71u64),app,tv_h,"Latest releases",false,true);b.child(page,lower);b.child(parent,page)
}
func (app:&DashboardApp) releases_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var pw=content_width(bp,b.frame_data.viewport.size.width);var page=b.column(key("dashboard_releases"),Style.new().width(Dim.Px(pw)).gap(Space.LG));var h=360.0f
    var compact=bp==Breakpoint.Sm || bp==Breakpoint.Md;table_card(b,page,key_of("dashboard_full_table",72u64),app,h,"Release stream",true,compact);b.child(parent,page)
}
func (app:&DashboardApp) state_view(b:&mut ViewBuilder,parent:NodeId,bp:Breakpoint) {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var pw=content_width(bp,b.frame_data.viewport.size.width);var c=panel(b,key("dashboard_state_panel"),"Data status","");b.style(c,Style.new().width(Dim.Px(pw)))
    var body=b.column(key("dashboard_state_body"),Style.new().width(Dim.Fill()).padding(Insets{left:0.0f,top:20.0f*ts,right:0.0f,bottom:20.0f*ts}).gap(Space.MD))
    if(app.data_state==STATE_LOADING){
        var r0=b.row(key("dashboard_loading_spinner_row"),Style.new().width(Dim.Fill()).justify(Justify.Center).align_items(Align.Center));var sp=spinner(b,key("dashboard_spinner"),SpinnerProps.make(32.0f,"Loading demo data",FeedbackTone.Info,true));b.child(r0,sp);b.child(body,r0)
        var r1=b.row(key("dashboard_loading_text_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var msg=b.text(key("dashboard_loading_text"),"Refreshing demo telemetry…",Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.BodyStrong).foreground(ColorToken.OnSurface));b.child(r1,msg);b.child(body,r1)
        var skrow=b.row(key("dashboard_skeleton_row"),Style.new().width(Dim.Fill()).gap(Space.SM).justify(Justify.Center));var sw=(pw-32.0f-24.0f)/3.0f;if(sw<80.0f){sw=80.0f}
        var s1=skeleton(b,key("dashboard_skeleton_1"),SkeletonProps.make(sw,72.0f,Radius.MD,"",false));b.child(skrow,s1);var s2=skeleton(b,key("dashboard_skeleton_2"),SkeletonProps.make(sw,72.0f,Radius.MD,"",false));b.child(skrow,s2);var s3=skeleton(b,key("dashboard_skeleton_3"),SkeletonProps.make(sw,72.0f,Radius.MD,"",false));b.child(skrow,s3);b.child(body,skrow)
    } else if(app.data_state==STATE_EMPTY){
        var ec=b.column(key("dashboard_empty"),Style.new().width(Dim.Fill()).gap(Space.SM))
        var r0=b.row(key("dashboard_empty_icon_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var ic=b.text(key_of("empty_icon",key("dashboard_empty").id()),"○",Style.new().height(Dim.Px(36.0f*ts)).text(TextRole.H2).foreground(ColorToken.OnSurfaceFaint));dash_lift_text(b,ic,7.0f*ts);b.child(r0,ic);b.child(ec,r0)
        var r1=b.row(key("dashboard_empty_title_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var title=b.text(key_of("empty_title",key("dashboard_empty").id()),"No releases match this view",Style.new().height(Dim.Px(28.0f*ts)).text(TextRole.H4).foreground(ColorToken.OnSurface));dash_lift_text(b,title,10.0f*ts);b.child(r1,title);b.child(ec,r1)
        var r2=b.row(key("dashboard_empty_body_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var eb=b.text(key_of("empty_body",key("dashboard_empty").id()),"Clear the search to restore the demo release stream.",Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));dash_lift_text(b,eb,10.5f*ts);b.child(r2,eb);b.child(ec,r2)
        var r3=b.row(key("dashboard_empty_action_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var ab=dash_button(b,key("dashboard_empty_action"),ButtonProps.make("Clear search",CommandId.make(CMD_SEARCH_CLEAR),ButtonVariant.Primary,ControlSize.Md));b.child(r3,ab);b.child(ec,r3)
        b.semantics(ec,kit_sem(Role.Status,"No releases match this view"));b.test_id(ec,"dashboard_empty");b.child(body,ec)
    } else {
        var errc=b.column(key("dashboard_error"),Style.new().width(Dim.Fill()).gap(Space.SM))
        var r0=b.row(key("dashboard_error_icon_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var eic=b.text(key_of("error_icon",key("dashboard_error").id()),"!",Style.new().height(Dim.Px(36.0f*ts)).text(TextRole.H2).foreground(ColorToken.Danger));dash_lift_text(b,eic,7.0f*ts);b.child(r0,eic);b.child(errc,r0)
        var r1=b.row(key("dashboard_error_title_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var et=b.text(key_of("error_title",key("dashboard_error").id()),"Demo telemetry unavailable",Style.new().height(Dim.Px(28.0f*ts)).text(TextRole.H4).foreground(ColorToken.OnSurface));dash_lift_text(b,et,10.0f*ts);b.child(r1,et);b.child(errc,r1)
        var r2=b.row(key("dashboard_error_body_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var ed=b.text(key_of("error_body",key("dashboard_error").id()),"The local demo source returned an error. No network request was made.",Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));dash_lift_text(b,ed,10.5f*ts);b.child(r2,ed);b.child(errc,r2)
        var r3=b.row(key("dashboard_error_retry_row"),Style.new().width(Dim.Fill()).justify(Justify.Center));var rb=dash_button(b,key("dashboard_error_retry"),ButtonProps.make("Retry",CommandId.make(CMD_REFRESH),ButtonVariant.Danger,ControlSize.Md));b.child(r3,rb);b.child(errc,r3)
        var esem=kit_sem(Role.Alert,"Demo telemetry unavailable");esem.description="The local demo source returned an error. No network request was made.";esem.states.live=2u8;b.semantics(errc,esem);b.test_id(errc,"dashboard_error");b.child(body,errc)
    }
    b.child(c,body);b.child(parent,c)
}
impl Application for DashboardApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> {
        self.apply_theme(ctx)
        if(self.start_focus==1u8){ctx.focus(sk_search());var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}
        else if(self.start_focus==2u8){ctx.focus(k_row(0u64))}
        else if(self.start_focus==3u8){ctx.focus(k_sort_col(0u64))}
        else if(self.start_focus==4u8){ctx.focus(key_of("dashboard_refresh",10u64))}
        else if(self.start_focus==5u8){ctx.focus(key_of("dashboard_export",11u64))}
        else if(self.start_focus==6u8){self.open_palette(ctx)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.KeyDown && !self.table_resize.active){self.table_resize_dragged=false}
        if(ev.kind==EventKind.Focus){if(ev.key.equals_key(sk_search())){var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}else if(ev.key.equals_key(sk_palette_search())){var _=ctx.begin_edit(text_input_edit_key(sk_palette_search()),self.palette_query.to_view(),false,false,0u32)}}
        if(ev.kind==EventKind.TextInput || ev.kind==EventKind.KeyDown){self.sync_fields(ctx)}
        if(ev.kind==EventKind.KeyDown){
            if(ev.modifiers.ctrl && ev.key_code==KeyCode.K){self.open_palette(ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.R){self.dispatch_command(CMD_REFRESH)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.E){self.dispatch_command(CMD_EXPORT)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.F){ctx.focus(sk_search());var _=ctx.begin_edit(text_input_edit_key(sk_search()),self.search_query.to_view(),false,false,0u32)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Equal){self.step_text_scale(1i32,ctx)}
            else if(ev.modifiers.ctrl && ev.key_code==KeyCode.Minus){self.step_text_scale(-1i32,ctx)}
            else if(ev.key_code==KeyCode.Escape){self.palette_open=false}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit1){self.page=0u8}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit2){self.page=1u8}
            else if(ev.modifiers.alt && ev.key_code==KeyCode.Digit3){self.page=1u8}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.D){if(self.theme_mode==ThemeMode.Dark){self.theme_mode=ThemeMode.Light}else{self.theme_mode=ThemeMode.Dark};self.apply_theme(ctx)}
            else if(ev.modifiers.ctrl && ev.modifiers.shift && ev.key_code==KeyCode.C){if(self.density==Density.Compact){self.density=Density.Comfortable}else{self.density=Density.Compact};self.apply_theme(ctx)}
            else if(!ctx.is_focused(sk_search())){
                if(ev.key_code==KeyCode.Down){self.move_selection_mods(1i32,ev.modifiers)}
                else if(ev.key_code==KeyCode.Up){self.move_selection_mods(-1i32,ev.modifiers)}
                else if(ev.key_code==KeyCode.PageDown){self.move_selection_mods(10i32,ev.modifiers)}
                else if(ev.key_code==KeyCode.PageUp){self.move_selection_mods(-10i32,ev.modifiers)}
                else if(ev.key_code==KeyCode.Home){self.table_selection.apply(0u32,ev.modifiers);self.table_selected=self.table_selection.primary;self.table_offset=0.0f}
                else if(ev.key_code==KeyCode.End && self.order.size()>0u){var last=(self.order.size() as u32)-1u32;self.table_selection.apply(last,ev.modifiers);self.table_selected=self.table_selection.primary;self.table_offset=table_ensure_visible(self.table_selected,self.table_offset,self.table_row_h(),self.table_viewport())}
            }
        }
        if(ev.kind==EventKind.Press && ev.pointer_button==1u8){
            var rc=table_resize_column_for_key(self.table_root_key(),ev.key,4u32)
            switch(rc){Some(col)=>{self.table_resize.begin(col,ev.local_x,self.table_widths[col as size_t]);self.table_resize_dragged=false}None()=>{}}
        }
        if(ev.kind==EventKind.PointerMove && self.table_resize.active){
            var col=self.table_resize.column
            if(col<4u32){var w=self.table_resize.width_at(ev.local_x,56.0f,320.0f);if(w!=self.table_widths[col as size_t]){self.table_widths[col as size_t]=w;self.table_resize_dragged=true};ctx.request_view()}
        }
        if(ev.kind==EventKind.Release && self.table_resize.active){
            var col=self.table_resize.column
            if(col<4u32){var w=self.table_resize.width_at(ev.local_x,56.0f,320.0f);if(w!=self.table_widths[col as size_t]){self.table_widths[col as size_t]=w;self.table_resize_dragged=true}}
            self.table_resize.end()
            if(self.table_resize_dragged){self.status_message=string("Column resized.")}
        }
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{self.handle_command(p.id.raw(),ev.modifiers,ctx)}default=>{}}}
        if(ev.kind==EventKind.Scroll){self.scroll_by(ev.scroll_dy)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func move_selection(&mut self,delta:i32) {
        self.move_selection_mods(delta,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false})
    }
    public func move_selection_mods(&mut self,delta:i32,mods:Modifiers) {
        if(self.order.size()==0u){return};var p=self.table_selected as i64+delta as i64;if(p<0i64){p=0i64};var n=(self.order.size() as i64)-1i64;if(p>n){p=n};self.table_selection.apply(p as u32,mods);self.table_selected=self.table_selection.primary;self.table_offset=table_ensure_visible(self.table_selected,self.table_offset,self.table_row_h(),self.table_viewport())
    }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var bp=frame.viewport.breakpoint
        var body=b.row(key("dashboard_body"),Style.new().width(Dim.Fill()).height(Dim.Fill()));b.child(root,body)
        var nav_items=vector<SidebarItem>();nav_items.push(SidebarItem.make("Overview",CommandId.make(CMD_NAV_OVERVIEW),self.page==0u8,false,0u32,"","dashboard_nav_overview"));nav_items.push(SidebarItem.make("Releases",CommandId.make(CMD_NAV_RELEASES),self.page==1u8,false,0u32,"","dashboard_nav_releases"));var secs=vector<SidebarSection>();secs.push(SidebarSection.make("",nav_items.as_span()))
        var nav_w=220.0f;if(bp==Breakpoint.Sm){nav_w=168.0f}else if(bp==Breakpoint.Md){nav_w=196.0f}else if(bp==Breakpoint.Xl){nav_w=240.0f}
        var sbk=key_of("dashboard_sidebar",8u64)
        var sb=sidebar(b,sbk,SidebarProps.make(self.sidebar_collapsed,secs.as_span(),CommandId.make(CMD_TOGGLE_SIDEBAR),nav_w,"dashboard_sidebar","Pulse"));b.child(body,sb.root)
        var sbid=sbk.id();var sbt=b.frame_data.text_scale;if(sbt<=0.0f){sbt=1.0f}
        dash_lift_key(b,key_of("sidebar_toggle_text",sbid),14.0f*sbt)
        var si:u64=0u64;while(si<2u64){var ik=key_of("sidebar_item",(sbid<<16u64)|si);dash_lift_key(b,key_of("sidebar_label",ik.id()),12.0f*sbt);si=si+1u64}
        var pad=Space.LG;if(bp==Breakpoint.Sm){pad=Space.MD}
        // P6.6b: on HiDPI/narrow viewports the header alone fills the window;
        // scroll the whole main column so every control (charts, table rows)
        // stays in the hit/focus ring. Wide 1x keeps the original structure.
        var content:NodeId
        if(frame.scale>1.0f || bp==Breakpoint.Sm || bp==Breakpoint.Md) {
            var outer=b.scroll(key("dashboard_main_scroll"),Style.new().width(Dim.Fill()).height(Dim.Fill()),Axis.Vertical);b.child(body,outer)
            var main=b.column(key("dashboard_main"),Style.new().width(Dim.Fill()).padding_all(pad).gap(Space.MD));b.child(outer,main)
            self.header_view(b,main,bp)
            content=b.column(key("dashboard_content"),Style.new().width(Dim.Fill()).gap(Space.MD));b.child(main,content)
        } else {
            var main=b.column(key("dashboard_main"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(pad).gap(Space.MD));b.child(body,main);self.header_view(b,main,bp)
            content=b.scroll(key("dashboard_content"),Style.new().width(Dim.Fill()).height(Dim.Fill()),Axis.Vertical);b.child(main,content)
        }
        if(self.data_state==STATE_READY){if(self.page==0u8){self.overview_view(b,content,bp)}else{self.releases_view(b,content,bp)}}else{self.state_view(b,content,bp)}
        if(self.palette_open){var pcs=vector<PaletteCommand>();pcs.push(PaletteCommand.make("Overview",CommandId.make(CMD_NAV_OVERVIEW),"Navigate","Alt+1"));pcs.push(PaletteCommand.make("Releases",CommandId.make(CMD_NAV_RELEASES),"Navigate","Alt+2"));pcs.push(PaletteCommand.make("24 hours",CommandId.make(CMD_RANGE),"Range"));pcs.push(PaletteCommand.make("7 days",CommandId.make(CMD_RANGE+1u32),"Range"));pcs.push(PaletteCommand.make("30 days",CommandId.make(CMD_RANGE+2u32),"Range"));pcs.push(PaletteCommand.make("Refresh demo data",CommandId.make(CMD_REFRESH),"Actions","Ctrl+R"));pcs.push(PaletteCommand.make("Export demo data",CommandId.make(CMD_EXPORT),"Actions","Ctrl+E"));pcs.push(PaletteCommand.make("Show loading",CommandId.make(CMD_STATE+1u32),"Demo state"));pcs.push(PaletteCommand.make("Show empty",CommandId.make(CMD_STATE+2u32),"Demo state"));pcs.push(PaletteCommand.make("Show error",CommandId.make(CMD_STATE+3u32),"Demo state"));var pal=command_palette(b,sk_palette(),CommandPaletteProps.make(true,self.palette_query.to_view(),pcs.as_span(),root,0u32,420.0f,OverlayPlacement.Center,"dashboard_palette"));if(pal.is_valid()){b.child(root,pal)}}
        return Result.Ok<NodeId,UiError>(root)
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> {
        var ck=key_of("chart",k_chart_line().id());if(canvas.key.equals_key(key_of("plot",ck.id()))){chart_paint(&self.line,canvas,p)}
        ck=key_of("chart",k_chart_area().id());if(canvas.key.equals_key(key_of("plot",ck.id()))){chart_paint(&self.area,canvas,p)}
        ck=key_of("chart",k_chart_bar().id());if(canvas.key.equals_key(key_of("plot",ck.id()))){chart_paint(&self.bar,canvas,p)}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
} // namespace ui_dashboard
