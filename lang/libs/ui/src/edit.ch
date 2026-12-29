// P2.4a text editing core and IME state. UTF-8 byte offsets; cluster-safe.
// Full UAX #29/word segmentation and host IME are explicit follow-ups.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

@direct_init
public struct Range { var start : u32; var end : u32 }

@direct_init
public struct ImeComposition {
    var preedit : string_view
    var caret : u32
    var anchor : u32
    var replace : Range
    var candidate : Option<Rect>
}

@direct_init
public struct TextEditState {
    var text : string_view
    var anchor : u32
    var caret : u32
    var composition : Option<ImeComposition>
    var secure : bool
}

public variant ImeTestEvent {
    Preedit(text : string_view, caret : u32, anchor : u32, replace : Range)
    Commit(text : string_view, replace : Range)
    Cancel()
}

@direct_init
public struct EditSnapshot { var text : string; var anchor : u32; var caret : u32 }

@direct_init
public struct EditModel {
    var text : string
    var anchor : u32
    var caret : u32
    var secure : bool
    var read_only : bool
    var max_len : u32
    var undo : vector<EditSnapshot>
    var redo : vector<EditSnapshot>
    var undo_bytes : u64
    var comp_active : bool
    var comp_preedit : string
    var comp_caret : u32
    var comp_anchor : u32
    var comp_replace : Range
    var comp_candidate : Option<Rect>
}

func edit_error(reason : string_view) : UiError { return UiError.make(ErrorCode.InvalidArgument, reason) }

func edit_valid_utf8(text : string_view) : bool {
    unsafe {
    var i:size_t=0u; var len=text.size()
    while(i<len) {
        var b0=text.data()[i] as u8
        if(b0<0x80u8){i=i+1u;continue}
        var need:size_t=0u
        if(b0>=0xC2u8 && b0<=0xDFu8){need=1u}
        else if(b0>=0xE0u8 && b0<=0xEFu8){need=2u}
        else if(b0>=0xF0u8 && b0<=0xF4u8){need=3u}
        else {return false}
        if(i+need>=len){return false}
        var b1=text.data()[i+1u] as u8
        if((b1&0xC0u8)!=0x80u8){return false}
        if(b0==0xE0u8 && b1<0xA0u8){return false}
        if(b0==0xEDu8 && b1>=0xA0u8){return false}
        if(b0==0xF0u8 && b1<0x90u8){return false}
        if(b0==0xF4u8 && b1>=0x90u8){return false}
        var k:size_t=2u
        while(k<=need){if(((text.data()[i+k] as u8)&0xC0u8)!=0x80u8){return false};k=k+1u}
        i=i+need+1u
    }
    return true
    }
}

func edit_normalize_crlf(text : string_view) : string {
    var out=string()
    var i:size_t=0u
    while(i<text.size()) {
        var b=unsafe(text.data()[i])
        if(b==13u8) {
            out.append('\n')
            if(i+1u<text.size() && unsafe(text.data()[i+1u])==10u8){i=i+2u}else{i=i+1u}
        } else { out.append(b as char); i=i+1u }
    }
    return out
}

func edit_cluster_end(data : *char, len : size_t, pos : size_t) : size_t {
    unsafe {
        if(pos>=len){return pos}
        var u=text_utf8_next(data,len,pos); var e=pos+u.step
        while(e<len) {
            var n=text_utf8_next(data,len,e)
            if(n.step==0u){break}
            if(ui_internal::text_combining(n.cp) || n.cp==0x200Du32) {
                e=e+n.step
                if(n.cp==0x200Du32 && e<len) { var z=text_utf8_next(data,len,e); e=e+z.step }
            } else { break }
        }
        return e
    }
}
func edit_cluster_start(data : *char, len : size_t, pos : size_t) : size_t {
    if(pos==0u || pos>len){return 0u}
    var p:size_t=0u; var last:size_t=0u
    while(p<pos) { last=p; p=edit_cluster_end(data,len,p) }
    return last
}
func edit_prev_cluster(m : &EditModel, pos : u32) : u32 { return edit_cluster_start(m.text.data(),m.text.size(),pos as size_t) as u32 }
func edit_next_cluster(m : &EditModel, pos : u32) : u32 {
    var e=edit_cluster_end(m.text.data(),m.text.size(),pos as size_t)
    if(e==pos as size_t && e<m.text.size()){e=e+1u}
    return e as u32
}
func edit_is_word(cp : u32) : bool {
    if(cp==0x20u32||cp==0x09u32||cp==0x0Au32||cp==0x0Du32){return false}
    if(cp<0x80u32) {
        if(cp>=0x30u32&&cp<=0x39u32){return true}
        if(cp>=0x41u32&&cp<=0x5Au32){return true}
        if(cp>=0x61u32&&cp<=0x7Au32){return true}
        if(cp==0x5Fu32){return true}
        return false
    }
    return true
}
func edit_cp_at(m : &EditModel, pos : u32) : u32 {
    var u=text_utf8_next(m.text.data(),m.text.size(),pos as size_t)
    return u.cp
}
func edit_prev_word(m : &EditModel, pos : u32) : u32 {
    var p=pos
    while(p>0u) { var q=edit_prev_cluster(m,p); if(edit_is_word(edit_cp_at(m,q))){break}; p=q }
    while(p>0u) { var q=edit_prev_cluster(m,p); if(!edit_is_word(edit_cp_at(m,q))){break}; p=q }
    return p
}
func edit_next_word(m : &EditModel, pos : u32) : u32 {
    var p=pos; var len=m.text.size() as u32
    while(p<len) { var c=edit_cp_at(m,p); if(edit_is_word(c)){break}; p=edit_next_cluster(m,p) }
    while(p<len) { var c=edit_cp_at(m,p); if(!edit_is_word(c)){break}; p=edit_next_cluster(m,p) }
    while(p<len) { var c=edit_cp_at(m,p); if(edit_is_word(c)){break}; p=edit_next_cluster(m,p) }
    return p
}
func edit_line_start(m : &EditModel, pos : u32) : u32 {
    var p=pos
    while(p>0u) { var q=edit_prev_cluster(m,p); if(edit_cp_at(m,q)==0x0Au32){return p}; p=q }
    return 0u
}
func edit_line_end(m : &EditModel, pos : u32) : u32 {
    var p=pos; var len=m.text.size() as u32
    while(p<len) { if(edit_cp_at(m,p)==0x0Au32){return p}; p=edit_next_cluster(m,p) }
    return len
}
func edit_invalidate_redo(m : &mut EditModel) { m.redo.release(); m.redo=vector<EditSnapshot>() }
func edit_push_undo(m : &mut EditModel) {
    var snap=EditSnapshot{text:m.text.copy(),anchor:m.anchor,caret:m.caret}
    m.undo.push(snap); m.undo_bytes=m.undo_bytes+snap.text.size() as u64+8u64
    while(m.undo.size()>64u || (m.undo_bytes>1048576u64 && m.undo.size()>1u)) {
        var old=unsafe(m.undo.get_ptr(0)); var osz=unsafe(old.text.size()); m.undo_bytes=m.undo_bytes-osz as u64-8u64; m.undo.remove(0u)
    }
    m.redo.release(); m.redo=vector<EditSnapshot>()
}
func edit_clamp_pos(m : &EditModel, p : u32) : u32 {
    var len=m.text.size() as u32; if(p>len){p=len}
    var s=edit_cluster_start(m.text.data(),m.text.size(),p as size_t) as u32
    var e=edit_next_cluster(m,s); if(p>s && p<e){return s}
    return p
}
func edit_set_range(m : &mut EditModel, a : u32, b : u32) {
    var aa=edit_clamp_pos(m,a); var bb=edit_clamp_pos(m,b)
    if(aa>bb){var t=aa;aa=bb;bb=t}
    m.anchor=aa; m.caret=bb
}
func edit_restore(m : &mut EditModel, snap : *EditSnapshot) {
    unsafe {
        m.text=snap.text.copy(); m.anchor=snap.anchor; m.caret=snap.caret; m.comp_active=false; m.comp_preedit.clear()
    }
}
public func edit_empty_model() : EditModel {
    return EditModel{text:string(),anchor:0u32,caret:0u32,secure:false,read_only:false,max_len:0u32,
        undo:vector<EditSnapshot>(),redo:vector<EditSnapshot>(),undo_bytes:0u64,
        comp_active:false,comp_preedit:string(),comp_caret:0u32,comp_anchor:0u32,
        comp_replace:Range{start:0u32,end:0u32},comp_candidate:Option.None<Rect>()}
}

public func edit_new(text : string_view) : Result<EditModel,UiError> {
    if(!edit_valid_utf8(text)){return Result.Err<EditModel,UiError>(edit_error("invalid UTF-8"))}
    var norm=edit_normalize_crlf(text)
    var m=EditModel{text:norm,anchor:0u32,caret:0u32,secure:false,read_only:false,max_len:0u32,
        undo:vector<EditSnapshot>(),redo:vector<EditSnapshot>(),undo_bytes:0u64,
        comp_active:false,comp_preedit:string(),comp_caret:0u32,comp_anchor:0u32,
        comp_replace:Range{start:0u32,end:0u32},comp_candidate:Option.None<Rect>()}
    m.caret=norm.size() as u32; m.anchor=m.caret
    return Result.Ok<EditModel,UiError>(m)
}
// Clip to the largest cluster boundary at or below `limit`. Byte slicing alone
// can split a UTF-8 sequence (and a grapheme cluster), which would leave the
// edit model holding invalid text after a max_len insert.
func edit_clip_clusters(text : string_view, limit : size_t) : string {
    var out=string()
    var pos:size_t=0u
    while(pos<text.size()) {
        var next=edit_cluster_end(text.data(),text.size(),pos)
        if(next<=pos || next>limit) { break }
        var k:size_t=pos
        while(k<next) { out.append(unsafe(text.data()[k])); k=k+1u }
        pos=next
    }
    return out
}
public func edit_set_text(m : &mut EditModel, text : string_view) : Result<Unit,UiError> {
    if(m.read_only){return Result.Err<Unit,UiError>(edit_error("read-only"))}
    if(!edit_valid_utf8(text)){return Result.Err<Unit,UiError>(edit_error("invalid UTF-8"))}
    edit_push_undo(m)
    var norm=edit_normalize_crlf(text)
    if(m.max_len>0u32 && norm.size()>m.max_len as size_t) {
        var clipped=edit_clip_clusters(norm.to_view(),m.max_len as size_t)
        norm=clipped
    }
    m.text=norm; m.caret=m.text.size() as u32; m.anchor=m.caret; m.comp_active=false
    return Result.Ok<Unit,UiError>(Unit{})
}
public func edit_set_selection(m : &mut EditModel, anchor : u32, caret : u32) { edit_set_range(m,anchor,caret) }
public func edit_select_all(m : &mut EditModel) { m.anchor=0u32; m.caret=m.text.size() as u32 }
public func edit_select_word(m : &mut EditModel) {
    var p=edit_clamp_pos(m,m.caret); var s=p; var e=p
    while(s>0u) { var q=edit_prev_cluster(m,s); if(!edit_is_word(edit_cp_at(m,q))){break}; s=q }
    while(e<m.text.size() as u32) { if(!edit_is_word(edit_cp_at(m,e))){break}; e=edit_next_cluster(m,e) }
    m.anchor=s; m.caret=e
}
public func edit_select_line(m : &mut EditModel) {
    var s=edit_line_start(m,m.caret); var e=edit_line_end(m,m.caret); m.anchor=s; m.caret=e
}
func edit_replace(m : &mut EditModel, start : u32, end : u32, insert : string_view) : Result<Unit,UiError> {
    if(m.read_only){return Result.Err<Unit,UiError>(edit_error("read-only"))}
    if(!edit_valid_utf8(insert)){return Result.Err<Unit,UiError>(edit_error("invalid UTF-8"))}
    var a=edit_clamp_pos(m,start); var b=edit_clamp_pos(m,end); if(a>b){var t=a;a=b;b=t}
    edit_push_undo(m)
    var n=edit_normalize_crlf(insert)
    var candidate=(m.text.size() as i64 - (b-a) as i64 + n.size() as i64)
    if(m.max_len>0u32 && candidate>m.max_len as i64) {
        var room=m.max_len as i64 - (m.text.size() as i64 - (b-a) as i64)
        if(room<0){room=0}
        var clipped=edit_clip_clusters(n.to_view(),room as size_t)
        n=clipped
    }
    var out=string(); var i:size_t=0u
    while(i<a as size_t){out.append(unsafe(m.text.data()[i]));i=i+1u}
    out.append_view(&n.to_view())
    i=b as size_t
    while(i<m.text.size()){out.append(unsafe(m.text.data()[i]));i=i+1u}
    m.text=out; m.caret=a+n.size() as u32; m.anchor=m.caret; m.comp_active=false
    return Result.Ok<Unit,UiError>(Unit{})
}
public func edit_insert(m : &mut EditModel, text : string_view) : Result<Unit,UiError> {
    return edit_replace(m,m.anchor,m.caret,text)
}
public func edit_backspace(m : &mut EditModel) : Result<Unit,UiError> {
    if(m.read_only){return Result.Err<Unit,UiError>(edit_error("read-only"))}
    if(m.anchor!=m.caret){return edit_replace(m,m.anchor,m.caret,"")}
    if(m.caret==0u32){return Result.Ok<Unit,UiError>(Unit{})}
    var p=edit_prev_cluster(m,m.caret)
    return edit_replace(m,p,m.caret,"")
}
public func edit_delete(m : &mut EditModel) : Result<Unit,UiError> {
    if(m.read_only){return Result.Err<Unit,UiError>(edit_error("read-only"))}
    if(m.anchor!=m.caret){return edit_replace(m,m.anchor,m.caret,"")}
    if(m.caret>=m.text.size() as u32){return Result.Ok<Unit,UiError>(Unit{})}
    var n=edit_next_cluster(m,m.caret)
    return edit_replace(m,m.caret,n,"")
}
public func edit_move(m : &mut EditModel, code : KeyCode, shift : bool, ctrl : bool) {
    var p=m.caret
    switch(code) {
        KeyCode.Left => { if(ctrl){p=edit_prev_word(m,p)}else{p=edit_prev_cluster(m,p)} }
        KeyCode.Right => { if(ctrl){p=edit_next_word(m,p)}else{p=edit_next_cluster(m,p)} }
        KeyCode.Home => { p=edit_line_start(m,p) }
        KeyCode.End => { p=edit_line_end(m,p) }
        KeyCode.Up => { var s=edit_line_start(m,p); if(s>0u){p=edit_prev_cluster(m,s)} }
        KeyCode.Down => { p=edit_line_end(m,p); if(p<m.text.size() as u32){p=edit_next_cluster(m,p)} }
        KeyCode.PageUp => { p=0u32 }
        KeyCode.PageDown => { p=m.text.size() as u32 }
        default => { }
    }
    if(shift){m.caret=p} else {m.anchor=p;m.caret=p}
}
public func edit_undo(m : &mut EditModel) : bool {
    if(m.undo.size()==0u){return false}
    var cur=EditSnapshot{text:m.text.copy(),anchor:m.anchor,caret:m.caret}
    m.redo.push(cur)
    var snap=m.undo.get_ptr(m.undo.size()-1u)
    m.undo_bytes=m.undo_bytes-unsafe(snap.text.size()) as u64-8u64
    edit_restore(m,snap); m.undo.remove_last(); return true
}
public func edit_redo(m : &mut EditModel) : bool {
    if(m.redo.size()==0u){return false}
    var cur=EditSnapshot{text:m.text.copy(),anchor:m.anchor,caret:m.caret}
    m.undo.push(cur)
    var snap=m.redo.get_ptr(m.redo.size()-1u)
    edit_restore(m,snap); m.redo.remove_last(); return true
}
public func edit_snapshot(m : &EditModel) : TextEditState {
    var v=m.text.to_view()
    if(m.secure){v=string_view("••••")}
    var comp=Option.None<ImeComposition>()
    if(m.comp_active && !m.secure){comp=Option.Some<ImeComposition>(ImeComposition{preedit:m.comp_preedit.to_view(),caret:m.comp_caret,anchor:m.comp_anchor,replace:m.comp_replace,candidate:m.comp_candidate})}
    return TextEditState{text:v,anchor:m.anchor,caret:m.caret,composition:comp,secure:m.secure}
}
public func edit_raw_text(m : &EditModel) : string_view { return m.text.to_view() }

func edit_line_x(shape : &TextShapeResult, line : &TextRunLine, byte : u32) : float {
    unsafe {
    var x=0.0f; var i=line.start
    while(i<line.start+line.count && i<shape.glyphs.size() as u32) {
        var g=shape.glyphs.get_ptr(i as size_t)[0]
        if(g.cluster>=byte){return x}
        x=x+(g.advance_q as float)/64.0f
        i=i+1u32
    }
    return x
    }
}
public func edit_visual_hit(text : string_view, shape : &TextShapeResult, x : float) : u32 {
    unsafe {
    var acc=0.0f; var i:size_t=0u
    while(i<shape.glyphs.size()) {
        var g=shape.glyphs.get_ptr(i)[0]; var w=(g.advance_q as float)/64.0f
        if(x<acc+w){return g.cluster}
        acc=acc+w; i=i+1u
    }
    return text.size() as u32
    }
}

// Visual caret target used by both the caret paint and the horizontal scroll:
// the visual glyph index the caret sits before (RTL-aware).
func edit_caret_target(bidi : &BidiResult, text : string_view, caret : u32) : i32 {
    var target : i32 = caret as i32
    if(bidi.available){
        var cp=bidi_codepoint_index(text,caret)
        if(cp >= bidi.logical_to_visual.size() as i32) {
            // Caret after the final logical codepoint: LTR base places it
            // after the last visual glyph; RTL base places it before the
            // first visual glyph.
            target = bidi.logical_to_visual.size() as i32
            if(bidi.base_rtl) { target = 0i32 }
        } else {
            target=bidi_visual_for_logical(bidi,cp)
        }
    }
    return target
}
func edit_line_caret_x(shape : &TextShapeResult, start : u32, count : u32, target : i32,
                       bidi : &BidiResult, text : string_view) : float {
    unsafe {
        var x=0.0f; var i=start
        while(i<start+count && i<shape.glyphs.size() as u32) {
            var g=shape.glyphs.get_ptr(i as size_t)[0]
            var cp=bidi_codepoint_index(text,g.cluster)
            var visual:i32=0i32
            if(bidi.available){visual=bidi_visual_for_logical(bidi,cp)}
            if(target>=0 && visual>=target){return x}
            x=x+(g.advance_q as float)/64.0f
            i=i+1u32
        }
        return x
    }
}
func edit_line_width(shape : &TextShapeResult, start : u32, count : u32) : float {
    unsafe {
        var x=0.0f; var i=start
        while(i<start+count && i<shape.glyphs.size() as u32) {
            var g=shape.glyphs.get_ptr(i as size_t)[0]
            x=x+(g.advance_q as float)/64.0f
            i=i+1u32
        }
        return x
    }
}

// Paint scope for the active edit: the nearest clipping ancestor (the field
// content box installed by ui_kit) in device space, plus whether the field is
// single-line. Single-line fields scroll horizontally; multiline fields keep
// their wrapped layout.
@direct_init
struct EditPaintScope { var clip : Rect; var has_clip : bool; var single_line : bool }

func edit_ancestor_role(b : &ViewBuilder, n : *mut ui_internal::LayoutNode) : Role {
    unsafe {
        if((n.id.index() as size_t) < b.node_count_value + 1u32) {
            var vn = b.node_base + (n.id.index() - 1u32)
            if(vn.meta_index != VIEW_NONE && (vn.meta_index as size_t) < b.metas.size()) {
                var m = b.metas.get_ptr(vn.meta_index as size_t)
                if(m.has_semantics) { return m.semantics.role }
            }
        }
    }
    return Role.Unknown
}

func edit_paint_scope(b : &ViewBuilder, layout : &ui_internal::LayoutState, node_index : u32, theme : &Theme) : EditPaintScope {
    unsafe {
        var clip = layout.result.nodes.get_ptr(node_index as size_t).rect
        var have_clip = false
        var single_line = false
        var idx = layout.result.nodes.get_ptr(node_index as size_t).parent
        while(idx != 0u32 && idx < layout.result.nodes.size() as u32) {
            var a = layout.result.nodes.get_ptr(idx as size_t)
            var ars = ui_internal::style_resolve(Style{ id : a.style_id }, theme)
            if(ars.clip || ars.overflow == Overflow.Clip) {
                var atr = ui_internal::display_world_transform(b, layout, idx)
                var ar = ui_internal::display_transform_rect(atr, a.rect)
                if(!have_clip) { clip = ar; have_clip = true }
                else { clip = ui_internal::display_rect_intersect(clip, ar, true) }
            }
            var role = edit_ancestor_role(b, a)
            if(role == Role.MultilineTextField) { single_line = false }
            else if(role == Role.TextField || role == Role.SearchBox || role == Role.Spinbutton || role == Role.Combobox) { single_line = true }
            idx = a.parent
        }
        return EditPaintScope { clip : clip, has_clip : have_clip, single_line : single_line }
    }
}

@retained
public func edit_caret_visible(now_ms : double, reduced_motion : bool) : bool {
    if(reduced_motion){return true}
    var phase=now_ms
    while(phase>=1000.0){phase=phase-1000.0}
    while(phase<0.0){phase=phase+1000.0}
    return phase < 500.0
}
@retained
public unsafe func display_edit_overlay(state : *mut ui_internal::DisplayState, b : &ViewBuilder, layout : &ui_internal::LayoutState,
                                 textctx : &TextContext, theme : &Theme, key : Key, edit : &EditModel,
                                 caret_visible : bool) {
    unsafe {
    var node : *mut ui_internal::LayoutNode = null
    var node_index : u32 = 0u32
    var i:size_t=0u
    while(i<layout.result.nodes.size()) {
        var n=layout.result.nodes.get_ptr(i)
        if((n.kind==ui_internal::ViewKind.Text || n.kind==ui_internal::ViewKind.RichText) && n.key.equals_key(key)) { node=n; node_index=i as u32; break }
        i=i+1u
    }
    if(node==null || state==null){return}
    var n=node
    var edit_tr=ui_internal::display_world_transform(b,layout,node_index)
    var rs=ui_internal::style_resolve(Style{id:n.style_id},theme)
    var style=rs.text
    var tok=TextConstraints{max_width:0.0f,max_lines:rs.max_lines,wrap:rs.wrap,overflow:rs.text_overflow,tab_size:style.tab_size,direction:rs.direction}
    if(rs.wrap!=WrapMode.NoWrap && n.rect.w>0.0f){tok.max_width=n.rect.w}
    var shape : TextShapeResult
    var sr=shaper_shape(textctx,n.text,style,tok,0u32)
    if(sr is Result.Ok){var Ok(v)=sr else return; shape=v}
    else { shape=ui_internal::text_shape_run(textctx,n.text,style,tok) }
    var bidi=bidi_reorder(n.text,false)
    var box=style.size*1.25f
    var sel_color=theme.color(ColorToken.Selection)
    var sel=Range{start:edit.anchor,end:edit.caret}; if(sel.start>sel.end){var t=sel.start;sel.start=sel.end;sel.end=t}
    var scope=edit_paint_scope(b,layout,node_index,theme)
    var rotated=absf32(edit_tr.m[1])>0.0001f || absf32(edit_tr.m[2])>0.0001f
    var scroll_x=0.0f
    if(scope.has_clip && scope.single_line && !rotated && shape.lines.size()>0u && n.rect.w>0.0f) {
        var line0=shape.lines.get_ptr(0u)[0]
        var target=edit_caret_target(&bidi,n.text,edit.caret)
        var caret_px=edit_line_caret_x(&shape,line0.start,line0.count,target,&bidi,n.text)
        var width=n.rect.w
        var margin=2.0f
        if(margin>width*0.5f){margin=width*0.5f}
        var line_w=edit_line_width(&shape,line0.start,line0.count)
        var max_scroll=line_w-width+margin
        if(max_scroll<0.0f){max_scroll=0.0f}
        if(caret_px>width-margin){scroll_x=caret_px-(width-margin)}
        if(caret_px-scroll_x<margin){scroll_x=caret_px-margin}
        if(scroll_x<0.0f){scroll_x=0.0f}
        if(scroll_x>max_scroll){scroll_x=max_scroll}
    }
    // Clip (and horizontally scroll) the glyphs painted by the normal text run
    // so the value can never paint outside the field.
    var scale=edit_tr.m[0]; if(scale<0.0f){scale=0.0f-scale}
    var scroll_dev=scroll_x*scale
    var rec : *mut ui_internal::TextPaintRecord = null
    var ri:size_t=0u
    while(ri<state.text_paint.size()) {
        var rp=state.text_paint.get_ptr(ri)
        if(rp.key.equals_key(key)) { rec=rp; break }
        ri=ri+1u
    }
    if(rec!=null && rec.cmd_index<state.list.commands.size() as u32 && scope.has_clip) {
        var tc=state.list.commands.get_ptr(rec.cmd_index as size_t)
        var dev_clip=scope.clip
        if(tc.has_clip){dev_clip=ui_internal::display_rect_intersect(tc.clip,scope.clip,true)}
        tc.clip=dev_clip; tc.has_clip=true
        if(scroll_dev>0.0f) {
            tc.rect.x=tc.rect.x-scroll_dev
            tc.p0.x=tc.p0.x-scroll_dev; tc.p1.x=tc.p1.x-scroll_dev
            var gi=rec.glyph_start; var ge=gi+rec.glyph_count
            while(gi<ge && gi<state.list.glyphs.size() as u32) {
                var q=state.list.glyphs.get_ptr(gi as size_t)
                q.x=q.x-scroll_dev
                gi=gi+1u32
            }
        }
    }
    var cmd_clip=ui_internal::display_space_clip(edit_tr,scope.clip)
    var li:size_t=0u
    while(li<shape.lines.size()) {
        var line=shape.lines.get_ptr(li)[0]
        var line_top=n.rect.y + line.baseline - shape.metrics.first_baseline
        var x=0.0f; var gi=line.start
        var caret_x=-1.0f
        var caret_target=edit_caret_target(&bidi,n.text,edit.caret)
        while(gi<line.start+line.count && gi<shape.glyphs.size() as u32) {
            var g=shape.glyphs.get_ptr(gi)[0]
            var cp=bidi_codepoint_index(n.text,g.cluster)
            var visual:i32=0i32
            if(bidi.available){visual=bidi_visual_for_logical(&bidi,cp)}
            var w=(g.advance_q as float)/64.0f
            if(caret_target>=0 && visual>=caret_target && caret_x<0.0f){caret_x=x}
            var in_sel=false
            if(g.cluster>=sel.start && g.cluster<sel.end){in_sel=true}
            if(in_sel) {
                var rr=Rect.new(n.rect.x+x-scroll_x,line_top,w,box)
                var c=ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Rect)
                c.rect=rr;c.color=Color{r:sel_color.r,g:sel_color.g,b:sel_color.b,a:96u8};c.opacity=1.0f
                c.transform=edit_tr
                if(scope.has_clip){c.clip=cmd_clip;c.has_clip=true}
                ui_internal::display_emit(&raw mut state.list,c)
            }
            if(edit.comp_active) {
                var r0=edit.comp_replace.start; var r1=edit.comp_replace.end
                if(g.cluster>=r0 && g.cluster<r1) {
                    var ur=Rect.new(n.rect.x+x-scroll_x,n.rect.y+line.baseline+2.0f,w,1.5f)
                    var uc=ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Rect)
                    uc.rect=ur;uc.color=theme.color(ColorToken.Primary);uc.opacity=1.0f
                    uc.transform=edit_tr
                    if(scope.has_clip){uc.clip=cmd_clip;uc.has_clip=true}
                    ui_internal::display_emit(&raw mut state.list,uc)
                }
            }
            x=x+w; gi=gi+1u
        }
        if(caret_target>=0 && caret_x<0.0f){caret_x=x}
        if(caret_x>=0.0f && caret_visible) {
            var cc=theme.color(ColorToken.FocusRing)
            var cr=Rect.new(n.rect.x+caret_x-scroll_x,line_top,1.5f,box)
            var cmd=ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Rect)
            cmd.rect=cr;cmd.color=cc;cmd.opacity=1.0f;cmd.transform=edit_tr
            if(scope.has_clip){cmd.clip=cmd_clip;cmd.has_clip=true}
            ui_internal::display_emit(&raw mut state.list,cmd)
        }
        li=li+1u
    }
    if(edit.comp_active) {
        var co=edit.comp_candidate
        if(co is Option.Some) {
            var Some(cr0)=co else return
            var cc=theme.color(ColorToken.Primary)
            var edges:[4]Rect=[Rect.new(cr0.x,cr0.y,cr0.w,1.0f),Rect.new(cr0.x,cr0.y2()-1.0f,cr0.w,1.0f),Rect.new(cr0.x,cr0.y,1.0f,cr0.h),Rect.new(cr0.x2()-1.0f,cr0.y,1.0f,cr0.h)]
            var ei:size_t=0u
            while(ei<4u){var ec=ui_internal::display_empty_command(ui_internal::DisplayCommandKind.Rect);ec.rect=edges[ei];ec.color=cc;ec.opacity=1.0f;ec.transform=edit_tr;ec.has_clip=false;ui_internal::display_emit(&raw mut state.list,ec);ei=ei+1u}
        }
    }
    shape.close()
    }
}

public func edit_ime_preedit(m : &mut EditModel, text : string_view, caret : u32, anchor : u32, replace : Range) : Result<Unit,UiError> {
    if(m.read_only){return Result.Err<Unit,UiError>(edit_error("read-only"))}
    if(!edit_valid_utf8(text)){return Result.Err<Unit,UiError>(edit_error("invalid UTF-8"))}
    if(replace.start>replace.end || replace.end>m.text.size() as u32){return Result.Err<Unit,UiError>(edit_error("invalid IME range"))}
    var norm=edit_normalize_crlf(text)
    if(caret>norm.size() as u32 || anchor>norm.size() as u32){return Result.Err<Unit,UiError>(edit_error("invalid IME selection"))}
    m.comp_active=true; m.comp_preedit=norm; m.comp_caret=caret; m.comp_anchor=anchor
    m.comp_replace=replace; m.comp_candidate=Option.None<Rect>()
    return Result.Ok<Unit,UiError>(Unit{})
}
public func edit_ime_candidate(m : &mut EditModel, r : Rect) { if(m.comp_active){m.comp_candidate=Option.Some<Rect>(r)} }
public func edit_ime_commit(m : &mut EditModel, text : string_view) : Result<Unit,UiError> {
    if(!m.comp_active){return Result.Err<Unit,UiError>(edit_error("stale IME composition"))}
    var r=m.comp_replace; m.comp_active=false
    var res=edit_replace(m,r.start,r.end,text); m.comp_preedit.clear(); return res
}
public func edit_ime_cancel(m : &mut EditModel) { m.comp_active=false; m.comp_preedit.clear(); m.comp_candidate=Option.None<Rect>() }
public func edit_ime_apply(m : &mut EditModel, ev : ImeTestEvent) : Result<Unit,UiError> {
    switch(ev) {
        Preedit(text,caret,anchor,replace) => { return edit_ime_preedit(m,text,caret,anchor,replace) }
        Commit(text,replace) => {
            if(m.comp_active){var r=m.comp_replace; var res=edit_ime_commit(m,text); return res}
            return edit_replace(m,replace.start,replace.end,text)
        }
        Cancel() => { edit_ime_cancel(m); return Result.Ok<Unit,UiError>(Unit{}) }
    }
    return Result.Ok<Unit,UiError>(Unit{})
}
