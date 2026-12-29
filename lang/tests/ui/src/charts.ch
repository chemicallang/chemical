// P4.12 chart component tests and 10k paint benchmark.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::new_painter;

public namespace chart_tests {
func cfail(name:*char):bool{unsafe{printf("charts FAIL %s\n",name)};return false}
func cmods():Modifiers{return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false}}
func same(a:string_view,b:string_view):bool{if(a.size()!=b.size()){return false};var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true}
func pts(n:size_t) : vector<ChartPoint> {
    var v=vector<ChartPoint>();var i:size_t=0u
    while(i<n){var x=i as float;var y=50.0f+((i%17u) as float)+5.0f*((i%3u) as float);v.push(ChartPoint.make(x,y));i=i+1u}
    return v
}
func series(name:string_view, n:size_t, color:ColorToken) : ChartSeries { return ChartSeries.make(name,pts(n),color) }
func line_chart() : Chart { var c=Chart.make(ChartKind.Line,"Requests",180.0f);c.add_series(series("Web",100u,ColorToken.Chart1));c.add_series(series("Workers",100u,ColorToken.Chart2));return c }
func bar_chart() : Chart { var c=Chart.make(ChartKind.Bar,"By service",180.0f);c.labels.push("Web");c.labels.push("API");c.labels.push("Data");var a=vector<ChartPoint>();a.push(ChartPoint.make(0.0f,40.0f));a.push(ChartPoint.make(1.0f,65.0f));a.push(ChartPoint.make(2.0f,30.0f));c.add_series(ChartSeries.make("Now",a,ColorToken.Chart1));var b=vector<ChartPoint>();b.push(ChartPoint.make(0.0f,22.0f));b.push(ChartPoint.make(1.0f,28.0f));b.push(ChartPoint.make(2.0f,18.0f));c.add_series(ChartSeries.make("Prev",b,ColorToken.Chart2));return c }
func pie_chart() : Chart { var c=Chart.make(ChartKind.Donut,"Traffic",180.0f);c.labels.push("Web");c.labels.push("API");c.labels.push("Data");c.values.push(50.0f);c.values.push(30.0f);c.values.push(20.0f);return c }
func heat_chart() : Chart { var c=Chart.make(ChartKind.Heatmap,"Activity",180.0f);c.rows=3u32;c.cols=4u32;var i:u32=0u32;while(i<12u32){c.values.push((i*7u32%11u32) as float);i=i+1u32};return c }

func builder_checks() : bool {
    var b=ui_internal::new_view_builder(512u32,720.0f,700.0f);var root=ui_internal::view_root(&b)
    var line=line_chart();var lv=chart_view(&mut b,key("line"),&line);b.child(root,lv)
    var area=line_chart();area.kind=ChartKind.Area;var av=chart_view(&mut b,key("area"),&area);b.child(root,av)
    var bar=bar_chart();var bv=chart_view(&mut b,key("bar"),&bar);b.child(root,bv)
    var scatter=line_chart();scatter.kind=ChartKind.Scatter;var sv=chart_view(&mut b,key("scatter"),&scatter);b.child(root,sv)
    var pie=pie_chart();var pv=chart_view(&mut b,key("pie"),&pie);b.child(root,pv)
    var heat=heat_chart();var hv=chart_view(&mut b,key("heat"),&heat);b.child(root,hv)
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return cfail("builder-diagnostic")}
    var sem=ui_internal::view_semantics(&b,lv);var Some(sv1)=sem else return cfail("line-semantics")
    if(sv1.role!=Role.Canvas || sv1.description.size()<5u){return cfail("line-a11y")}
    var tl=chart_tick_label(25.0f);if(!same(tl.to_view(),"25.0")){return cfail("tick-label")}
    var d=chart_domain(&line);if(d.w<=0.0f || d.h<=0.0f){return cfail("domain")}
    var ticks=chart_ticks(&line);if(ticks[0]>=ticks[4]){return cfail("ticks")}
    line.selected=2i32;var tip=chart_tooltip(&line);if(tip.size()==0u){return cfail("tooltip")}
    var sum=chart_summary(&line);if(sum.size()<10u){return cfail("summary")}
    var load=Chart.make(ChartKind.Line,"Loading",120.0f);load.state=ChartState.Loading;var lv2=chart_view(&mut b,key("loading"),&load);b.child(root,lv2)
    var empty=Chart.make(ChartKind.Bar,"Empty",120.0f);empty.state=ChartState.Empty;var ev=chart_view(&mut b,key("empty"),&empty);b.child(root,ev)
    var err=Chart.make(ChartKind.Line,"Error",120.0f);err.state=ChartState.Error;err.error_text="Unavailable";var xv=chart_view(&mut b,key("error"),&err);b.child(root,xv)
    if(ui_internal::view_diagnostic_count(&b)!=0u32){return cfail("state-diagnostic")}
    // Reduced motion disables canvas animation.
    var anim=Chart.make(ChartKind.Line,"",80.0f);anim.show_legend=false;anim.animated=true;var ab=ui_internal::new_view_builder(32u32,320.0f,200.0f);ab.frame_data.reduced_motion=true;var ar=ui_internal::view_root(&ab);var av2=chart_view(&mut ab,key("anim"),&anim);ab.child(ar,av2);var fr=ui_internal::view_child_at(&ab,av2,0u32);var Some(frn)=fr else return cfail("anim-frame");var rt=ui_internal::view_child_at(&ab,frn,1u32);var Some(rtn)=rt else return cfail("anim-right");var cv=ui_internal::view_child_at(&ab,rtn,0u32);var Some(cvn)=cv else return cfail("anim-child");if(ui_internal::view_has_animation(&ab,cvn)){return cfail("reduced-motion")}
    return true
}

@direct_init public struct ChartApp { var chart:Chart; var commands:u32; var focus:bool }
impl Application for ChartApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{if(self.focus){ctx.focus(key("chart"))};return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface));var v=chart_view(b,key("chart"),&self.chart);b.child(root,v);return Result.Ok<NodeId,UiError>(root)}
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{if(ev.kind==EventKind.KeyDown){if(ev.key_code==KeyCode.Right){self.chart.selected=self.chart.selected+1i32};if(ev.key_code==KeyCode.Left && self.chart.selected>0i32){self.chart.selected=self.chart.selected-1i32}};if(ev.kind==EventKind.Command){self.commands=self.commands+1u32};return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{if(canvas.key.equals_key(key_of("plot",key("chart").id()))){chart_paint(&self.chart,canvas,p)};return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func opts() : Options { var o=Options.make();o.width=720;o.height=320;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func interaction_checks() : bool {
    var c=line_chart();c.selection_command=CommandId.make(9100u32);var a=ChartApp{chart:c,commands:0u32,focus:true};headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,cmods(),false,"");headless_input_key(EventKind.KeyDown,KeyCode.Enter,cmods(),false,"");if(!(run_headless(&mut a,opts()) is Result.Ok)){return cfail("interaction-run")};if(a.chart.selected!=1i32 || a.commands!=1u32){return cfail("selection-command")};return true
}
func perf_checks() : bool {
    var c=Chart.make(ChartKind.Line,"",220.0f);c.add_series(series("10k",10000u,ColorToken.Chart1));var ds=DisplayState.new(50000u32);var th=Theme.light();var p=unsafe(ui_internal::new_painter(&raw mut ds.list,&raw mut th,Size.new(640.0f,240.0f)));var cp=CanvasPaint{node:zeroed<NodeId>(),key:key("perf"),id:CanvasId.zero(),bounds:Rect.new(0.0f,0.0f,640.0f,240.0f),scale:1.0f}
    var times:[5]i64;var i:size_t=0u;while(i<5u){var t=std::chrono::Instant.now();chart_paint(&c,cp,&mut p);times[i]=t.elapsed().as_micros();i=i+1u};var j=0u;while(j<5u){var k=j+1u;while(k<5u){if(times[k]<times[j]){var z=times[j];times[j]=times[k];times[k]=z};k=k+1u};j=j+1u};unsafe{printf("chart_10k_paint_us p50=%ld p95=%ld p99=%ld\n",times[2],times[4],times[4])};return true
}
public func run() : bool { if(!builder_checks()){return false};if(!interaction_checks()){return false};if(!perf_checks()){return false};return true }
}
