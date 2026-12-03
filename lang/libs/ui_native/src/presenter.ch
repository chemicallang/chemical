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
    var cursor : Cursor
    var ime_rect : Rect

    public func new(buffer : *mut ui_internal::ColorBuffer, scale : float) : GtkPresenter {
        return GtkPresenter.new_backend(buffer,scale,"gtk3")
    }
    public func new_backend(buffer : *mut ui_internal::ColorBuffer, scale : float, backend : string_view) : GtkPresenter {
        var s=scale;if(s<=0.0f||s!=s){s=1.0f}
        return GtkPresenter{buffer:buffer,backend_value:string(backend),scale_value:s,closed_value:false,presents:0u64,
            frame_requests:0u64,last_damage_count:0u32,last_damage_bounds:Rect.zero(),damage_dropped:0u32,
            cursor:Cursor.Arrow,ime_rect:Rect.zero()}
    }
    public func info(&self) : HostInfo {
        var caps=HostCaps{partial_present:false,vsync:true,multi_window:false,ime:false,
            clipboard_images:false,drop_files:false,native_menus:false,notifications:false,a11y:false}
        return HostInfo{backend:self.backend_value.copy(),scale:self.scale_value,monitors:1u32,caps:caps}
    }
    public func caps(&self) : HostCaps { return self.info().caps }
    public func is_closed(&self) : bool { return self.closed_value }
    public func present_count(&self) : u64 { return self.presents }
    public func frame_request_count(&self) : u64 { return self.frame_requests }
    public func damage_count(&self) : u32 { return self.last_damage_count }
    public func damage_bounds(&self) : Rect { return self.last_damage_bounds }
    public func desc_value(&self) : SurfaceDesc {
        if(self.buffer==null){return SurfaceDesc{width:0u32,height:0u32,stride:0u32,format:SurfaceFormat.Rgba8Premul}}
        unsafe {
        var b=self.buffer
        var bp=&raw mut b[0]
        return SurfaceDesc{width:bp.width,height:bp.height,stride:bp.stride,format:SurfaceFormat.Rgba8Premul}
        }
    }
    public func <'a> acquire(&'a mut self, d : SurfaceDesc) : Result<Surface<'a>,UiError> {
        if(self.closed_value){return Result.Err<Surface<'a>,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(self.buffer==null){return Result.Err<Surface<'a>,UiError>(UiError.make(ErrorCode.Surface,"no GTK buffer"))}
        if(!surface_desc_valid(d)){return Result.Err<Surface<'a>,UiError>(UiError.make(ErrorCode.Surface,"invalid surface description"))}
        unsafe {
        var b=self.buffer
        var bp=&raw mut b[0]
        if(d.width!=bp.width||d.height!=bp.height||d.stride!=bp.stride){
            return Result.Err<Surface<'a>,UiError>(UiError.make(ErrorCode.Surface,"GTK surface mismatch"))
        }
        if(bp.pixels.size() < (d.height as size_t)*(d.stride as size_t)){
            return Result.Err<Surface<'a>,UiError>(UiError.make(ErrorCode.Surface,"GTK buffer too small"))
        }
        return Result.Ok<Surface<'a>,UiError>(Surface<'a>{desc:d,bytes:bp.pixels.size(),data:bp.pixels.mutable_data()})
        }
    }
    public func present(&mut self, damage : &[Rect]) : Result<Unit,UiError> {
        if(self.closed_value){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(self.buffer==null){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"no GTK buffer"))}
        var n=damage.size() as u32
        self.last_damage_count=n
        self.last_damage_bounds=Rect.zero()
        if(n>0u32){self.last_damage_bounds=unsafe(damage.data()[0])}
        if(n>64u32){self.last_damage_count=64u32;self.damage_dropped=n-64u32}else{self.damage_dropped=0u32}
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
        }
        self.scale_value=s;self.last_damage_count=0u32;self.last_damage_bounds=Rect.zero();self.damage_dropped=0u32
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func request_frame(&mut self) { if(!self.closed_value){self.frame_requests=self.frame_requests+1u64} }
    public func set_cursor(&mut self, c : Cursor) { self.cursor=c }
    public func set_ime_rect(&mut self, r : Rect) { self.ime_rect=r }
    public func close(&mut self) { self.closed_value=true;self.last_damage_count=0u32 }
}
