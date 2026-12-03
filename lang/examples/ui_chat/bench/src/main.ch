using std::Result;
using std::string_view;
func copts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func frame_times() : int {
    var times:[5]i64=zeroed:unsafe<[5]i64>();var i:size_t=0u
    while(i<5u){var app=ui_chat::ChatApp.make();var t=std::chrono::Instant.now();var r=run_headless(&mut app,copts(1440,900));if(r is Result.Err){return 1};times[i]=t.elapsed().as_micros();i=i+1u}
    i=0u;while(i<5u){var j=i+1u;while(j<5u){if(times[j]<times[i]){var z=times[i];times[i]=times[j];times[j]=z};j=j+1u};i=i+1u};unsafe{printf("chat_frame_us p50=%ld p95=%ld p99=%ld\n",times[2],times[4],times[4])};return 0
}
func perf_metrics() : int {
    var app=ui_chat::ChatApp.make();var vp=app.viewport_for(900.0f,1440.0f);var st:[31]i64=zeroed:unsafe<[31]i64>();var i:size_t=0u
    while(i<31u){var t=std::chrono::Instant.now();app.scroll_by(16.0f,vp);st[i]=t.elapsed().as_micros();i=i+1u}
    i=0u;while(i<31u){var j=i+1u;while(j<31u){if(st[j]<st[i]){var z=st[i];st[i]=st[j];st[j]=z};j=j+1u};i=i+1u};unsafe{printf("chat_scroll_update_us p50=%ld p95=%ld p99=%ld\n",st[15],st[29],st[30])}
    var kt:[31]i64=zeroed:unsafe<[31]i64>();i=0u;while(i<31u){var t=std::chrono::Instant.now();app.type_char('a');kt[i]=t.elapsed().as_micros();i=i+1u};i=0u;while(i<31u){var j=i+1u;while(j<31u){if(kt[j]<kt[i]){var z=kt[i];kt[i]=kt[j];kt[j]=z};j=j+1u};i=i+1u};unsafe{printf("chat_keystroke_update_us p50=%ld p95=%ld p99=%ld\n",kt[15],kt[29],kt[30])};return 0
}
public func main() : int { if(frame_times()!=0){return 1};if(perf_metrics()!=0){return 1};return 0 }
