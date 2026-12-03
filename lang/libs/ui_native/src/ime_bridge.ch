// P3.5 GTK IMContext bridge. Manual GTK externs only; no GTK headers.
// The bridge collects preedit/commit signals and exposes safe bounded state.
// Live key filtering is intentionally not claimed unless the caller supplies a
// real GdkEventKey; the current window adapter delivers normalized key events.
using std::Option;
using std::string;
using std::string_view;

@no_init @extern public struct GtkIMContext {}
@no_init @extern public struct GdkRectangle { var x : i32; var y : i32; var width : i32; var height : i32 }

@extern public unsafe func gtk_im_multicontext_new() : *mut GtkIMContext
@extern public unsafe func gtk_im_context_set_client_window(ctx : *mut GtkIMContext, win : *mut void)
@extern public unsafe func gtk_im_context_focus_in(ctx : *mut GtkIMContext)
@extern public unsafe func gtk_im_context_focus_out(ctx : *mut GtkIMContext)
@extern public unsafe func gtk_im_context_filter_keypress(ctx : *mut GtkIMContext, ev : *mut void) : int
@extern public unsafe func gtk_im_context_get_preedit_string(ctx : *mut GtkIMContext, str : *mut *char, attrs : *mut *mut void, cursor : *mut int)
@extern public unsafe func gtk_im_context_set_cursor_location(ctx : *mut GtkIMContext, area : *mut GdkRectangle)
@extern public unsafe func gtk_im_context_reset(ctx : *mut GtkIMContext)
@extern public unsafe func g_free(ptr : *mut void)
@extern public unsafe func g_object_unref(obj : *mut void)

public struct GtkImeBridge {
    var context : *mut GtkIMContext
    var preedit_value : string
    var commit_value : string
    var has_commit_value : bool
    var active_value : bool
    var focused_value : bool
    var cursor : Rect
    var events : u32

    public func empty() : GtkImeBridge {
        return GtkImeBridge{context:null,preedit_value:string(),commit_value:string(),
            has_commit_value:false,active_value:false,focused_value:false,cursor:Rect.zero(),events:0u32}
    }
    public func new(client_window : *mut void) : GtkImeBridge {
        var b=GtkImeBridge.empty()
        unsafe {
            b.context=gtk_im_multicontext_new()
            if(b.context!=null && client_window!=null){gtk_im_context_set_client_window(b.context,client_window)}
        }
        return b
    }
    public func is_available(&self) : bool { return self.context!=null }
    public func preedit(&self) : string_view { return self.preedit_value.to_view() }
    public func has_commit(&self) : bool { return self.has_commit_value }
    public func take_commit(&mut self) : string {
        var out=self.commit_value.copy()
        self.commit_value.clear();self.has_commit_value=false
        return out
    }
    public func cursor_rect(&self) : Rect { return self.cursor }
    public func event_count(&self) : u32 { return self.events }
    public func focus_in(&mut self) {
        self.focused_value=true
        unsafe { if(self.context!=null){gtk_im_context_focus_in(self.context)} }
    }
    public func focus_out(&mut self) {
        self.focused_value=false
        unsafe { if(self.context!=null){gtk_im_context_focus_out(self.context)} }
    }
    public func set_cursor(&mut self, r : Rect) {
        self.cursor=r
        if(self.context==null){return}
        unsafe {
            var gr=GdkRectangle{x:r.x as i32,y:r.y as i32,width:r.w as i32,height:r.h as i32}
            gtk_im_context_set_cursor_location(self.context,&raw mut gr)
        }
    }
    public func filter_key(&mut self, ev : *mut void) : bool {
        if(self.context==null||ev==null){return false}
        unsafe { return gtk_im_context_filter_keypress(self.context,ev)!=0 }
    }
    public func reset(&mut self) {
        self.preedit_value.clear();self.commit_value.clear();self.has_commit_value=false;self.active_value=false
        unsafe { if(self.context!=null){gtk_im_context_reset(self.context)} }
    }
    public func on_preedit_changed(&mut self) {
        if(self.context==null){return}
        unsafe {
            var text:*char=null;var attrs:*mut void=null;var cursor:int=0
            gtk_im_context_get_preedit_string(self.context,&raw mut text,&raw mut attrs,&raw mut cursor)
            self.preedit_value.clear()
            if(text!=null){var v=string_view.make_no_len(text);self.preedit_value.append_view(&v);g_free(text as *mut void)}
            if(attrs!=null){g_free(attrs)}
            self.active_value=self.preedit_value.size()>0u
            self.events=self.events+1u32
        }
    }
    public func on_commit(&mut self, text : *char) {
        self.commit_value.clear();self.has_commit_value=false
        unsafe { if(text!=null){var v=string_view.make_no_len(text);self.commit_value.append_view(&v);self.has_commit_value=true} }
        self.active_value=false;self.preedit_value.clear();self.events=self.events+1u32
    }
    public func on_preedit_end(&mut self) {
        self.active_value=false;self.preedit_value.clear();self.events=self.events+1u32
    }
    public func close(&mut self) {
        if(self.context!=null){unsafe{g_object_unref(self.context as *mut void)};self.context=null}
        self.preedit_value.clear();self.commit_value.clear();self.has_commit_value=false;self.active_value=false
    }
}

@retained
public func gtk_ime_preedit_cb(ctx : *mut GtkIMContext, data : *mut void) : int {
    unsafe { var b=data as *mut GtkImeBridge;if(b!=null){b.on_preedit_changed()} }
    return 0
}
@retained
public func gtk_ime_commit_cb(ctx : *mut GtkIMContext, text : *char, data : *mut void) : int {
    unsafe { var b=data as *mut GtkImeBridge;if(b!=null){b.on_commit(text)} }
    return 0
}
@retained
public func gtk_ime_preedit_end_cb(ctx : *mut GtkIMContext, data : *mut void) : int {
    unsafe { var b=data as *mut GtkImeBridge;if(b!=null){b.on_preedit_end()} }
    return 0
}
