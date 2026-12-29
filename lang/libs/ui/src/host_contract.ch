// P3.1 host/present contract. No OS types: implementations live in ui_host /
// ui_native. The core only validates and consumes surfaces.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public enum SurfaceFormat { Bgra8Premul, Rgba8Premul, Rgba8SrgbPremul }

@direct_init
public struct SurfaceDesc {
    var width : u32
    var height : u32
    var stride : u32
    var format : SurfaceFormat
}

@direct_init
public struct Surface {
    var desc : SurfaceDesc
    var bytes : usize
    var data : *mut u8
    var borrow_marker : std::PhantomData<&u8>
}

@direct_init
public struct HostCaps {
    var partial_present : bool
    var vsync : bool
    var multi_window : bool
    var ime : bool
    var clipboard_images : bool
    var drop_files : bool
    var native_menus : bool
    var notifications : bool
    var a11y : bool
}

@direct_init
public struct HostInfo {
    var backend : string
    var scale : float
    var monitors : u32
    var caps : HostCaps
}

public func surface_format_bpp(f : SurfaceFormat) : u32 {
    switch(f) { SurfaceFormat.Bgra8Premul=>{return 4u32} SurfaceFormat.Rgba8Premul=>{return 4u32} SurfaceFormat.Rgba8SrgbPremul=>{return 4u32} }
    return 4u32
}
public func surface_desc_valid(d : SurfaceDesc) : bool {
    if(d.width == 0u32 || d.height == 0u32) { return false }
    if(d.width > 16384u32 || d.height > 16384u32) { return false }
    var min_stride = (d.width as u64) * 4u64
    if((d.stride as u64) < min_stride) { return false }
    var need = (d.height as u64) * (d.stride as u64)
    return need <= 0xFFFFFFFFFFFFFFFFu64
}
public func surface_bytes(d : SurfaceDesc) : Result<usize,UiError> {
    if(!surface_desc_valid(d)) { return Result.Err<usize,UiError>(UiError.make(ErrorCode.Surface, "invalid surface description")) }
    var n = (d.height as u64) * (d.stride as u64)
    return Result.Ok<usize,UiError>(n as usize)
}
public func logical_to_physical(v : float, scale : float) : i32 {
    if(scale <= 0.0f || scale != scale || v != v) { return 0i32 }
    var p = v * scale
    if(p > 100000000.0f) { p = 100000000.0f }
    if(p < -100000000.0f) { p = -100000000.0f }
    if(p >= 0.0f) { return p as i32 }
    return -((0.0f - p) as i32)
}
public func physical_to_logical(v : i32, scale : float) : float {
    if(scale <= 0.0f || scale != scale) { return 0.0f }
    return (v as float) / scale
}
public func host_caps_default() : HostCaps {
    return HostCaps { partial_present : false, vsync : true, multi_window : false,
        ime : false, clipboard_images : false, drop_files : false,
        native_menus : false, notifications : false, a11y : false }
}

public interface Presenter {
    func acquire(&mut self, desc : SurfaceDesc) : Result<Surface,UiError>
    func present(&mut self, damage : &[Rect]) : Result<Unit,UiError>
    func resize(&mut self, width : u32, height : u32, scale : float) : Result<Unit,UiError>
    func request_frame(&mut self)
    func set_cursor(&mut self, c : Cursor)
    func set_ime_rect(&mut self, r : Rect)
    func close(&mut self)
    func info(&self) : HostInfo
}

// Host-neutral drag/touch/file-drop payloads. The app input layer may map
// these to UiEvent payloads; no platform pointer/type crosses this boundary.
public enum HostInputKind { Pointer, Touch, DragEnter, DragOver, DragLeave, Drop, FileDrop, Key, Text }
@direct_init
public struct HostInput {
    var kind : HostInputKind
    var x : float
    var y : float
    var pointer_id : u32
    var buttons : u32
    var modifiers : Modifiers
    var text : string_view
    var files : [8]string_view
    var file_count : u8
}
public struct HostInputQueue {
    var entries : vector<HostInput>
    var capacity : u32
    var dropped : u32
    public func make(cap : u32) : HostInputQueue {
        var c=cap; if(c==0u32){c=64u32}; if(c>4096u32){c=4096u32}
        return HostInputQueue { entries : vector<HostInput>(), capacity : c, dropped : 0u32 }
    }
    public func push(&mut self, e : HostInput) : bool {
        if(self.entries.size() >= self.capacity as size_t) { self.dropped = self.dropped + 1u32; return false }
        self.entries.push(e); return true
    }
    public func pop(&mut self) : Option<HostInput> {
        if(self.entries.size() == 0u32) { return Option.None<HostInput>() }
        unsafe {
        var head = self.entries.get_ptr(0u32)[0]
        self.entries.remove(0u32)
        return Option.Some<HostInput>(head)
        }
    }
    public func size(&self) : u32 { return self.entries.size() as u32 }
    public func dropped_count(&self) : u32 { return self.dropped }
    public func clear(&mut self) { self.entries.clear(); self.dropped=0u32 }
}
