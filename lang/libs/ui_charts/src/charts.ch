// P4.12 charts v1. Canvas-backed, token-themed, no external chart library.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public enum ChartKind { Line, Area, Bar, Scatter, Pie, Donut, Heatmap }
public enum ChartState { Ready, Loading, Empty, Error }
public enum ChartBarMode { Grouped, Stacked }

@direct_init
public struct ChartPoint {
    var x : float
    var y : float
    @make func make(x : float, y : float) : ChartPoint { return ChartPoint{x:x,y:y} }
}
@direct_init
public struct ChartSeries {
    var label : string_view
    var points : vector<ChartPoint>
    var color : ColorToken
    @make func make(label : string_view, points : vector<ChartPoint>, color : ColorToken = ColorToken.Chart1) : ChartSeries {
        return ChartSeries{label:label,points:points,color:color}
    }
}

@direct_init
public struct Chart {
    var kind : ChartKind
    var state : ChartState
    var title : string_view
    var series : vector<ChartSeries>
    var labels : vector<string_view>
    var values : vector<float>
    var rows : u32
    var cols : u32
    var x_label : string_view
    var y_label : string_view
    var min_x : float
    var max_x : float
    var min_y : float
    var max_y : float
    var domain_set : bool
    var show_grid : bool
    var show_legend : bool
    var show_tooltip : bool
    var selected : i32
    var selection_command : CommandId
    var bar_mode : ChartBarMode
    var animated : bool
    var error_text : string_view
    var height : float
    var test_id : string_view

    @make func make(kind : ChartKind, title : string_view = "", height : float = 220.0f) : Chart {
        return Chart {
            kind:kind, state:ChartState.Ready, title:title,
            series:vector<ChartSeries>(), labels:vector<string_view>(), values:vector<float>(),
            rows:0u32, cols:0u32, x_label:"", y_label:"",
            min_x:0.0f, max_x:0.0f, min_y:0.0f, max_y:0.0f, domain_set:false,
            show_grid:true, show_legend:true, show_tooltip:true, selected:0i32,
            selection_command:CommandId.make(0u32), bar_mode:ChartBarMode.Grouped,
            animated:false, error_text:"", height:height, test_id:""
        }
    }
    public func add_series(&mut self, series : ChartSeries) { self.series.push(series) }
    public func add_value(&mut self, value : float) { self.values.push(value) }
    public func add_label(&mut self, label : string_view) { self.labels.push(label) }
    public func set_domain(&mut self, minx : float, maxx : float, miny : float, maxy : float) {
        self.min_x=minx;self.max_x=maxx;self.min_y=miny;self.max_y=maxy;self.domain_set=true
    }
    public func count(&self) : size_t { return self.series.size() }
}

func chart_tone(c : ColorToken) : ColorToken { return c }
func chart_alpha(c : Color, a : u8) : Color { return Color.rgba(c.r,c.g,c.b,a) }
func chart_byte(v : float) : u8 { if(v<=0.0f){return 0u8};if(v>=255.0f){return 255u8};return (v+0.5f) as u8 }
func chart_mix(a : Color, b : Color, t : float) : Color {
    var x=t;if(x<0.0f){x=0.0f};if(x>1.0f){x=1.0f}
    return Color.rgba(chart_byte(a.r as float+(b.r as float-a.r as float)*x),chart_byte(a.g as float+(b.g as float-a.g as float)*x),chart_byte(a.b as float+(b.b as float-a.b as float)*x),255u8)
}
func chart_tick(v : float) : string { var s=string();s.append_float(v,1);return s }
// Readable axis labels: compact thousands/millions for large values, integer
// ticks for wide spans and fixed decimals only for narrow spans. This keeps
// default chart axes short enough to avoid colliding with each other.
func chart_axis_label(v : float, span : float) : string {
    var s=string()
    var av=v;if(av<0.0f){av=0.0f-av}
    if(av>=1000000.0f || span>=1000000.0f){s.append_float(v/1000000.0f,1);s.append('M');return s}
    if(av>=10000.0f || span>=10000.0f){s.append_float(v/1000.0f,1);s.append('K');return s}
    if(span>=10.0f){var iv=0i32;if(v>=0.0f){iv=(v+0.5f) as i32}else{iv=(v-0.5f) as i32};s.append_integer(iv as int);return s}
    if(span>=1.0f){s.append_float(v,1);return s}
    s.append_float(v,2);return s
}
func chart_min(a : float, b : float) : float { if(a<b){return a};return b }
func chart_max(a : float, b : float) : float { if(a>b){return a};return b }
func chart_finite(v : float) : bool { if(v!=v){return false};if(v-v!=0.0f){return false};return true }
func chart_abs(v : float) : float { if(v<0.0f){return 0.0f-v};return v }
func chart_sin(x : float) : float { var k=(x/6.283185307179586f) as int;var y=x-(k as float)*6.283185307179586f;if(y>3.141592653589793f){y=y-6.283185307179586f};if(y<0.0f-3.141592653589793f){y=y+6.283185307179586f};var y2=y*y;return y*(1.0f-y2/6.0f+y2*y2/120.0f-y2*y2*y2/5040.0f+y2*y2*y2*y2/362880.0f) }
func chart_cos(x : float) : float { var k=(x/6.283185307179586f) as int;var y=x-(k as float)*6.283185307179586f;if(y>3.141592653589793f){y=y-6.283185307179586f};if(y<0.0f-3.141592653589793f){y=y+6.283185307179586f};var y2=y*y;return 1.0f-y2/2.0f+y2*y2/24.0f-y2*y2*y2/720.0f+y2*y2*y2*y2/40320.0f }

public func chart_domain(c : &Chart) : Rect {
    unsafe {
    var minx=0.0f;var maxx=1.0f;var miny=0.0f;var maxy=1.0f;var first=true
    if(c.domain_set){minx=c.min_x;maxx=c.max_x;miny=c.min_y;maxy=c.max_y}
    else {
        var si:size_t=0u
        while(si<c.series.size()){
            var s=unsafe(c.series.get_ptr(si));var pi:size_t=0u
            while(pi<s.points.size()){
                var p=unsafe(s.points.get_ptr(pi)[0])
                if(chart_finite(p.x) && chart_finite(p.y)){
                    if(first){minx=p.x;maxx=p.x;miny=p.y;maxy=p.y;first=false}
                    else {minx=chart_min(minx,p.x);maxx=chart_max(maxx,p.x);miny=chart_min(miny,p.y);maxy=chart_max(maxy,p.y)}
                }
                pi=pi+1u
            }
            si=si+1u
        }
        var vi:size_t=0u
        while(vi<c.values.size()){
            var v=unsafe(c.values.get_ptr(vi)[0])
            if(chart_finite(v)){if(first){miny=0.0f;maxy=v;first=false}else{miny=chart_min(miny,0.0f);maxy=chart_max(maxy,v)}}
            vi=vi+1u
        }
        if(c.kind==ChartKind.Bar){
            minx=0.0f;var n=c.labels.size();if(n>0u32){maxx=(n-1u) as float};miny=0.0f
            if(c.bar_mode==ChartBarMode.Stacked){
                if(n==0u32){var si0:size_t=0u;while(si0<c.series.size()){var s0=unsafe(c.series.get_ptr(si0));var pi0:size_t=0u;while(pi0<s0.points.size()){var p0=unsafe(s0.points.get_ptr(pi0)[0]);var px0=p0.x as u32;if(px0+1u>n){n=px0+1u};pi0=pi0+1u};si0=si0+1u}}
                var ci:u32=0u32;var smax=0.0f
                while(ci<n){var sum=0.0f;var si1:size_t=0u;while(si1<c.series.size()){var s1=unsafe(c.series.get_ptr(si1));var pi1:size_t=0u;while(pi1<s1.points.size()){var p1=unsafe(s1.points.get_ptr(pi1)[0]);if((p1.x as u32)==ci){sum=sum+p1.y};pi1=pi1+1u};si1=si1+1u};if(sum>smax){smax=sum};ci=ci+1u}
                if(smax>maxy){maxy=smax}
            }
        }
    }
    if(maxx<=minx){maxx=minx+1.0f};if(maxy<=miny){maxy=miny+1.0f}
    return Rect.new(minx,miny,maxx-minx,maxy-miny)

    }}
func chart_sx(c : &Chart, r : Rect, x : float) : float {
    var d=chart_domain(c);if(d.w<=0.0f){return r.x};return r.x+(x-d.x)/d.w*r.w
}
func chart_sy(c : &Chart, r : Rect, y : float) : float {
    var d=chart_domain(c);if(d.h<=0.0f){return r.y2()};return r.y2()-(y-d.y)/d.h*r.h
}
func chart_sx_d(c : &Chart, r : Rect, d : Rect, x : float) : float { if(d.w<=0.0f){return r.x};return r.x+(x-d.x)/d.w*r.w }
func chart_sy_d(c : &Chart, r : Rect, d : Rect, y : float) : float { if(d.h<=0.0f){return r.y2()};return r.y2()-(y-d.y)/d.h*r.h }
public func chart_tooltip(c : &Chart) : string {
    unsafe {
    var s=string();if(c.selected<0i32){return s}
    var ix=c.selected as u32
    if(c.kind==ChartKind.Pie || c.kind==ChartKind.Donut){
        if(ix<c.labels.size() && ix<c.values.size()){var lab=unsafe(c.labels.get_ptr(ix as size_t)[0]);s.append_view(&lab);s.append_view(": ");s.append_float(unsafe(c.values.get_ptr(ix)[0]),1)}
    } else if(c.kind==ChartKind.Heatmap){
        if(ix<c.values.size()){var rr=ix/c.cols;var cc=ix%c.cols;s.append_view("Row ");s.append_uinteger(rr as ubigint);s.append_view(", col ");s.append_uinteger(cc as ubigint);s.append_view(": ");s.append_float(unsafe(c.values.get_ptr(ix)[0]),1)}
    } else if(c.kind==ChartKind.Bar){
        if(ix<c.labels.size()){var lab=unsafe(c.labels.get_ptr(ix as size_t)[0]);s.append_view(&lab)}
        var si:size_t=0u
        while(si<c.series.size()){var se=unsafe(c.series.get_ptr(si));var pi:size_t=0u;while(pi<se.points.size()){var p=unsafe(se.points.get_ptr(pi)[0]);if((p.x as u32)==ix){if(s.size()>0u){s.append_view(" · ")};s.append_view(&se.label);s.append_view(" ");s.append_float(p.y,1)};pi=pi+1u};si=si+1u}
    } else {
        if(c.series.size()>0u){var se=unsafe(c.series.get_ptr(0u));if(ix<se.points.size()){var p=unsafe(se.points.get_ptr(ix as size_t)[0]);s.append_view(&se.label);s.append_view(": ");s.append_float(p.y,1)}}
    }
    return s

    }}
public func chart_summary(c : &Chart) : string {
    unsafe {
    var s=string();s.append_view(&c.title);s.append_view(" chart. ")
    if(c.state==ChartState.Loading){s.append_view("Loading.");return s}
    if(c.state==ChartState.Empty){s.append_view("No data.");return s}
    if(c.state==ChartState.Error){s.append_view("Error: ");s.append_view(&c.error_text);return s}
    if(c.kind==ChartKind.Pie || c.kind==ChartKind.Donut){
        var i:size_t=0u;var n=0u32;while(i<c.labels.size() && i<c.values.size() && n<32u32){if(n>0u32){s.append_view("; ")};var lab=unsafe(c.labels.get_ptr(i)[0]);s.append_view(&lab);s.append_view(" ");s.append_float(unsafe(c.values.get_ptr(i)[0]),1);i=i+1u;n=n+1u}
        if(c.labels.size()>32u32){s.append_view("; …")}
    } else if(c.kind==ChartKind.Heatmap){
        s.append_view("Rows ");s.append_uinteger(c.rows as ubigint);s.append_view(", columns ");s.append_uinteger(c.cols as ubigint);s.append_view(".")
    } else {
        var si:size_t=0u;var n=0u32
        while(si<c.series.size() && n<8u32){var se=unsafe(c.series.get_ptr(si));if(n>0u32){s.append_view("; ")};s.append_view(&se.label);s.append_view(" ");s.append_uinteger(se.points.size() as ubigint);s.append_view(" points");si=si+1u;n=n+1u}
        if(c.series.size()>8u32){s.append_view("; …")}
    }
    return s

    }}
func chart_sem(c : &Chart, desc : string_view) : Semantics {
    var s=kit_sem(Role.Canvas,c.title);s.description=desc;s.states.focusable=true;s.actions.focus=true;s.selected_index=c.selected;return s
}

public func chart_ticks(c : &Chart) : [5]float {
    var d=chart_domain(c);var out:[5]float=zeroed:unsafe<[5]float>();var i:u32=0u32
    while(i<5u32){out[i as size_t]=d.x+d.w*(i as float)/4.0f;i=i+1u32};return out
}
public func chart_tick_label(v : float) : string { return chart_tick(v) }
// Each chart's canvas needs its own identity. The plot key alone is not
// enough: it is derived from key.id(), which is 0 for every key(label), so two
// charts keyed key("line")/key("area") would share one canvas. Mix the full key
// hash and id into the CanvasId so charts are distinct even when their keys
// have the same id.
public func chart_canvas_id(key : Key) : CanvasId {
    var h = key.hash()
    var v = ((h >> 32u64) ^ h) as u32
    v = v ^ ((key.id() as u32) * 2654435761u32)
    if(v == 0u32) { v = 1u32 }
    return CanvasId.make(v)
}
public func chart_view(b : &mut ViewBuilder, key : Key, c : &Chart) : NodeId {
    unsafe {
    var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
    var root=b.column(key,Style.new().width(Dim.Fill()).gap(Space.SM))
    if(c.title.size()>0u){var t=b.text(key_of("chart_title",key.id()),c.title,Style.new().height(Dim.Px(26.0f*ts)).text(TextRole.Label).foreground(ColorToken.OnSurface));b.child(root,t)}
    if(c.state==ChartState.Loading){var t=b.text(key_of("chart_loading",key.id()),"Loading chart…",Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(root,t)}
    else if(c.state==ChartState.Empty){var t=b.text(key_of("chart_empty",key.id()),"No data",Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted));b.child(root,t)}
    else if(c.state==ChartState.Error){var t=b.text(key_of("chart_error",key.id()),c.error_text,Style.new().height(Dim.Px(24.0f*ts)).text(TextRole.Body).foreground(ColorToken.Danger));b.child(root,t)}
    else {
        var legend_n=c.series.size()
        if(legend_n==0u && (c.kind==ChartKind.Pie || c.kind==ChartKind.Donut)){legend_n=c.labels.size()}
        if(c.show_legend && legend_n>0u){
            var lg=b.wrap(key_of("chart_legend",key.id()),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Center))
            var si:size_t=0u
            while(si<legend_n){
                var lab=string_view("")
                var col=chart_token(si)
                if(c.series.size()>0u){var se=unsafe(c.series.get_ptr(si));lab=se.label;col=se.color}else if(si<c.labels.size()){lab=unsafe(c.labels.get_ptr(si)[0])}
                var item=b.row(key_of("chart_legend_item",(key.id()<<8u64)|(si as u64)),Style.new().height(Dim.Px(22.0f*ts)).gap(Space.XXS).align_items(Align.Center));var dot=b.row(key_of("chart_legend_dot",(key.id()<<8u64)|(si as u64)),Style.new().width(Dim.Px(8.0f)).height(Dim.Px(8.0f)).radius(Radius.Full).background(col));b.child(item,dot);var lt=b.text(key_of("chart_legend_label",(key.id()<<8u64)|(si as u64)),lab,Style.new().height(Dim.Px(22.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(item,lt);b.child(lg,item);si=si+1u
            }
            b.child(root,lg)
        }
        if(c.kind==ChartKind.Pie || c.kind==ChartKind.Donut || c.kind==ChartKind.Heatmap){
            var cv=b.canvas(key_of("plot",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(c.height)),chart_canvas_id(key));b.child(root,cv)
            if(c.animated && !b.frame_data.reduced_motion){b.animate_spec(cv,AnimProperty.Opacity,1.0f,AnimationSpec{duration:Duration{ms:400.0f},easing:Easing.EaseOut,delay:Duration{ms:0.0f},repeat:0u32,alternate:false})}
        } else {
            var ax_h=22.0f*ts
            var yw=46.0f*ts
            var canvas_h=c.height-ax_h-2.0f;if(canvas_h<24.0f){canvas_h=24.0f}
            var d=chart_domain(c)
            var frame=b.row(key_of("chart_axes",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(c.height)).gap(Space.SM))
            var ycol_h=canvas_h-8.0f+ax_h
            var ycol_y=4.0f-ax_h*0.5f
            var ycol=b.column(key_of("chart_yaxis",key.id()),Style.new().width(Dim.Px(yw)).height(Dim.Px(ycol_h)).justify(Justify.SpaceBetween).align_items(Align.End))
            b.transform(ycol,Transform2D.translate(0.0f,ycol_y))
            var yi:u32=0u32;while(yi<=4u32){var yv=d.y2()-d.h*(yi as float)/4.0f;var yl=chart_axis_label(yv,d.h);var yt=b.text(key_of("chart_ytick",(key.id()<<8u64)|(yi as u64)),yl.to_view(),Style.new().height(Dim.Px(ax_h)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(ycol,yt);yi=yi+1u32}
            var right=b.column(key_of("chart_plotcol",key.id()),Style.new().width(Dim.Fill()).height(Dim.Fill()).gap(Space.XXS))
            var cv=b.canvas(key_of("plot",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(canvas_h)),chart_canvas_id(key));b.child(right,cv)
            var bar_cells=c.kind==ChartKind.Bar && c.labels.size()>0u32 && c.labels.size()<=8u32
            var xrow=b.row(key_of("chart_xaxis",key.id()),Style.new().width(Dim.Fill()).height(Dim.Px(ax_h)).padding(Insets{left:4.0f,top:0.0f,right:4.0f,bottom:0.0f}).justify(Justify.SpaceBetween).align_items(Align.Start))
            if(bar_cells){
                var n=c.labels.size();var stride=1u32;var per=b.frame_data.viewport.size.width/(n as float);if(per<40.0f){stride=2u32};if(per<20.0f){stride=3u32};var xi:u32=0u32
                while(xi<n){var cellrow=b.row(key_of("chart_xcell",(key.id()<<8u64)|(xi as u64)),Style.new().width(Dim.Fill()).height(Dim.Px(ax_h)).align_items(Align.Start).justify(Justify.Center));if((xi%stride)==0u32){var lab=unsafe(c.labels.get_ptr(xi as size_t)[0]);var xt=b.text(key_of("chart_xtick",(key.id()<<8u64)|(xi as u64)),lab,Style.new().height(Dim.Px(ax_h)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(cellrow,xt)};b.child(xrow,cellrow);xi=xi+1u32}
            } else if(c.kind==ChartKind.Bar && c.labels.size()>0u32){
                var n2=c.labels.size();var xi3:u32=0u32
                while(xi3<5u32){var idx:u32=(xi3*(n2-1u32))/4u32;var lab2=unsafe(c.labels.get_ptr(idx as size_t)[0]);var xt3=b.text(key_of("chart_xtick",(key.id()<<8u64)|(xi3 as u64)),lab2,Style.new().height(Dim.Px(ax_h)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(xrow,xt3);xi3=xi3+1u32}
            } else {
                var xi2:u32=0u32;while(xi2<=4u32){var xv=d.x+d.w*(xi2 as float)/4.0f;var xl=chart_axis_label(xv,d.w);var xt2=b.text(key_of("chart_xtick",(key.id()<<8u64)|(xi2 as u64)),xl.to_view(),Style.new().height(Dim.Px(ax_h)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted));b.child(xrow,xt2);xi2=xi2+1u32}
            }
            b.child(right,xrow);b.child(frame,ycol);b.child(frame,right);b.child(root,frame)
            if(c.animated && !b.frame_data.reduced_motion){b.animate_spec(cv,AnimProperty.Opacity,1.0f,AnimationSpec{duration:Duration{ms:400.0f},easing:Easing.EaseOut,delay:Duration{ms:0.0f},repeat:0u32,alternate:false})}
        }
        if(c.show_tooltip && c.selected>=0i32){var tip=chart_tooltip(c);if(tip.size()>0u){var tt=b.text(key_of("chart_tooltip",key.id()),tip.to_view(),Style.new().height(Dim.Px(20.0f*ts)).text(TextRole.Caption).foreground(ColorToken.OnSurface));b.child(root,tt)}}
    }
    b.focusable(root,0i32);if(c.selection_command.is_valid()){b.command(root,c.selection_command)}
    var desc=chart_summary(c);b.semantics(root,chart_sem(c,desc.to_view()));if(c.test_id.size()>0u){b.test_id(root,c.test_id)}
    return root

    }}
public func chart_paint(c : &Chart, canvas : CanvasPaint, p : &mut Painter) {
    if(c.state!=ChartState.Ready){return}
    var r=canvas.bounds;if(r.w<=0.0f || r.h<=0.0f){return}
    var sc=canvas.scale;if(sc<=0.0f){sc=1.0f};var tg=p.push_transform(Transform2D.scale(sc,sc))
    if(c.kind==ChartKind.Pie || c.kind==ChartKind.Donut){chart_pie(c,r,p);return}
    if(c.kind==ChartKind.Heatmap){chart_heatmap(c,r,p);return}
    var plot=Rect.new(r.x+4.0f,r.y+4.0f,r.w-8.0f,r.h-8.0f);if(plot.w<=1.0f || plot.h<=1.0f){return}
    var d=chart_domain(c);var grid=p.color(ColorToken.Border);var axis=p.color(ColorToken.BorderStrong)
    var ti:u32=0u32
    while(ti<=4u32){
        var y=plot.y+plot.h*(ti as float)/4.0f
        if(c.show_grid){p.line(Point.new(plot.x,y),Point.new(plot.x2(),y),1.0f,grid)}
        ti=ti+1u32
    }
    p.line(Point.new(plot.x,plot.y),Point.new(plot.x,plot.y2()),1.0f,axis);p.line(Point.new(plot.x,plot.y2()),Point.new(plot.x2(),plot.y2()),1.0f,axis)
    if(c.kind==ChartKind.Bar){chart_bars(c,plot,p);return}
    if(c.kind==ChartKind.Scatter){chart_scatter(c,plot,p);return}
    chart_lines(c,plot,p)
}

func chart_lines(c : &Chart, plot : Rect, p : &mut Painter) {
    unsafe {
    var d=chart_domain(c);var si:size_t=0u
    while(si<c.series.size()){
        var se=unsafe(c.series.get_ptr(si));if(se.points.size()==0u){si=si+1u;continue}
        var path=Path{commands:vector<PathCommand>(),fill_rule:0u8};var pi:size_t=0u
        while(pi<se.points.size()){var pt=unsafe(se.points.get_ptr(pi)[0]);var q=Point.new(chart_sx_d(c,plot,d,pt.x),chart_sy_d(c,plot,d,pt.y));if(pi==0u){path.commands.push(PathCommand.MoveTo(q))}else{path.commands.push(PathCommand.LineTo(q))};pi=pi+1u}
        var col=p.color(se.color)
        if(c.kind==ChartKind.Area){
            var fill=Path{commands:vector<PathCommand>(),fill_rule:0u8};var first=unsafe(se.points.get_ptr(0u)[0]);fill.commands.push(PathCommand.MoveTo(Point.new(chart_sx_d(c,plot,d,first.x),plot.y2())))
            var ai:size_t=0u;while(ai<se.points.size()){var ap=unsafe(se.points.get_ptr(ai)[0]);fill.commands.push(PathCommand.LineTo(Point.new(chart_sx_d(c,plot,d,ap.x),chart_sy_d(c,plot,d,ap.y))));ai=ai+1u}
            var lastp=unsafe(se.points.get_ptr(se.points.size()-1u)[0]);fill.commands.push(PathCommand.LineTo(Point.new(chart_sx_d(c,plot,d,lastp.x),plot.y2())));fill.commands.push(PathCommand.Close())
            p.path(&fill,chart_alpha(col,60u8))
        }
        p.path_stroke(&path,2.0f,col)
        if(c.selected>=0i32){var sx=c.selected as size_t;if(sx<se.points.size()){var sp=unsafe(se.points.get_ptr(sx)[0]);p.rounded_rect(Rect.new(chart_sx_d(c,plot,d,sp.x)-3.0f,chart_sy_d(c,plot,d,sp.y)-3.0f,6.0f,6.0f),3.0f,col)}}
        si=si+1u
    }

    }}
func chart_scatter(c : &Chart, plot : Rect, p : &mut Painter) {
    unsafe {
    var d=chart_domain(c);var si:size_t=0u
    while(si<c.series.size()){var se=unsafe(c.series.get_ptr(si));var col=p.color(se.color);var pi:size_t=0u;while(pi<se.points.size()){var pt=unsafe(se.points.get_ptr(pi)[0]);var x=chart_sx_d(c,plot,d,pt.x);var y=chart_sy_d(c,plot,d,pt.y);p.rounded_rect(Rect.new(x-2.0f,y-2.0f,4.0f,4.0f),2.0f,col);pi=pi+1u};si=si+1u}

    }}
func chart_bars(c : &Chart, plot : Rect, p : &mut Painter) {
    unsafe {
    var n=c.labels.size();if(n==0u32){var si:size_t=0u;while(si<c.series.size()){var se=unsafe(c.series.get_ptr(si));var pi:size_t=0u;while(pi<se.points.size()){var pp=unsafe(se.points.get_ptr(pi)[0]);var px=(pp.x as u32);if(px+1u>n){n=px+1u};pi=pi+1u};si=si+1u}}
    if(n==0u32){return};var d=chart_domain(c);var zero=chart_sy_d(c,plot,d,0.0f);var bw=plot.w/(n as float)
    if(c.bar_mode==ChartBarMode.Stacked){
        var ci:u32=0u32
        while(ci<n){var sum=0.0f;var si:size_t=0u;while(si<c.series.size()){var se=unsafe(c.series.get_ptr(si));var pi:size_t=0u;while(pi<se.points.size()){var pt=unsafe(se.points.get_ptr(pi)[0]);if((pt.x as u32)==ci){var y0=chart_sy_d(c,plot,d,sum);sum=sum+pt.y;var y1=chart_sy_d(c,plot,d,sum);p.rect(Rect.new(plot.x+(ci as float)*bw+2.0f,y1,bw-4.0f,chart_abs(y0-y1)),p.color(se.color))};pi=pi+1u};si=si+1u};ci=ci+1u}
    } else {
        var groups=(c.series.size() as float);if(groups<=0.0f){groups=1.0f};var sw=(bw-4.0f)/groups
        var si:size_t=0u
        while(si<c.series.size()){var se=unsafe(c.series.get_ptr(si));var col=p.color(se.color);var pi:size_t=0u;while(pi<se.points.size()){var pt=unsafe(se.points.get_ptr(pi)[0]);var ci=pt.x as u32;var x=plot.x+(ci as float)*bw+2.0f+(si as float)*sw;var y=chart_sy_d(c,plot,d,pt.y);var top=chart_min(y,zero);var hh=chart_abs(y-zero);p.rect(Rect.new(x,top,sw-1.0f,hh),col);pi=pi+1u};si=si+1u}
    }
    if(c.selected>=0i32){var ci=c.selected as u32;if(ci<n){p.border(Rect.new(plot.x+(ci as float)*bw+1.0f,plot.y+1.0f,bw-2.0f,plot.h-2.0f),0.0f,1.0f,p.color(ColorToken.FocusRing))}}

    }}
func chart_pie(c : &Chart, r : Rect, p : &mut Painter) {
    unsafe {
    var total=0.0f;var i:size_t=0u;while(i<c.values.size()){var v=unsafe(c.values.get_ptr(i)[0]);if(v>0.0f){total=total+v};i=i+1u}
    if(total<=0.0f){return};var cx=r.x+r.w*0.5f;var cy=r.y+r.h*0.5f;var rad=chart_min(r.w,r.h)*0.42f;var inner=0.0f;if(c.kind==ChartKind.Donut){inner=rad*0.55f}
    var a0=0.0f;var i2:size_t=0u
    while(i2<c.values.size()){
        var v=unsafe(c.values.get_ptr(i2)[0]);if(v<=0.0f){i2=i2+1u;continue};var a1=a0+v/total*6.2831853f;var path=Path{commands:vector<PathCommand>(),fill_rule:0u8};var steps=24u32;var k:u32=0u32
        while(k<=steps){var a=a0+(a1-a0)*(k as float)/(steps as float);var x=cx+chart_cos(a)*rad;var y=cy+chart_sin(a)*rad;if(k==0u32){path.commands.push(PathCommand.MoveTo(Point.new(x,y)))}else{path.commands.push(PathCommand.LineTo(Point.new(x,y)))};k=k+1u32}
        if(inner>0.0f){var k2:u32=0u32;while(k2<=steps){var a=a1-(a1-a0)*(k2 as float)/(steps as float);var x=cx+chart_cos(a)*inner;var y=cy+chart_sin(a)*inner;path.commands.push(PathCommand.LineTo(Point.new(x,y)));k2=k2+1u32}}
        else{path.commands.push(PathCommand.LineTo(Point.new(cx,cy)))}
        path.commands.push(PathCommand.Close());p.path(&path,p.color(chart_token(i2)));a0=a1;i2=i2+1u
    }

    }}
func chart_heatmap(c : &Chart, r : Rect, p : &mut Painter) {
    unsafe {
    if(c.rows==0u32 || c.cols==0u32){return};var pad=4.0f;var cw=(r.w-pad*2.0f)/(c.cols as float);var ch=(r.h-pad*2.0f)/(c.rows as float);var maxv=0.0f;var i:size_t=0u
    while(i<c.values.size()){var v=unsafe(c.values.get_ptr(i)[0]);if(v>maxv){maxv=v};i=i+1u};if(maxv<=0.0f){maxv=1.0f}
    var ri:u32=0u32
    while(ri<c.rows){var ci:u32=0u32;while(ci<c.cols){var idx=(ri*c.cols+ci) as size_t;var v=0.0f;if(idx<c.values.size()){v=unsafe(c.values.get_ptr(idx)[0])};var t=0.18f+0.82f*(v/maxv);var basec=p.color(ColorToken.Surface);var x0=r.x+pad+(ci as float)*cw+1.0f;var y0=r.y+pad+(ri as float)*ch+1.0f;var x1=x0+cw-2.0f;var y1=y0+ch-2.0f;var pp=Path{commands:vector<PathCommand>(),fill_rule:0u8};pp.commands.push(PathCommand.MoveTo(Point.new(x0,y0)));pp.commands.push(PathCommand.LineTo(Point.new(x1,y0)));pp.commands.push(PathCommand.LineTo(Point.new(x1,y1)));pp.commands.push(PathCommand.LineTo(Point.new(x0,y1)));pp.commands.push(PathCommand.Close());p.path(&pp,chart_mix(basec,p.color(chart_token(idx)),t));ci=ci+1u};ri=ri+1u}

    }}
func chart_token(i : size_t) : ColorToken {
    var m=i%6u
    if(m==0u){return ColorToken.Chart1};if(m==1u){return ColorToken.Chart2};if(m==2u){return ColorToken.Chart3};if(m==3u){return ColorToken.Chart4};if(m==4u){return ColorToken.Chart5};return ColorToken.Chart6
}
