using std::Result;
using std::string_view;
using ui_internal::DisplayState;
using ui_internal::new_painter;

func mopts(w:i32,h:i32) : Options { var o=Options.make();o.width=w;o.height=h;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o }
func frames() : int {
    var times:[5]i64=zeroed:unsafe<[5]i64>();var i:size_t=0u
    while(i<5u){var app=ui_media::MediaApp.make();app.section=1u8;var t=std::chrono::Instant.now();var r=run_headless(&mut app,mopts(1440,900));if(r is Result.Err){return 1};times[i]=t.elapsed().as_micros();i=i+1u}
    i=0u;while(i<5u){var j=i+1u;while(j<5u){if(times[j]<times[i]){var z=times[i];times[i]=times[j];times[j]=z};j=j+1u};i=i+1u};unsafe{printf("media_frame_us p50=%ld p95=%ld p99=%ld\n",times[2],times[4],times[4])};return 0
}
func perf() : int {
    var app=ui_media::MediaApp.make();app.section=1u8;var vp=app.viewport_height(900.0f,1440.0f);var st:[31]i64=zeroed:unsafe<[31]i64>();var i:size_t=0u
    while(i<31u){var t=std::chrono::Instant.now();app.scroll_by(16.0f,vp);st[i]=t.elapsed().as_micros();i=i+1u};i=0u;while(i<31u){var j=i+1u;while(j<31u){if(st[j]<st[i]){var z=st[i];st[i]=st[j];st[j]=z};j=j+1u};i=i+1u};unsafe{printf("media_scroll_update_us p50=%ld p95=%ld p99=%ld\n",st[15],st[29],st[30])}
    var ds=DisplayState.new(8192u32);var th=Theme.light();var p=unsafe(ui_internal::new_painter(&raw mut ds.list,&raw mut th,Size.new(320.0f,96.0f)));var cp=CanvasPaint{node:zeroed<NodeId>(),key:ui_media::k_visualizer(),id:CanvasId.zero(),bounds:Rect.new(0.0f,0.0f,320.0f,96.0f),scale:1.0f};var vt:[31]i64=zeroed:unsafe<[31]i64>();i=0u;while(i<31u){var t=std::chrono::Instant.now();app.paint_visualizer(cp,&mut p,(i as double)*16.0);vt[i]=t.elapsed().as_micros();i=i+1u};i=0u;while(i<31u){var j=i+1u;while(j<31u){if(vt[j]<vt[i]){var z=vt[i];vt[i]=vt[j];vt[j]=z};j=j+1u};i=i+1u};unsafe{printf("media_visualizer_us p50=%ld p95=%ld p99=%ld\n",vt[15],vt[29],vt[30])}
    var sd=ui_images::image("lang/examples/ui_media/assets/covers/cover_0.png");if(sd is ImageState.Failed){return 1};var stt=ui_images::stats();unsafe{printf("media_image_cache entries=%u bytes=%lu hits=%lu misses=%lu dedup=%lu\n",stt.entries as int,stt.bytes as long,stt.hits as long,stt.misses as long,stt.dedup as long)};return 0
}
public func main() : int { if(frames()!=0){return 1};if(perf()!=0){return 1};return 0 }
