// P3.1 deterministic headless presenter. No OS types, no timers, no fake host.
using std::Option;
using std::Result;
using std::string;
using std::Unit;
using std::string_view;
using std::vector;

public struct HeadlessPresenter {
    var front : vector<u8>
    var back : vector<u8>
    var desc : SurfaceDesc
    var scale_value : float
    var closed_value : bool
    var presents : u64
    var frame_requests : u64
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var damage_dropped : u32
    var cursor : Cursor
    var ime_rect : Rect

    public func new(width : u32, height : u32, scale : float) : HeadlessPresenter {
        var s=scale;if(s<=0.0f||s!=s){s=1.0f}
        var d=SurfaceDesc{width:width,height:height,stride:width*4u32,format:SurfaceFormat.Rgba8Premul}
        var p=HeadlessPresenter{front:vector<u8>(),back:vector<u8>(),desc:d,scale_value:s,
            closed_value:false,presents:0u64,frame_requests:0u64,
            last_damage_count:0u32,last_damage_bounds:Rect.zero(),damage_dropped:0u32,cursor:Cursor.Arrow,ime_rect:Rect.zero()}
        p.allocate();return p
    }
    func allocate(&mut self) {
        if(!surface_desc_valid(self.desc)){return}
        var n=(self.desc.height as u64)*(self.desc.stride as u64)
        if(n>0xFFFFFFFFu64){return}
        self.front.resize(n as size_t);self.back.resize(n as size_t)
    }
    public func info(&self) : HostInfo {
        return HostInfo{backend:string("headless"),scale:self.scale_value,monitors:1u32,caps:self.caps()}
    }
    public func caps(&self) : HostCaps { return host_caps_default() }
    public func is_closed(&self) : bool { return self.closed_value }
    public func present_count(&self) : u64 { return self.presents }
    public func frame_request_count(&self) : u64 { return self.frame_requests }
    public func damage_count(&self) : u32 { return self.last_damage_count }
    public func damage_bounds(&self) : Rect { return self.last_damage_bounds }
    public func damage_dropped_count(&self) : u32 { return self.damage_dropped }
    public func desc_value(&self) : SurfaceDesc { return self.desc }
    public func size(&self) : Size { return Size{width:self.desc.width as float,height:self.desc.height as float} }
    public func front_pixel(&self, x : u32, y : u32) : Color {
        if(x>=self.desc.width||y>=self.desc.height){return Color.rgba(0u8,0u8,0u8,0u8)}
        var o=(y as size_t)*(self.desc.stride as size_t)+(x as size_t)*4u
        if(o+3u>=self.front.size()){return Color.rgba(0u8,0u8,0u8,0u8)}
        unsafe {return Color.rgba(self.front.get_ptr(o)[0],self.front.get_ptr(o+1u)[0],self.front.get_ptr(o+2u)[0],self.front.get_ptr(o+3u)[0])}
    }
    public func acquire(&mut self, d : SurfaceDesc) : Result<Surface,UiError> {
        if(self.closed_value){return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(!surface_desc_valid(d)){return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"invalid surface description"))}
        if(d.width!=self.desc.width||d.height!=self.desc.height||d.stride!=self.desc.stride||d.format!=self.desc.format){
            return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"surface description mismatch"))
        }
        if(self.back.size() < (d.height as size_t)*(d.stride as size_t)){
            return Result.Err<Surface,UiError>(UiError.make(ErrorCode.Surface,"surface buffer too small"))
        }
        return Result.Ok<Surface,UiError>(Surface{desc:d,bytes:self.back.size(),data:self.back.mutable_data(),borrow_marker:std::PhantomData<&u8>{}})
    }
    public func present(&mut self, damage : &[Rect]) : Result<Unit,UiError> {
        if(self.closed_value){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        var n=damage.size() as u32
        self.last_damage_count=n
        self.last_damage_bounds=Rect.zero()
        if(n>0u32){self.last_damage_bounds=unsafe(damage.data()[0])}
        if(n>64u32){self.last_damage_count=64u32;self.damage_dropped=n-64u32}else{self.damage_dropped=0u32}
        var tmp=std::replace(&mut self.front,vector<u8>())
        var tmp2=std::replace(&mut self.back,tmp)
        self.front=tmp2
        self.presents=self.presents+1u64
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func resize(&mut self, width : u32, height : u32, scale : float) : Result<Unit,UiError> {
        if(self.closed_value){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface,"presenter closed"))}
        if(width==0u32||height==0u32||width>16384u32||height>16384u32){
            return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid surface size"))
        }
        var s=scale;if(s<=0.0f||s!=s){return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid scale"))}
        self.scale_value=s;self.desc=SurfaceDesc{width:width,height:height,stride:width*4u32,format:SurfaceFormat.Rgba8Premul}
        self.allocate();self.last_damage_count=0u32;self.last_damage_bounds=Rect.zero();self.damage_dropped=0u32
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func request_frame(&mut self) { if(!self.closed_value){self.frame_requests=self.frame_requests+1u64} }
    public func set_cursor(&mut self, c : Cursor) { self.cursor=c }
    public func set_ime_rect(&mut self, r : Rect) { self.ime_rect=r }
    public func close(&mut self) {
        if(self.closed_value){return}
        self.closed_value=true;self.front.clear();self.back.clear();self.last_damage_count=0u32
    }
}
