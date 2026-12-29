using std::Result;
using std::string_view;
using ui_internal::DisplayState;
using ui_internal::new_painter;
func opts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func frame_times(page:u8,label:string_view) : int {
    var times:[5]i64=zeroed:unsafe<[5]i64>();var i:size_t=0u
    while(i<5u){var app=ui_dashboard::DashboardApp.make();app.page=page;var t=std::chrono::Instant.now();var r=run_headless(&mut app,opts(1440,900));if(r is Result.Err){return 1};times[i]=t.elapsed().as_micros();i=i+1u}
    i=0u;while(i<5u){var j=i+1u;while(j<5u){if(times[j]<times[i]){var z=times[i];times[i]=times[j];times[j]=z};j=j+1u};i=i+1u}
    unsafe{printf("%s p50=%ld p95=%ld p99=%ld\n",label.data(),times[2],times[4],times[4])};return 0
}
func scroll_metrics() : int {
    var app=ui_dashboard::DashboardApp.make();app.page=1u8;var times:[31]i64=zeroed:unsafe<[31]i64>();var i:size_t=0u
    while(i<31u){var t=std::chrono::Instant.now();app.scroll_by(16.0f);times[i]=t.elapsed().as_micros();i=i+1u}
    i=0u;while(i<31u){var j=i+1u;while(j<31u){if(times[j]<times[i]){var z=times[i];times[i]=times[j];times[j]=z};j=j+1u};i=i+1u}
    unsafe{printf("dashboard_scroll_update_us p50=%ld p95=%ld p99=%ld\n",times[15],times[29],times[30])}
    var c=ui_dashboard::perf_chart(10000u32);var ds=DisplayState.new(100000u32);var th=Theme.light();
    // unsafe host boundary: this benchmark owns the display list and theme for paint timing.
    var p=unsafe(ui_internal::new_painter(&raw mut ds.list,&raw mut th,Size.new(640.0f,240.0f)));var cp=CanvasPaint{node:zeroed<NodeId>(),key:key("perf"),id:CanvasId.zero(),bounds:Rect.new(0.0f,0.0f,640.0f,240.0f),scale:1.0f}
    var chart_times:[31]i64=zeroed:unsafe<[31]i64>();i=0u;while(i<31u){var t=std::chrono::Instant.now();chart_paint(&c,cp,&mut p);chart_times[i]=t.elapsed().as_micros();i=i+1u};i=0u;while(i<31u){var j=i+1u;while(j<31u){if(chart_times[j]<chart_times[i]){var z=chart_times[i];chart_times[i]=chart_times[j];chart_times[j]=z};j=j+1u};i=i+1u};unsafe{printf("dashboard_chart_10k_us p50=%ld p95=%ld p99=%ld\n",chart_times[15],chart_times[29],chart_times[30])}
    var ct:[31]i64=zeroed:unsafe<[31]i64>();i=0u;while(i<31u){var t=std::chrono::Instant.now();chart_paint(&c,cp,&mut p);app.scroll_by(16.0f);ct[i]=t.elapsed().as_micros();i=i+1u};i=0u;while(i<31u){var j=i+1u;while(j<31u){if(ct[j]<ct[i]){var z=ct[i];ct[i]=ct[j];ct[j]=z};j=j+1u};i=i+1u};unsafe{printf("dashboard_combined_chart_scroll_us p50=%ld p95=%ld p99=%ld\n",ct[15],ct[29],ct[30])};return 0
}
public func main() : int {
    if(frame_times(0u8,"dashboard_overview_frame_us")!=0){return 1}
    if(frame_times(1u8,"dashboard_table_frame_us")!=0){return 1}
    if(scroll_metrics()!=0){return 1}
    return 0
}
