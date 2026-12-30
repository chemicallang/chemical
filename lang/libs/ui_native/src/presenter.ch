// P3.1 GTK presenter adapter. This wrapper owns no widgets: it exposes the
// existing CPU ColorBuffer through the host/present contract for the GTK draw
// path. Widget/cairo code stays in gtk.ch.
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public struct GtkPresenter {
    var buffer : *mut ui_internal::ColorBuffer
    var backend_value : string
    var scale_value : float
    var closed_value : bool
    var presents : u64
    var frame_requests : u64
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var damage_dropped : u32
    var bgra : vector<u8>
    var pixels_converted : u64
    var pixels_painted : u64
    var partial_presents : u64
    var full_presents : u64
    var last_full : bool
    var bgra_ready : bool
    var cursor : Cursor
    var ime_rect : Rect

    public unsafe func new(buffer : *mut ui_internal::ColorBuffer, scale : float) : GtkPresenter {
        return unsafe(GtkPresenter.new_backend(buffer,scale,"gtk3"))
    }
    public unsafe func new_backend(buffer : *mut ui_internal::ColorBuffer, scale : float, backend : string_view) : GtkPresenter {
        var s=scale;if(s<=0.0f||s!=s){s=1.0f}
        var p=GtkPresenter{buffer:buffer,backend_value:string(backend),scale_value:s,closed_value:false,presents:0u64,
            frame_requests:0u64,last_damage_count:0u32,last_damage_bounds:Rect.zero(),damage_dropped:0u32,
            bgra:vector<u8>(),pixels_converted:0u64,pixels_painted:0u64,partial_presents:0u64,
            full_presents:0u64,last_full:true,bgra_ready:false,
            cursor:Cursor.Arrow,ime_rect:Rect.zero()}
        if(buffer!=null){unsafe{var bp=&raw mut buffer[0];p.bgra.resize((bp.width as size_t)*(bp.height as size_t)*4u)}}
        return p
    }
    public func info(&self) : HostInfo {
        var caps=HostCaps{partial_present:false,vsync:true,multi_window:false,ime:false,
            clipboard_images:false,drop_files:false,native_menus:true,notifications:true,a11y:false}
        return HostInfo{backend:self.backend_value.copy(),scale:self.scale_value,monitors:1u32,caps:caps}
    }
    public func caps(&self) : HostCaps { return self.info().caps }
    public func is_closed(&self) : bool { return self.closed_value }
    public func present_count(&self) : u64 { return self.presents }
    public func frame_request_count(&self) : u64 { return self.frame_requests }
    public func damage_count(&self) : u32 { return self.last_damage_count }
    public func damage_bounds(&self) : Rect { return self.last_damage_bounds }
    public func converted_pixels(&self) : u64 { return self.pixels_converted }
    public func painted_pixels(&self) : u64 { return self.pixels_painted }
    public func partial_present_count(&self) : u64 { return self.partial_presents }
    public func full_present_count(&self) : u64 { return self.full_presents }
    public func last_full_present(&self) : bool { return self.last_full }
    public func desc_value(&self) : SurfaceDesc {
        if(self.buffer==null){return SurfaceDesc{width:0u32,height:0u32,stride:0u32,format:SurfaceFormat.Rgba8Premul}}
        unsafe {
        var b=self.buffer
        var bp=&raw mut b[0]
        return SurfaceDesc{width:bp.width,height:bp.height,stride:bp.stride,format:SurfaceFormat.Rgba8Premul}
        }
    }
    public func acquire(&mut self, d : SurfaceDesc) : Result<Surface,UiError> {
        if(self.closed_value){return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(self.buffer==null){return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"no GTK buffer"))}
        if(!surface_desc_valid(d)){return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"invalid surface description"))}
        unsafe {
        var b=self.buffer
        var bp=&raw mut b[0]
        if(d.width!=bp.width||d.height!=bp.height||d.stride!=bp.stride){
            return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"GTK surface mismatch"))
        }
        if(bp.pixels.size() < (d.height as size_t)*(d.stride as size_t)){
            return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"GTK buffer too small"))
        }
        return Result.Ok<Surface,UiError>(Surface{desc:d,bytes:bp.pixels.size(),data:bp.pixels.mutable_data(),borrow_marker:std::PhantomData<&u8>{}})
        }
    }
    public func present(&mut self, damage : &[Rect]) : Result<Unit,UiError> {
        if(self.closed_value){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(self.buffer==null){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"no GTK buffer"))}
        var n=damage.size() as u32
        self.last_damage_count=n
        self.last_damage_bounds = Rect.zero()
        var i : u32 = 0u32
        while(i < n) {
            var dr = unsafe(damage.data()[i as size_t])
            if(i == 0u32) { self.last_damage_bounds = dr } else { self.last_damage_bounds = self.last_damage_bounds.union(dr) }
            i = i + 1u32
        }
        if(n > 64u32) { self.last_damage_count = 64u32; self.damage_dropped = n - 64u32 } else { self.last_damage_count = n; self.damage_dropped = 0u32 }
        // A GTK3/Wayland draw target may not preserve pixels outside the
        // current damage rectangle. Present a complete frame.
        var full=true
        var converted:u64=0u64
        var painted:u64=0u64
        if(self.buffer!=null && self.bgra.size()>0u32){
            unsafe{
                var bp=&raw mut self.buffer[0]
                var dest_stride=bp.width*4u32
                var fa=vector<Rect>();fa.push(Rect.new(0.0f,0.0f,bp.width as float,bp.height as float))
                converted=ui_internal::raster_present_convert(unsafe(&*bp),self.bgra.mutable_data(),dest_stride,fa.as_span())
                painted=(bp.width as u64)*(bp.height as u64)
                if(full) {
                    // A full-frame present reports one full-frame damage rect,
                    // matching Win32Presenter rather than echoing partial inputs.
                    self.last_damage_count = 1u32
                    self.last_damage_bounds = Rect.new(0.0f, 0.0f, bp.width as float, bp.height as float)
                }
            }
        }
        self.bgra_ready=true
        self.last_full=full
        self.pixels_converted=converted
        self.pixels_painted=painted
        if(full){self.full_presents=self.full_presents+1u64}else{self.partial_presents=self.partial_presents+1u64}
        self.presents=self.presents+1u64
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func resize(&mut self, width : u32, height : u32, scale : float) : Result<Unit,UiError> {
        if(self.closed_value){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(width==0u32||height==0u32||width>16384u32||height>16384u32){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid GTK surface size"))}
        var s=scale;if(s<=0.0f||s!=s){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid GTK scale"))}
        if(self.buffer==null){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"no GTK buffer"))}
        unsafe {
        var b=self.buffer
        var bp=&raw mut b[0]
        var nb=ui_internal::ColorBuffer.new(width,height)
        *bp=nb
        self.bgra.resize((width as size_t)*(height as size_t)*4u)
        self.bgra_ready=false
        }
        self.scale_value=s;self.last_damage_count=0u32;self.last_damage_bounds=Rect.zero();self.damage_dropped=0u32
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func request_frame(&mut self) { if(!self.closed_value){self.frame_requests=self.frame_requests+1u64} }
    public func set_cursor(&mut self, c : Cursor) { self.cursor=c }
    public func set_ime_rect(&mut self, r : Rect) { self.ime_rect=r }
    public func close(&mut self) { self.closed_value=true;self.last_damage_count=0u32 }
}
