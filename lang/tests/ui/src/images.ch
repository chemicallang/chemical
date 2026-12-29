// P2.8 PNG image cache, fit/filter/9-slice tests.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;
using ui_internal::DisplayState;
using ui_internal::ColorBuffer;
using ui_internal::Rasterizer;
using ui_internal::raster_pixel;
using ui_internal::new_painter;

public namespace image_tests {
func src_path() : string_view { return "/tmp/p28_source.png" }

func fail(name : *char) : bool { unsafe { printf("images FAIL %s\n", name) }; return false }
func same_file(a:string_view,b:string_view) : bool {
    var pa=path::PathBuf.from(a);var pb=path::PathBuf.from(b);var ra=fs::read(&pa.as_path());var rb=fs::read(&pb.as_path())
    if(ra is Result.Err||rb is Result.Err){return false};var Ok(da)=ra else return false;var Ok(db)=rb else return false
    if(da.size()!=db.size()){return false};var i:size_t=0u;while(i<da.size()){if(unsafe(da.get_ptr(i)[0])!=unsafe(db.get_ptr(i)[0])){return false};i=i+1u};return true
}
func make_png(width:int,height:int,dst_path:string_view,shift:u8) : bool {
    var im=image::Image.new_rgba(width,height);if(im is Result.Err){return false};var Ok(img)=im else return false
    var px=img.pixels_mut()
    var y:int=0
    while(y<height){var x:int=0;while(x<width){
        var o=((y*width+x)*4) as size_t
        var r:u8=20u8;var g:u8=20u8;var b:u8=20u8
        if(x<width/2 && y<height/2){r=220u8;g=30u8;b=30u8}
        else if(x>=width/2 && y<height/2){r=30u8;g=210u8;b=40u8}
        else if(x<width/2){r=30u8;g=40u8;b=220u8}
        else {r=240u8;g=200u8;b=30u8}
        px[o]=r;px[o+1u]=g;px[o+2u]=b;px[o+3u]=255u8
        x=x+1}
        y=y+1}
    var p=path::PathBuf.from(dst_path);var w=ui_test_core::write_png(&img,p.as_view());return w is Result.Ok
}
func make_sources() : bool {
    if(!make_png(8,8,src_path(),0u8)){return false}
    if(!make_png(4,4,"/tmp/p28_img2.png",1u8)){return false}
    if(!make_png(3,3,"/tmp/p28_img3.png",2u8)){return false}
    return true
}
func ready(h:ImageState) : Option<ImageHandle> {
    if(h is ImageState.Ready){var Ready(x)=h else return Option.None<ImageHandle>();return Option.Some<ImageHandle>(x)}
    return Option.None<ImageHandle>()
}
func cache_decode() : bool {
    ui_internal::image_store_reset()
    var s=ui_images::image(src_path());if(s is ImageState.Failed){return fail("path-decode")}
    var sr=ready(s);if(sr is Option.None){return fail("path-ready")};var Some(h)=sr else return false
    var info=ui_internal::image_store_info(h);if(!info.valid||info.width!=8u32||info.height!=8u32){return fail("dimensions")}
    var rd=fs::read(&path::PathBuf.from(src_path()).as_path());if(rd is Result.Err){return fail("read-source")};var Ok(bytes)=rd else return false
    var hsh:u64=0u64
    var s2=ui_images::image_bytes(bytes.as_span(),hsh);var r2=ready(s2);if(r2 is Option.None){return fail("bytes-decode")}
    var Some(h2)=r2 else return false
    var st=ui_images::stats();if(st.dedup==0u64){return fail("dedup")}
    var before=unsafe { info.pixels[0] }
    unsafe { bytes.get_ptr(0)[0]=0u8 }
    var after=unsafe { ui_internal::image_store_info(h2).pixels[0] }
    if(before!=after){return fail("bytes-ownership")}
    ui_images::release(h2);var gone=ui_images::state(h2);if(gone is ImageState.Ready){return fail("release-state")}
    var forged=ImageHandle.make(h2.index(),h2.generation()+1u32);if(ui_images::state(forged) is ImageState.Ready){return fail("forged-state")}
    return true
}
func cache_failures() : bool {
    ui_internal::image_store_reset()
    var bad=vector<u8>();bad.push(1u8);bad.push(2u8)
    var a=ui_images::image_bytes(bad.as_span(),0u64);if(a is ImageState.Ready){return fail("corrupt")}
    var b=ui_images::image_bytes(bad.as_span(),0u64);if(b is ImageState.Ready){return fail("corrupt-retry")}
    var jpeg=vector<u8>();jpeg.push(0xFFu8);jpeg.push(0xD8u8);jpeg.push(0u8);jpeg.push(0u8)
    var j=ui_images::image_bytes(jpeg.as_span(),0u64);if(j is ImageState.Ready){return fail("jpeg")}
    var webp=vector<u8>();webp.push('R' as u8);webp.push('I' as u8);webp.push('F' as u8);webp.push('F' as u8);webp.push(0u8);webp.push(0u8);webp.push(0u8);webp.push(0u8);webp.push('W' as u8);webp.push('E' as u8);webp.push('B' as u8);webp.push('P' as u8)
    var w=ui_images::image_bytes(webp.as_span(),0u64);if(w is ImageState.Ready){return fail("webp")}
    var svg=vector<u8>();svg.push('<' as u8);svg.push('s' as u8);svg.push('v' as u8);svg.push('g' as u8)
    var v=ui_images::image_bytes(svg.as_span(),0u64);if(v is ImageState.Ready){return fail("svg")}
    var huge=vector<u8>();var i:u32=0u32;while(i<33u32){huge.push(0u8);i=i+1u32}
    unsafe {
    huge.get_ptr(0)[0]=0x89u8;huge.get_ptr(1)[0]='P' as u8;huge.get_ptr(2)[0]='N' as u8;huge.get_ptr(3)[0]='G' as u8
    huge.get_ptr(16)[0]=0x7Fu8;huge.get_ptr(17)[0]=0xFFu8;huge.get_ptr(18)[0]=0xFFu8;huge.get_ptr(19)[0]=0xFFu8
    huge.get_ptr(20)[0]=0x7Fu8;huge.get_ptr(21)[0]=0xFFu8;huge.get_ptr(22)[0]=0xFFu8;huge.get_ptr(23)[0]=0xFFu8
    }
    var hv=ui_images::image_bytes(huge.as_span(),0u64);if(hv is ImageState.Ready){return fail("oversized")}
    var t=ui_images::image("/tmp/../etc/passwd");if(t is ImageState.Ready){return fail("traversal")}
    var d=ui_images::image("/dev/zero");if(d is ImageState.Ready){return fail("device")}
    comptime if(def.windows) {
        unsafe { printf("images symlink BLOCKED Windows test symlink creation not available\n") }
    } else {
        var target=string("/tmp/p28_source.png");var link=string("/tmp/p28_link.png")
        var _=unsafe(symlink(target.c_str(),link.c_str()))
        var sl=ui_images::image("/tmp/p28_link.png");if(sl is ImageState.Ready){return fail("symlink")}
        var lp=path::PathBuf.from("/tmp/p28_link.png");var _rm=fs::remove_file(&lp.as_path())
    }
    return true
}
func cache_lru() : bool {
    ui_internal::image_store_reset();ui_internal::image_store_configure(4096u64,2u32)
    var a=ui_images::image(src_path());if(a is ImageState.Failed){return fail("lru-a")}
    var b=ui_images::image("/tmp/p28_img2.png");if(b is ImageState.Failed){return fail("lru-b")}
    var c=ui_images::image("/tmp/p28_img3.png");if(c is ImageState.Failed){return fail("lru-c")}
    var st=ui_images::stats();if(st.entries!=2u32||st.evictions==0u64){return fail("cache-lru")}
    unsafe{printf("images_cache entries=%u bytes=%lu hits=%lu misses=%lu dedup=%lu evictions=%lu failures=%lu\n",st.entries as int,st.bytes as long,st.hits as long,st.misses as long,st.dedup as long,st.evictions as long,st.failures as long)}
    ui_internal::image_store_reset();return true
}
func same_buffer(a:&ColorBuffer,b:&ColorBuffer) : bool {
    if(a.width!=b.width||a.height!=b.height){return false};var y:u32=0u32
    while(y<a.height){var x:u32=0u32;while(x<a.width){var ca=raster_pixel(a,x,y);var cb=raster_pixel(b,x,y);if(ca.r!=cb.r||ca.g!=cb.g||ca.b!=cb.b||ca.a!=cb.a){return false};x=x+1u32};y=y+1u32};return true
}
func simd_checks(h:ImageHandle) : bool {
    var theme=Theme.light()
    var ns=NineSlice.make(2.0f,2.0f,2.0f,2.0f,10.0f,10.0f,10.0f,10.0f,false)
    var filters=vector<ImageFilter>();filters.push(ImageFilter.Nearest);filters.push(ImageFilter.Bilinear)
    var fi:size_t=0u
    while(fi<filters.size()){
        var ds=DisplayState.new(8u32);ds.list.viewport=Size.new(96.0f,96.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(96.0f,96.0f)));p.image_ex(h,Rect.new(7.0f,5.0f,80.0f,72.0f),ImageFit.Fill,unsafe(filters.get_ptr(fi)[0]),NineSlice.none())
        var a=ColorBuffer.new(96u32,96u32);var ra=unsafe(Rasterizer.new(&raw mut a));var _=ra.render(&ds.list)
        var b=ColorBuffer.new(96u32,96u32);var rb=unsafe(Rasterizer.new_scalar(&raw mut b));var _sb=rb.render(&ds.list)
        if(!same_buffer(&a,&b)){if(fi==0u){return fail("simd-nearest")}else{return fail("simd-bilinear")}}
        fi=fi+1u
    }
    var ds2=DisplayState.new(8u32);ds2.list.viewport=Size.new(96.0f,96.0f);var p2=unsafe(new_painter(&raw mut ds2.list,&raw mut theme,Size.new(96.0f,96.0f)));p2.image_ex(h,Rect.new(3.0f,4.0f,80.0f,72.0f),ImageFit.Fill,ImageFilter.Nearest,ns)
    var a2=ColorBuffer.new(96u32,96u32);var ra2=unsafe(Rasterizer.new(&raw mut a2));var _3=ra2.render(&ds2.list)
    var b2=ColorBuffer.new(96u32,96u32);var rb2=unsafe(Rasterizer.new_scalar(&raw mut b2));var _4=rb2.render(&ds2.list)
    if(!same_buffer(&a2,&b2)){return fail("simd-nine")}
    // Small offsets/clips exercise helper bounds and span edges.
    var i:u32=0u32
    while(i<32u32){
        var x=(i*7u32)%40u32;var y=(i*5u32)%40u32;var w=(i%13u32)+2u32;var hh=(i%11u32)+2u32
        var d=DisplayState.new(4u32);d.list.viewport=Size.new(96.0f,96.0f);var pp=unsafe(new_painter(&raw mut d.list,&raw mut theme,Size.new(96.0f,96.0f)));var _g=pp.push_clip(Rect.new((i%4u32) as float,2.0f,70.0f,80.0f),0.0f);pp.image_ex(h,Rect.new(x as float,y as float,w as float,hh as float),ImageFit.Fill,ImageFilter.Nearest,NineSlice.none())
        var q=ColorBuffer.new(96u32,96u32);var rq=unsafe(Rasterizer.new(&raw mut q));var _5=rq.render(&d.list)
        var q2=ColorBuffer.new(96u32,96u32);var rq2=unsafe(Rasterizer.new_scalar(&raw mut q2));var _6=rq2.render(&d.list)
        if(!same_buffer(&q,&q2)){return fail("simd-fuzz")}
        i=i+1u32
    }
    return true
}
func render_checks(h:ImageHandle) : bool {
    var theme=Theme.light();var ds=DisplayState.new(8u32);ds.list.viewport=Size.new(64.0f,64.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(64.0f,64.0f)))
    p.image_ex(h,Rect.new(0.0f,0.0f,32.0f,32.0f),ImageFit.Fill,ImageFilter.Nearest,NineSlice.none())
    var b=ColorBuffer.new(64u32,64u32);var r=unsafe(Rasterizer.new(&raw mut b));var st=r.render(&ds.list);if(st.drawn==0u32){return fail("image-draw")}
    var red=raster_pixel(&b,1u32,1u32);if(red.r<150u8||red.g>80u8){return fail("fit-fill")}
    var ds2=DisplayState.new(4u32);var p2=unsafe(new_painter(&raw mut ds2.list,&raw mut theme,Size.new(64.0f,64.0f)));p2.image_ex(h,Rect.new(0.0f,0.0f,64.0f,32.0f),ImageFit.Contain,ImageFilter.Bilinear,NineSlice.none());var b2=ColorBuffer.new(64u32,64u32);var r2=unsafe(Rasterizer.new(&raw mut b2));var _=r2.render(&ds2.list)
    if(raster_pixel(&b2,1u32,1u32).a!=0u8){return fail("fit-contain-outside")}
    var ns=NineSlice.make(2.0f,2.0f,2.0f,2.0f,10.0f,10.0f,10.0f,10.0f,false)
    var ds3=DisplayState.new(4u32);var p3=unsafe(new_painter(&raw mut ds3.list,&raw mut theme,Size.new(64.0f,64.0f)));p3.image_ex(h,Rect.new(0.0f,0.0f,32.0f,32.0f),ImageFit.Fill,ImageFilter.Nearest,ns);var b3=ColorBuffer.new(64u32,64u32);var r3=unsafe(Rasterizer.new(&raw mut b3));var _3=r3.render(&ds3.list)
    var cr=raster_pixel(&b3,1u32,1u32);if(cr.r<150u8||cr.g>80u8){return fail("nine-corner")}
    var br=raster_pixel(&b3,30u32,30u32);if(br.r<150u8||br.g<150u8){return fail("nine-bottom-right")}
    return true
}
@direct_init
public struct ImageSheetApp { var handle : ImageHandle }
impl Application for ImageSheetApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var row=b.row(key("images"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding(Insets.all(8.0f)).gap(Space.SM));b.child(root,row)
        var ns=NineSlice.make(2.0f,2.0f,2.0f,2.0f,12.0f,12.0f,12.0f,12.0f,false)
        var n0=b.image_ex(key_of("fill",0u64),ImageSource.Handle(self.handle),ImageFit.Fill,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(48.0f)).height(Dim.Px(48.0f)));b.child(row,n0)
        var n1=b.image_ex(key_of("scale-down",1u64),ImageSource.Handle(self.handle),ImageFit.ScaleDown,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(48.0f)).height(Dim.Px(48.0f)));b.child(row,n1)
        var n2=b.image_ex(key_of("contain",2u64),ImageSource.Handle(self.handle),ImageFit.Contain,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(48.0f)).height(Dim.Px(48.0f)));b.child(row,n2)
        var n3=b.image_ex(key_of("cover",3u64),ImageSource.Handle(self.handle),ImageFit.Cover,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(48.0f)).height(Dim.Px(48.0f)));b.child(row,n3)
        var n4=b.image_ex(key_of("none",4u64),ImageSource.Handle(self.handle),ImageFit.None,ImageFilter.Nearest,NineSlice.none(),Style.new().width(Dim.Px(48.0f)).height(Dim.Px(48.0f)));b.child(row,n4)
        var n5=b.image_ex(key_of("nine",5u64),ImageSource.Handle(self.handle),ImageFit.Fill,ImageFilter.Nearest,ns,Style.new().width(Dim.Px(48.0f)).height(Dim.Px(48.0f)));b.child(row,n5)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func sheets(h:ImageHandle) : bool {
    var upd=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;upd=v.to_view().equals_with_len("1",1u)}
    var i:u32=0u32
    while(i<4u32){var scale=1.0f;if((i&1u32)==1u32){scale=2.0f};var dark=i>=2u32;var name:string_view="images_light_1x.png";if(i==1u32){name="images_light_2x.png"}else if(i==2u32){name="images_dark_1x.png"}else if(i==3u32){name="images_dark_2x.png"}
        var app=ImageSheetApp{handle:h};var o=Options.make();o.width=600;o.height=80;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;if(dark){o.theme=ThemeMode.Dark}else{o.theme=ThemeMode.Light}
        var dir=string("lang/tests/ui/fixtures/images/");dir.append_view(&name);var exp=path::PathBuf.from(dir.to_view());var out=path::PathBuf.from("/tmp/images_sheet.png");if(upd){out=exp}
        var sh=run_headless_shot(&mut app,o,out.as_view());if(sh is Result.Err){return fail("sheet-shot")};if(!upd && !same_file(out.as_view(),exp.as_view())){return fail("sheet-golden")};i=i+1u32}
    return true
}
func is_release() : bool {
    var e=environment::get("CHEMICAL_UI_RELEASE");if(e is Option.Some){var Some(v)=e else return false;return v.to_view().equals_with_len("1",1u)};return false
}
func make_large(path_text:string_view) : bool {
    var im=image::Image.new_rgba(1920,1080);if(im is Result.Err){return false};var Ok(img)=im else return false
    var px=img.pixels_mut();var y:int=0
    while(y<1080){var x:int=0;while(x<1920){var o=((y*1920+x)*4) as size_t;var r:u8=220u8;var g:u8=30u8;var b:u8=30u8;if(x>=960){r=30u8;g=210u8;b=40u8};if(y>=540){r=30u8;g=40u8;b=220u8;if(x>=960){r=240u8;g=200u8;b=30u8}};px[o]=r;px[o+1u]=g;px[o+2u]=b;px[o+3u]=255u8;x=x+1};y=y+1}
    var p=path::PathBuf.from(path_text);var w=ui_test_core::write_png(&img,p.as_view());return w is Result.Ok
}
// P9.7b: spans wider than 8192 columns take the generic float fallback instead
// of the bounded precompute arrays. Verify the fallback samples and bounds.
func wide_bilinear_checks() : bool {
    var dimg = image::Image.new_rgba(9000, 1)
    if(dimg is Result.Err) { return fail("wide-create") }
    var Ok(im) = dimg else return fail("wide-create")
    var px = im.pixels_mut()
    var x : int = 0
    while(x < 9000) {
        var o = (x * 4) as size_t
        px[o] = ((x * 7) % 251) as u8
        px[o + 1u] = ((x * 13 + 5) % 251) as u8
        px[o + 2u] = ((x * 29 + 11) % 251) as u8
        px[o + 3u] = 255u8
        x = x + 1
    }
    var st = ui_internal::image_store_ptr()
    if(st == null) { return fail("wide-store") }
    var put = unsafe((*st).put(im, 12345u64, "wide-bench"))
    if(put is Option.None) { return fail("wide-put") }
    var Some(h) = put else return fail("wide-put")
    var ds = DisplayState.new(4u32)
    ds.list.viewport = Size.new(9000.0f, 1.0f)
    var theme = Theme.light()
    var p = unsafe(new_painter(&raw mut ds.list, &raw mut theme, Size.new(9000.0f, 1.0f)))
    p.image_ex(h, Rect.new(0.0f, 0.0f, 9000.0f, 1.0f), ImageFit.Fill, ImageFilter.Bilinear, NineSlice.none())
    var b = ColorBuffer.new(9000u32, 1u32)
    var r = unsafe(Rasterizer.new(&raw mut b))
    var rs = r.render(&ds.list)
    if(rs.pixels != 9000u64) { return fail("wide-count") }
    var probes = [0u32, 5000u32, 8999u32]
    var i : u32 = 0u32
    while(i < 3u32) {
        var pxo = probes[i]
        var got = raster_pixel(&b, pxo, 0u32)
        var er = ((pxo as int * 7) % 251) as u8
        var eg = ((pxo as int * 13 + 5) % 251) as u8
        var eb = ((pxo as int * 29 + 11) % 251) as u8
        if(got.r != er || got.g != eg || got.b != eb || got.a != 255u8) { return fail("wide-pixel") }
        i = i + 1u32
    }
    ui_internal::image_store_release(h)
    return true
}
func perf_image() : bool {
    if(!make_large("/tmp/p28_1080.png")){return fail("large-source")}
    ui_internal::image_store_reset();var s=ui_images::image("/tmp/p28_1080.png");var r=ready(s);if(r is Option.None){return fail("large-decode")};var Some(h)=r else return false
    var theme=Theme.light();var ds=DisplayState.new(4u32);ds.list.viewport=Size.new(1920.0f,1080.0f);var p=unsafe(new_painter(&raw mut ds.list,&raw mut theme,Size.new(1920.0f,1080.0f)));p.image_ex(h,Rect.new(0.0f,0.0f,1920.0f,1080.0f),ImageFit.Fill,ImageFilter.Nearest,NineSlice.none())
    var b=ColorBuffer.new(1920u32,1080u32)
    var bt:[5]i64
    var k:u32=0u32
    while(k<5u32){var rr=unsafe(Rasterizer.new(&raw mut b));var t=std::chrono::Instant.now();var _=rr.render(&ds.list);bt[k]=t.elapsed().as_micros();k=k+1u32}
    var a:u32=1u32;while(a<5u32){var v=bt[a];var bb=a;while(bb>0u32&&bt[bb-1u32]>v){bt[bb]=bt[bb-1u32];bb=bb-1u32};bt[bb]=v;a=a+1u32}
    var ds2=DisplayState.new(4u32);ds2.list.viewport=Size.new(512.0f,512.0f);var p2=unsafe(new_painter(&raw mut ds2.list,&raw mut theme,Size.new(512.0f,512.0f)));p2.image_ex(h,Rect.new(0.0f,0.0f,512.0f,512.0f),ImageFit.Fill,ImageFilter.Bilinear,NineSlice.none());var b2=ColorBuffer.new(512u32,512u32)
    var st:[5]i64
    k=0u32
    while(k<5u32){var rr2=unsafe(Rasterizer.new(&raw mut b2));var t2=std::chrono::Instant.now();var _2=rr2.render(&ds2.list);st[k]=t2.elapsed().as_micros();k=k+1u32}
    a=1u32;while(a<5u32){var v=st[a];var bb=a;while(bb>0u32&&st[bb-1u32]>v){st[bb]=st[bb-1u32];bb=bb-1u32};st[bb]=v;a=a+1u32}
    unsafe{printf("images_1080p_blit_us p50=%ld p95=%ld images_512_bilinear_us p50=%ld p95=%ld\n",bt[2],bt[4],st[2],st[4])}
    comptime if(intrinsics::get_backend_name() == "LLVM") {
        if(bt[2]>4000i64||bt[4]>8000i64||st[2]>2000i64||st[4]>4000i64){return fail("image-perf-gate")}
    }
    ui_images::release(h);ui_internal::image_store_reset();return true
}
public func run_image_tests() : bool {
    if(!make_sources()){return false}
    if(!cache_decode()){return false}
    if(!cache_failures()){return false}
    if(!cache_lru()){return false}
    ui_internal::image_store_reset()
    var s=ui_images::image(src_path());var r=ready(s);if(r is Option.None){return fail("render-source")};var Some(h)=r else return false
    if(!render_checks(h)){return false}
    if(!simd_checks(h)){return false}
    if(!wide_bilinear_checks()){return false}
    if(!sheets(h)){return false}
    if(is_release()){if(!perf_image()){return false}}
    ui_images::release(h)
    ui_internal::image_store_close_global()
    return true
}
}
