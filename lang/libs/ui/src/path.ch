// P2.7 vector path flattening. Commands are vector graphics input; output is
// deterministic screen-space polylines/contours for the coverage rasterizer.
using std::Result;
using std::Unit;
using std::string_view;
using std::vector;
@extern func atan2f(y : float, x : float) : float

@direct_init
public struct PathFlatten {
    var points : vector<Point>
    var ends : vector<u32>
    var bounds : Rect
    var valid : bool
}

func path_finite(p:Point) : bool { return finite32(p.x) && finite32(p.y) }
func path_add_point(out:*mut PathFlatten,p:Point) {
    unsafe {
        if(!path_finite(p)){out.valid=false;return}
        if(out.points.size()>=65536u32){out.valid=false;return}
        out.points.push(p)
    }
}
func path_quad(out:*mut PathFlatten,p0:Point,p1:Point,p2:Point,tol:float,depth:u8) {
    if(depth>=8u8){path_add_point(out,p2);return}
    var mx=(p0.x+2.0f*p1.x+p2.x)*0.25f; var my=(p0.y+2.0f*p1.y+p2.y)*0.25f
    var dx=(p0.x+p2.x)*0.5f-mx; var dy=(p0.y+p2.y)*0.5f-my
    if(dx*dx+dy*dy<=tol*tol){path_add_point(out,p2);return}
    var a=Point.new((p0.x+p1.x)*0.5f,(p0.y+p1.y)*0.5f)
    var b=Point.new((p1.x+p2.x)*0.5f,(p1.y+p2.y)*0.5f)
    path_quad(out,p0,a,Point.new(mx,my),tol,depth+1u8)
    path_quad(out,Point.new(mx,my),b,p2,tol,depth+1u8)
}
func path_cubic(out:*mut PathFlatten,p0:Point,p1:Point,p2:Point,p3:Point,tol:float,depth:u8) {
    if(depth>=10u8){path_add_point(out,p3);return}
    var ax=(p0.x+p1.x)*0.5f;var ay=(p0.y+p1.y)*0.5f
    var bx=(p1.x+p2.x)*0.5f;var by=(p1.y+p2.y)*0.5f
    var cx=(p2.x+p3.x)*0.5f;var cy=(p2.y+p3.y)*0.5f
    var dx=(ax+bx)*0.5f;var dy=(ay+by)*0.5f
    var ex=(bx+cx)*0.5f;var ey=(by+cy)*0.5f
    var mx=(dx+ex)*0.5f;var my=(dy+ey)*0.5f
    var qx=(p0.x+p3.x)*0.5f;var qy=(p0.y+p3.y)*0.5f
    if((qx-mx)*(qx-mx)+(qy-my)*(qy-my)<=tol*tol){path_add_point(out,p3);return}
    path_cubic(out,p0,Point.new(ax,ay),Point.new(dx,dy),Point.new(mx,my),tol,depth+1u8)
    path_cubic(out,Point.new(mx,my),Point.new(ex,ey),Point.new(cx,cy),p3,tol,depth+1u8)
}
func path_arc(out:*mut PathFlatten,p0:Point,rx0:float,ry0:float,rot_deg:float,large:bool,sweep:bool,p:Point) {
    var rx=rx0;var ry=ry0;if(rx<0.0f){rx=0.0f-rx};if(ry<0.0f){ry=0.0f-ry}
    if(rx==0.0f||ry==0.0f){path_add_point(out,p);return}
    var phi=rot_deg*3.14159265358979323846f/180.0f
    var cs=cos32(phi);var sn=sin32(phi)
    var dx=(p0.x-p.x)*0.5f;var dy=(p0.y-p.y)*0.5f
    var x1=cs*dx+sn*dy;var y1=-sn*dx+cs*dy
    var rr=x1*x1/(rx*rx)+y1*y1/(ry*ry)
    if(rr>1.0f){var s=sqrt32(rr);rx=rx*s;ry=ry*s}
    var num=rx*rx*ry*ry-rx*rx*y1*y1-ry*ry*x1*x1
    var den=rx*rx*y1*y1+ry*ry*x1*x1
    var coef=0.0f;if(den>0.0f){coef=sqrt32(num/den)}
    if(large==sweep){coef=0.0f-coef}
    var cxp=coef*(rx*y1/ry);var cyp=coef*(-ry*x1/rx)
    var cx=cs*cxp-sn*cyp+(p0.x+p.x)*0.5f;var cy=sn*cxp+cs*cyp+(p0.y+p.y)*0.5f
    var ux=(x1-cxp)/rx;var uy=(y1-cyp)/ry;var vx=(-x1-cxp)/rx;var vy=(-y1-cyp)/ry
    var a0=unsafe(atan2f(uy,ux));var a1=unsafe(atan2f(vy,vx))-a0
    if(!sweep && a1>0.0f){a1=a1-2.0f*3.14159265358979323846f}
    if(sweep && a1<0.0f){a1=a1+2.0f*3.14159265358979323846f}
    var steps=(absf32(a1)*8.0f) as u32;if(steps<1u32){steps=1u32};if(steps>64u32){steps=64u32}
    var k:u32=1u32;while(k<=steps){var t=(k as float)/(steps as float);var a=a0+a1*t
        var ex=rx*cos32(a);var ey=ry*sin32(a);var px=cs*ex-sn*ey+cx;var py=sn*ex+cs*ey+cy
        path_add_point(out,Point.new(px,py));k=k+1u32}
}
public func path_flatten(path : &Path) : PathFlatten {
    unsafe {
    var out=PathFlatten{points:vector<Point>(),ends:vector<u32>(),bounds:Rect.zero(),valid:true}
    var cur=Point.zero();var start=Point.zero();var last_c:Point=Point.zero()
    var prev_cubic=false;var prev_quad=false
    var contour_start:size_t=0u;var open=false
    var i:size_t=0u
    while(i<path.commands.size()) {
        var c=path.commands.get_ptr(i)[0]
        var is_cubic=false;var is_quad=false
        switch(c) {
            MoveTo(p)=>{ if(open){out.ends.push((out.points.size()-1u) as u32)};cur=p;start=p;contour_start=out.points.size();path_add_point(&raw mut out,p);open=true }
            MoveBy(p)=>{ var np=Point.new(cur.x+p.x,cur.y+p.y);if(open){out.ends.push((out.points.size()-1u) as u32)};cur=np;start=np;contour_start=out.points.size();path_add_point(&raw mut out,np);open=true }
            LineTo(p)=>{path_add_point(&raw mut out,p);cur=p}
            LineBy(p)=>{cur=Point.new(cur.x+p.x,cur.y+p.y);path_add_point(&raw mut out,cur)}
            HorizontalTo(x)=>{cur=Point.new(x,cur.y);path_add_point(&raw mut out,cur)}
            HorizontalBy(dx)=>{cur=Point.new(cur.x+dx,cur.y);path_add_point(&raw mut out,cur)}
            VerticalTo(y)=>{cur=Point.new(cur.x,y);path_add_point(&raw mut out,cur)}
            VerticalBy(dy)=>{cur=Point.new(cur.x,cur.y+dy);path_add_point(&raw mut out,cur)}
            QuadTo(cp,p)=>{path_quad(&raw mut out,cur,cp,p,1.0f/16.0f,0u8);last_c=cp;cur=p;is_quad=true}
            QuadBy(cp,p)=>{var c2=Point.new(cur.x+cp.x,cur.y+cp.y);var p2=Point.new(cur.x+p.x,cur.y+p.y);path_quad(&raw mut out,cur,c2,p2,1.0f/16.0f,0u8);last_c=c2;cur=p2;is_quad=true}
            CubicTo(c1,c2,p)=>{path_cubic(&raw mut out,cur,c1,c2,p,1.0f/16.0f,0u8);last_c=c2;cur=p;is_cubic=true}
            CubicBy(c1,c2,p)=>{var q1=Point.new(cur.x+c1.x,cur.y+c1.y);var q2=Point.new(cur.x+c2.x,cur.y+c2.y);var q3=Point.new(cur.x+p.x,cur.y+p.y);path_cubic(&raw mut out,cur,q1,q2,q3,1.0f/16.0f,0u8);last_c=q2;cur=q3;is_cubic=true}
            SmoothQuadTo(p)=>{var c1=cur;if(prev_quad){c1=Point.new(2.0f*cur.x-last_c.x,2.0f*cur.y-last_c.y)};path_quad(&raw mut out,cur,c1,p,1.0f/16.0f,0u8);last_c=c1;cur=p;is_quad=true}
            SmoothQuadBy(p)=>{var p2=Point.new(cur.x+p.x,cur.y+p.y);var c1=cur;if(prev_quad){c1=Point.new(2.0f*cur.x-last_c.x,2.0f*cur.y-last_c.y)};path_quad(&raw mut out,cur,c1,p2,1.0f/16.0f,0u8);last_c=c1;cur=p2;is_quad=true}
            SmoothCubicTo(c2,p)=>{var c1=cur;if(prev_cubic){c1=Point.new(2.0f*cur.x-last_c.x,2.0f*cur.y-last_c.y)};path_cubic(&raw mut out,cur,c1,c2,p,1.0f/16.0f,0u8);last_c=c2;cur=p;is_cubic=true}
            SmoothCubicBy(c2,p)=>{var q2=Point.new(cur.x+c2.x,cur.y+c2.y);var p3=Point.new(cur.x+p.x,cur.y+p.y);var c1=cur;if(prev_cubic){c1=Point.new(2.0f*cur.x-last_c.x,2.0f*cur.y-last_c.y)};path_cubic(&raw mut out,cur,c1,q2,p3,1.0f/16.0f,0u8);last_c=q2;cur=p3;is_cubic=true}
            ArcTo(rx,ry,rot,large,sweep,p)=>{path_arc(&raw mut out,cur,rx,ry,rot,large,sweep,p);cur=p}
            ArcBy(rx,ry,rot,large,sweep,p)=>{var p2=Point.new(cur.x+p.x,cur.y+p.y);path_arc(&raw mut out,cur,rx,ry,rot,large,sweep,p2);cur=p2}
            Close()=>{ if(open){path_add_point(&raw mut out,start);out.ends.push((out.points.size()-1u) as u32);open=false;cur=start} }
        }
        prev_cubic=is_cubic;prev_quad=is_quad
        i=i+1u
    }
    if(open){out.ends.push((out.points.size()-1u) as u32)}
    if(out.points.size()>0u){var minx=out.points.get_ptr(0)[0].x;var maxx=minx;var miny=out.points.get_ptr(0)[0].y;var maxy=miny
        var j:size_t=0u;while(j<out.points.size()){var p=out.points.get_ptr(j)[0];if(p.x<minx){minx=p.x};if(p.x>maxx){maxx=p.x};if(p.y<miny){miny=p.y};if(p.y>maxy){maxy=p.y};j=j+1u};out.bounds=Rect.from_ltrb(minx,miny,maxx,maxy)}
    return out
    }
}
public func path_point_transform(p:Point,t:Transform2D) : Point { return t.transform_point(p) }

// Test/diagnostic boundary for malformed float path input. Kept in the
// internal namespace; production callers supply ordinary Points.
public namespace ui_internal {
public func path_point_from_bits(xb : u32, yb : u32) : Point {
    unsafe { return Point { x : f32_from_bits(xb), y : f32_from_bits(yb) } }
}
}

public func path_validate(path : &Path) : Result<Unit, UiError> {
    var flat = path_flatten(path)
    if(!flat.valid) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "path has non-finite coordinates")) }
    return Result.Ok<Unit,UiError>(Unit{})
}
public func path_bounds(path : &Path) : Result<Rect, UiError> {
    var flat = path_flatten(path)
    if(!flat.valid) { return Result.Err<Rect,UiError>(UiError.make(ErrorCode.InvalidArgument, "path has non-finite coordinates")) }
    return Result.Ok<Rect,UiError>(flat.bounds)
}

// Minimal SVG-style path-data parser for the M/L/H/V/C/S/Q/T/A/Z command set.
// It accepts absolute and relative commands, comma/whitespace separators, and
// numeric exponents. Malformed or non-finite input returns a typed UiError.
@direct_init
struct PathNumber { var value : float; var next : size_t; var ok : bool }

func path_char_at(d : string_view, i : size_t) : char {
    if(i >= d.size()) { return 0 as char }
    return unsafe(d.data()[i])
}
func path_is_space(ch : char) : bool {
    return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == ','
}
func path_is_digit(ch : char) : bool { return ch >= '0' && ch <= '9' }
func path_skip_space(d : string_view, i : *mut size_t) {
    unsafe { while(*i < d.size() && path_is_space(path_char_at(d,*i))) { *i = *i + 1u } }
}
func path_parse_number(d : string_view, start : size_t) : PathNumber {
    var i = start; var sign : f64 = 1.0
    if(path_char_at(d,i) == '-') { sign = 0.0 - 1.0; i = i + 1u }
    else if(path_char_at(d,i) == '+') { i = i + 1u }
    var any = false; var whole : f64 = 0.0
    while(path_is_digit(path_char_at(d,i))) { whole = whole * 10.0 + ((path_char_at(d,i) as int) - 48) as f64; i = i + 1u; any = true }
    var frac : f64 = 0.0; var scale : f64 = 1.0
    if(path_char_at(d,i) == '.') {
        i = i + 1u
        while(path_is_digit(path_char_at(d,i))) { frac = frac * 10.0 + ((path_char_at(d,i) as int) - 48) as f64; scale = scale * 10.0; i = i + 1u; any = true }
    }
    if(!any) { return PathNumber { value : 0.0f, next : start, ok : false } }
    var value = (whole + frac / scale) * sign
    if(path_char_at(d,i) == 'e' || path_char_at(d,i) == 'E') {
        i = i + 1u; var esign : i32 = 1; var en : i32 = 0; var eany = false
        if(path_char_at(d,i) == '-') { esign = -1; i = i + 1u } else if(path_char_at(d,i) == '+') { i = i + 1u }
        while(path_is_digit(path_char_at(d,i))) { en = en * 10 + ((path_char_at(d,i) as int) - 48); i = i + 1u; eany = true }
        if(!eany) { return PathNumber { value : 0.0f, next : start, ok : false } }
        var k : i32 = 0
        while(k < en) { if(esign > 0) { value = value * 10.0 } else { value = value / 10.0 }; k = k + 1 }
    }
    var v = value as float
    if(!finite32(v)) { return PathNumber { value : 0.0f, next : start, ok : false } }
    return PathNumber { value : v, next : i, ok : true }
}
func path_take(d : string_view, i : *mut size_t) : Result<float, UiError> {
    unsafe {
        path_skip_space(d,i)
        var n = path_parse_number(d,*i)
        if(!n.ok) { return Result.Err<float,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid path number")) }
        *i = n.next
        return Result.Ok<float,UiError>(n.value)
    }
}
func path_parse_commands(d : string_view) : Result<vector<PathCommand>, UiError> {
    var cmds = vector<PathCommand>()
    var i : size_t = 0u; var cmd : char = 0 as char
    var cur = Point.zero(); var start = Point.zero(); var lastc = Point.zero(); var have = false
    while(true) {
        path_skip_space(d,&raw mut i)
        if(i >= d.size()) { break }
        if(cmds.size() >= 65536u32) { return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path has too many commands")) }
        var ch = path_char_at(d,i)
        if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')) {
            cmd = ch; i = i + 1u
            if(ch == 'Z' || ch == 'z') { cmds.push(PathCommand.Close()); cur = start; have = true; continue }
        } else if(cmd == 0 as char) {
            return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path must start with a command"))
        }
        var rel = cmd >= 'a' && cmd <= 'z'
        if(cmd == 'M' || cmd == 'm' || cmd == 'L' || cmd == 'l') {
            var xr=path_take(d,&raw mut i); if(xr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path coordinate missing"))};var Ok(x)=xr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path coordinate"))
            var yr=path_take(d,&raw mut i); if(yr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path coordinate missing"))};var Ok(y)=yr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path coordinate"))
            if(rel){x=cur.x+x;y=cur.y+y}
            if(cmd == 'M' || cmd == 'm') { cmds.push(PathCommand.MoveTo(Point.new(x,y))); start=Point.new(x,y) } else { cmds.push(PathCommand.LineTo(Point.new(x,y))) }
            cur=Point.new(x,y); have=true
            if(cmd == 'M'){cmd='L'}else if(cmd == 'm'){cmd='l'}
        } else if(cmd == 'H' || cmd == 'h') {
            var xr=path_take(d,&raw mut i);if(xr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path x missing"))};var Ok(x)=xr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path x"))
            var nx=x;if(rel){nx=cur.x+x};cmds.push(PathCommand.HorizontalTo(nx));cur=Point.new(nx,cur.y);have=true
        } else if(cmd == 'V' || cmd == 'v') {
            var yr=path_take(d,&raw mut i);if(yr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path y missing"))};var Ok(y)=yr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path y"))
            var ny=y;if(rel){ny=cur.y+y};cmds.push(PathCommand.VerticalTo(ny));cur=Point.new(cur.x,ny);have=true
        } else if(cmd == 'Q' || cmd == 'q' || cmd == 'T' || cmd == 't') {
            var c = cur
            if(cmd == 'Q' || cmd == 'q') {
                var cxr=path_take(d,&raw mut i);if(cxr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control missing"))};var Ok(cx)=cxr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control"))
                var cyr=path_take(d,&raw mut i);if(cyr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control missing"))};var Ok(cy)=cyr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control"))
                if(rel){cx=cur.x+cx;cy=cur.y+cy};c=Point.new(cx,cy)
            } else { c=Point.new(2.0f*cur.x-lastc.x,2.0f*cur.y-lastc.y) }
            var pxr=path_take(d,&raw mut i);if(pxr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point missing"))};var Ok(px)=pxr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point"))
            var pyr=path_take(d,&raw mut i);if(pyr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point missing"))};var Ok(py)=pyr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point"))
            if(rel){px=cur.x+px;py=cur.y+py};var p=Point.new(px,py)
            if(cmd == 'Q' || cmd == 'q'){cmds.push(PathCommand.QuadTo(c,p))}else{cmds.push(PathCommand.SmoothQuadTo(p))}
            lastc=c;cur=p;have=true
        } else if(cmd == 'C' || cmd == 'c' || cmd == 'S' || cmd == 's') {
            var c1=cur;var c2=cur
            if(cmd == 'C' || cmd == 'c') {
                var axr=path_take(d,&raw mut i);if(axr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control missing"))};var Ok(ax)=axr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control"))
                var ayr=path_take(d,&raw mut i);if(ayr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control missing"))};var Ok(ay)=ayr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control"))
                if(rel){ax=cur.x+ax;ay=cur.y+ay};c1=Point.new(ax,ay)
            } else { c1=Point.new(2.0f*cur.x-lastc.x,2.0f*cur.y-lastc.y) }
            var bxr=path_take(d,&raw mut i);if(bxr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control missing"))};var Ok(bx)=bxr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control"))
            var byr=path_take(d,&raw mut i);if(byr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control missing"))};var Ok(by)=byr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path control"))
            var pxr=path_take(d,&raw mut i);if(pxr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point missing"))};var Ok(px)=pxr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point"))
            var pyr=path_take(d,&raw mut i);if(pyr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point missing"))};var Ok(py)=pyr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"path point"))
            if(rel){bx=cur.x+bx;by=cur.y+by;px=cur.x+px;py=cur.y+py};c2=Point.new(bx,by);var p=Point.new(px,py)
            if(cmd == 'C' || cmd == 'c'){cmds.push(PathCommand.CubicTo(c1,c2,p))}else{cmds.push(PathCommand.SmoothCubicTo(c2,p))}
            lastc=c2;cur=p;have=true
        } else if(cmd == 'A' || cmd == 'a') {
            var rxr=path_take(d,&raw mut i);if(rxr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc radius missing"))};var Ok(rx)=rxr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc radius"))
            var ryr=path_take(d,&raw mut i);if(ryr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc radius missing"))};var Ok(ry)=ryr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc radius"))
            var ror=path_take(d,&raw mut i);if(ror is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc rotation missing"))};var Ok(rot)=ror else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc rotation"))
            var lar=path_take(d,&raw mut i);if(lar is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc flag missing"))};var Ok(large)=lar else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc flag"))
            var swr=path_take(d,&raw mut i);if(swr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc flag missing"))};var Ok(sweep)=swr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc flag"))
            if((large!=0.0f && large!=1.0f) || (sweep!=0.0f && sweep!=1.0f)){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc flags must be 0 or 1"))}
            var pxr=path_take(d,&raw mut i);if(pxr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc point missing"))};var Ok(px)=pxr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc point"))
            var pyr=path_take(d,&raw mut i);if(pyr is Result.Err){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc point missing"))};var Ok(py)=pyr else return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"arc point"))
            if(rel){px=cur.x+px;py=cur.y+py};var p=Point.new(px,py)
            cmds.push(PathCommand.ArcTo(rx,ry,rot,large==1.0f,sweep==1.0f,p));cur=p;lastc=cur;have=true
        } else {
            return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"unsupported path command"))
        }
    }
    if(!have || cmds.size()==0u){return Result.Err<vector<PathCommand>,UiError>(UiError.make(ErrorCode.InvalidArgument,"empty path"))}
    return Result.Ok<vector<PathCommand>,UiError>(cmds)
}
public func path_parse(d : string_view) : Result<Path, UiError> {
    var c=path_parse_commands(d)
    if(c is Result.Err){return Result.Err<Path,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid path data"))}
    var Ok(cmds)=c else return Result.Err<Path,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid path data"))
    var p=Path{commands:cmds,fill_rule:0u8}
    var v=path_validate(&p);if(v is Result.Err){return Result.Err<Path,UiError>(UiError.make(ErrorCode.InvalidArgument,"invalid path data"))}
    return Result.Ok<Path,UiError>(p)
}
