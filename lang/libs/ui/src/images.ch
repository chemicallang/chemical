// P2.8 synchronous v1 image cache. The core stores owned decoded pixels and
// opaque generational handles; path reading lives here so ViewBuilder.image can
// resolve an ImageSource.Path before display/raster. No async claim.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_internal {

@direct_init
public struct ImageEntry {
    var handle : ImageHandle
    var image : Option<image::Image>
    var hash : u64
    var bytes : u64
    var width : u32
    var height : u32
    var channels : u32
    var opaque : bool
    var age : u64
    var alive : bool
    var source : string
}
@direct_init
public struct ImageRasterInfo {
    var pixels : *u8
    var width : u32
    var height : u32
    var channels : u32
    var opaque : bool
    var valid : bool
}
@direct_init
@no_drop
public struct ImageStore {
    var entries : vector<ImageEntry>
    var bytes : u64
    var max_bytes : u64
    var max_encoded_bytes : u64
    var max_pixels : u64
    var max_entries : u32
    var age : u64
    var hits : u64
    var misses : u64
    var dedup : u64
    var evictions : u64
    var failures : u64
    var closed : bool

    public func new() : ImageStore {
        return ImageStore { entries : vector<ImageEntry>(), bytes : 0u64,
            max_bytes : 256u64 * 1024u64 * 1024u64,
            max_encoded_bytes : 64u64 * 1024u64 * 1024u64,
            max_pixels : 16u64 * 1024u64 * 1024u64,
            max_entries : 64u32, age : 0u64, hits : 0u64, misses : 0u64,
            dedup : 0u64, evictions : 0u64, failures : 0u64, closed : false }
    }
    public func stats(&self) : ImageCacheStats {
        return ImageCacheStats { entries : self.entries.size() as u32, bytes : self.bytes,
            hits : self.hits, misses : self.misses, dedup : self.dedup,
            evictions : self.evictions, failures : self.failures }
    }
    func find_hash(&self, hash : u64) : Option<size_t> {
        unsafe {
            var i : size_t = 0u
            while(i < self.entries.size()) {
                var e = self.entries.get_ptr(i)
                if(e.alive && e.hash == hash) { return Option.Some<size_t>(i) }
                i = i + 1u
            }
            return Option.None<size_t>()
        }
    }
    func find_handle(&self, h : ImageHandle) : Option<size_t> {
        unsafe {
            var i : size_t = 0u
            while(i < self.entries.size()) {
                var e = self.entries.get_ptr(i)
                if(e.alive && e.handle.index() == h.index() && e.handle.generation() == h.generation()) {
                    return Option.Some<size_t>(i)
                }
                i = i + 1u
            }
            return Option.None<size_t>()
        }
    }
    func release_slot(&mut self, idx : size_t) : bool {
        unsafe {
            if(idx >= self.entries.size()) { return false }
            var e = self.entries.get_ptr(idx)
            if(!e.alive) { return false }
            e.alive = false
            e.image = Option.None<image::Image>()
            if(e.bytes <= self.bytes) { self.bytes = self.bytes - e.bytes } else { self.bytes = 0u64 }
            e.bytes = 0u64
            return true
        }
    }
    func pick_slot(&mut self) : Option<size_t> {
        unsafe {
            var i : size_t = 0u
            while(i < self.entries.size()) {
                if(!self.entries.get_ptr(i).alive) { return Option.Some<size_t>(i) }
                i = i + 1u
            }
            if(self.entries.size() < self.max_entries as size_t) {
                self.entries.push(ImageEntry { handle : ImageHandle.zero(), image : Option.None<image::Image>(),
                    hash : 0u64, bytes : 0u64, width : 0u32, height : 0u32, channels : 0u32,
                    opaque : false, age : 0u64, alive : false, source : "" })
                return Option.Some<size_t>(self.entries.size() - 1u)
            }
            var victim : size_t = 0u
            var j : size_t = 0u
            while(j < self.entries.size()) { if(self.entries.get_ptr(j).alive && self.entries.get_ptr(j).age < self.entries.get_ptr(victim).age) { victim = j }; j = j + 1u }
            var _ = self.release_slot(victim)
            self.evictions = self.evictions + 1u64
            return Option.Some<size_t>(victim)
        }
    }
    public func put(&mut self, img : image::Image, hash : u64, source : string_view) : Option<ImageHandle> {
        unsafe {
            if(self.closed) { return Option.None<ImageHandle>() }
            var existing = self.find_hash(hash)
            if(existing is Option.Some) { var Some(idx)=existing else return Option.None<ImageHandle>(); var e=self.entries.get_ptr(idx); self.age=self.age+1u64; e.age=self.age; self.hits=self.hits+1u64; self.dedup=self.dedup+1u64; return Option.Some<ImageHandle>(e.handle) }
            var width = img.width() as u32; var height = img.height() as u32; var channels = img.channels() as u32
            var n = (width as u64) * (height as u64) * (channels as u64)
            if(width==0u32 || height==0u32 || channels<1u32 || channels>4u32 || n > self.max_bytes) { return Option.None<ImageHandle>() }
            var slot = self.pick_slot()
            if(slot is Option.None) { return Option.None<ImageHandle>() }
            var Some(si)=slot else return Option.None<ImageHandle>()
                    var opq=true
            if(channels==2u32 || channels==4u32){var alpha=channels-1u32;var pix=img.pixels();var q:size_t=0u;while(q<pix.size()){if(pix[q+alpha as size_t]!=255u8){opq=false;break};q=q+channels as size_t}}
            var old = self.entries.get_ptr(si)
            var gen : u32 = 1u32
            if(old.handle.index()==si as u32) { gen = old.handle.generation() + 1u32; if(gen==0u32) { gen=1u32 } }
            var h = ImageHandle.make(si as u32, gen)
            old.handle=h; old.image=Option.Some<image::Image>(img); old.hash=hash; old.bytes=n
            old.width=width; old.height=height; old.channels=channels; old.opaque=opq; old.age=self.age+1u64
            old.alive=true; old.source.clear(); old.source.append_view(&source)
            self.age=self.age+1u64; self.bytes=self.bytes+n; self.misses=self.misses+1u64
            return Option.Some<ImageHandle>(h)
        }
    }
    public func clear(&mut self) {
        unsafe {
            var i : size_t = 0u
            while(i < self.entries.size()) { self.entries.get_ptr(i).image = Option.None<image::Image>(); i=i+1u }
            self.entries.release(); self.bytes=0u64
        }
    }
    public func close(&mut self) { self.closed=true; self.clear() }
}

var g_image_store_ptr : *mut ImageStore = null

public func image_store_ptr() : *mut ImageStore {
    unsafe {
    if(g_image_store_ptr == null) {
        g_image_store_ptr = malloc(sizeof(ImageStore)) as *mut ImageStore
        if(g_image_store_ptr == null) { return null }
        g_image_store_ptr[0] = ImageStore.new()
    }
    return g_image_store_ptr
    }
}
public func image_store_reset() {
    unsafe {
    if(g_image_store_ptr != null) { g_image_store_ptr[0].close(); dealloc g_image_store_ptr }
    g_image_store_ptr = malloc(sizeof(ImageStore)) as *mut ImageStore
    if(g_image_store_ptr != null) { g_image_store_ptr[0] = ImageStore.new() }
    }
}
public func image_store_stats() : ImageCacheStats { unsafe { return (*image_store_ptr()).stats() } }
public func image_store_close_global() { unsafe { if(g_image_store_ptr != null) { g_image_store_ptr[0].close(); dealloc g_image_store_ptr; g_image_store_ptr = null } } }
public func image_store_configure(max_bytes : u64, max_entries : u32) {
    unsafe {
    if(g_image_store_ptr != null) { g_image_store_ptr[0].close(); dealloc g_image_store_ptr }
    g_image_store_ptr = malloc(sizeof(ImageStore)) as *mut ImageStore
    if(g_image_store_ptr != null) {
        g_image_store_ptr[0] = ImageStore.new()
        g_image_store_ptr[0].max_bytes = max_bytes
        g_image_store_ptr[0].max_entries = max_entries
    }
    }
}

func image_hash(bytes : &[u8]) : u64 {
    var h:u64=1469598103934665603u64;var i:size_t=0u
    while(i<bytes.size()){h=(h ^ (bytes[i] as u64))*1099511628211u64;i=i+1u}
    return h
}
func image_error(code : ErrorCode, msg : string_view) : UiError { return UiError.make(code, msg) }
func image_unsupported(bytes : &[u8]) : bool {
    if(bytes.size()>=2u && bytes[0]==0xFFu8 && bytes[1]==0xD8u8){return true}
    if(bytes.size()>=12u && bytes[0]=='R' as u8 && bytes[1]=='I' as u8 && bytes[2]=='F' as u8 && bytes[3]=='F' as u8 && bytes[8]=='W' as u8 && bytes[9]=='E' as u8 && bytes[10]=='B' as u8 && bytes[11]=='P' as u8){return true}
    if(bytes.size()>=5u && bytes[0]=='<' as u8){return true}
    return false
}
func image_png_dims(bytes : &[u8]) : Option<Size> {
    if(bytes.size()<33u){return Option.None<Size>()}
    if(bytes[0]!=0x89u8 || bytes[1]!='P' as u8 || bytes[2]!='N' as u8 || bytes[3]!='G' as u8){return Option.None<Size>()}
    var w:u32=((bytes[16] as u32)<<24u32)|((bytes[17] as u32)<<16u32)|((bytes[18] as u32)<<8u32)|(bytes[19] as u32)
    var h:u32=((bytes[20] as u32)<<24u32)|((bytes[21] as u32)<<16u32)|((bytes[22] as u32)<<8u32)|(bytes[23] as u32)
    if(w==0u32 || h==0u32){return Option.None<Size>()}
    return Option.Some<Size>(Size.new(w as float,h as float))
}
func image_reject_path(path : string_view) : bool {
    if(path.size()==0u || path.size()>4096u){return true}
    var i:size_t=0u
    while(i<path.size()){if(unsafe(path.data()[i])==0 as char){return true};i=i+1u}
    if(path.starts_with("../") || path.starts_with("/dev/") || path.starts_with("/proc/") || path.starts_with("\\\\.\\")){return true}
    // Reject any parent traversal component.
    var p:size_t=0u
    while(p+1u<path.size()){if(unsafe(path.data()[p])=='.' && unsafe(path.data()[p+1u])=='.'){return true};p=p+1u}
    return false
}
public func image_store_load_bytes(bytes : &[u8], hash_in : u64) : ImageState {
    unsafe {
    var store=image_store_ptr()
    if(store==null){return ImageState.Failed(image_error(ErrorCode.Internal,"image store unavailable"))}
    if(bytes.size()==0u){(*store).failures=(*store).failures+1u64;return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"empty image"))}
    if(bytes.size() as u64 > (*store).max_encoded_bytes){(*store).failures=(*store).failures+1u64;return ImageState.Failed(image_error(ErrorCode.ResourceExhausted,"encoded image too large"))}
    var h=hash_in;if(h==0u64){h=image_hash(bytes)}
    var found=(*store).find_hash(h);if(found is Option.Some){var Some(idx)=found else return ImageState.Missing();var e=(*store).entries.get_ptr(idx);(*store).age=(*store).age+1u64;e.age=(*store).age;(*store).hits=(*store).hits+1u64;(*store).dedup=(*store).dedup+1u64;return ImageState.Ready(e.handle)}
    if(image_unsupported(bytes)){(*store).failures=(*store).failures+1u64;return ImageState.Failed(image_error(ErrorCode.Unsupported,"JPEG/WebP/SVG not supported in v1"))}
    var dims=image_png_dims(bytes);if(dims is Option.None){(*store).failures=(*store).failures+1u64;return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"not a PNG image"))}
    var Some(ds)=dims else return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"invalid PNG dimensions"))
    var pixels=(ds.width as u64)*(ds.height as u64)
    if(pixels > (*store).max_pixels){(*store).failures=(*store).failures+1u64;return ImageState.Failed(image_error(ErrorCode.ResourceExhausted,"image dimensions exceed limit"))}
    var dec=image::Image.from_png(bytes)
    if(dec is Result.Err){(*store).failures=(*store).failures+1u64;return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"PNG decode failed"))}
    var Ok(img)=dec else return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"PNG decode failed"))
    var ready=(*store).put(img,h,"bytes")
    if(ready is Option.Some){var Some(hh)=ready else return ImageState.Failed(image_error(ErrorCode.ResourceExhausted,"image cache full"));return ImageState.Ready(hh)}
    return ImageState.Failed(image_error(ErrorCode.ResourceExhausted,"image cache full"))
    }
}
public func image_store_load_path(path_text : string_view) : ImageState {
    unsafe {
    if(image_reject_path(path_text)){return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"rejected image path"))}
    var p=path::PathBuf.from(path_text)
    var md=fs::metadata(&p.as_path())
    if(md is Result.Err){return ImageState.Failed(image_error(ErrorCode.Io,"image metadata failed"))}
    var Ok(m)=md else return ImageState.Failed(image_error(ErrorCode.Io,"image metadata failed"))
    if(m.is_symlink || !m.is_file){return ImageState.Failed(image_error(ErrorCode.InvalidArgument,"image path is not a regular file"))}
    var store=image_store_ptr();if(m.len as u64>(*store).max_encoded_bytes){return ImageState.Failed(image_error(ErrorCode.ResourceExhausted,"encoded image too large"))}
    var rd=fs::read(&p.as_path());if(rd is Result.Err){return ImageState.Failed(image_error(ErrorCode.Io,"image read failed"))}
    var Ok(bytes)=rd else return ImageState.Failed(image_error(ErrorCode.Io,"image read failed"))
    return image_store_load_bytes(bytes.as_span(),0u64)
    }
}
public func image_store_state(h : ImageHandle) : ImageState {
    unsafe {
    var store=image_store_ptr();var f=(*store).find_handle(h)
    if(f is Option.Some){var Some(i)=f else return ImageState.Missing();return ImageState.Ready(h)}
    return ImageState.Missing()
    }
}
public func image_store_release(h : ImageHandle) {
    unsafe {
    var store=image_store_ptr();var f=(*store).find_handle(h)
    if(f is Option.Some){var Some(i)=f else return;var _=(*store).release_slot(i)}
    }
}
public func image_store_info(h : ImageHandle) : ImageRasterInfo {
    unsafe {
    var store=image_store_ptr();var f=(*store).find_handle(h)
    if(f is Option.None){return ImageRasterInfo{pixels:null,width:0u32,height:0u32,channels:0u32,opaque:false,valid:false}}
    var Some(i)=f else return ImageRasterInfo{pixels:null,width:0u32,height:0u32,channels:0u32,opaque:false,valid:false}
    var e=(*store).entries.get_ptr(i)
    if(e.image is Option.None){return ImageRasterInfo{pixels:null,width:0u32,height:0u32,channels:0u32,opaque:false,valid:false}}
    var Some(img)=e.image else return ImageRasterInfo{pixels:null,width:0u32,height:0u32,channels:0u32,opaque:false,valid:false}
    return ImageRasterInfo{pixels:img.pixels().data() as *mut u8,width:e.width,height:e.height,channels:e.channels,opaque:e.opaque,valid:true}
    }
}
}
