using std::Result;

func opts() : Options { var o=Options.make();o.width=1100;o.height=760;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
public func main() : int {
    var times:[5]i64=zeroed:unsafe<[5]i64>();var i:size_t=0u
    while(i<5u){var app=ui_settings::SettingsApp.make();var t=std::chrono::Instant.now();var r=run_headless(&mut app,opts());if(r is Result.Err){return 1};times[i]=t.elapsed().as_micros();i=i+1u}
    i=0u;while(i<5u){var j=i+1u;while(j<5u){if(times[j]<times[i]){var z=times[i];times[i]=times[j];times[j]=z};j=j+1u};i=i+1u}
    unsafe{printf("settings_frame_us p50=%ld p95=%ld p99=%ld\n",times[2],times[4],times[4])};return 0
}
