// P3.5 GTK IMContext bridge. Manual GTK externs only; no GTK headers.
// The bridge collects preedit/commit signals and exposes safe bounded state.
// The host passes a real GdkEventKey to filter_key() before normal key
// dispatch. Signals are emitted synchronously from gtk_im_context_filter_keypress
// for the GTK contexts used here, so the host drains them right after the call.
using std::Option;
using std::string;
using std::string_view;

@no_init @extern public struct GtkIMContext {}
@no_init @extern public struct GdkRectangle { var x : i32; var y : i32; var width : i32; var height : i32 }

@extern public unsafe func gtk_im_multicontext_new() : *mut GtkIMContext
@extern public unsafe func gtk_im_multicontext_get_context_id(ctx : *mut GtkIMContext) : *char
@extern public unsafe func gtk_im_context_set_use_preedit(ctx : *mut GtkIMContext, use_preedit : int)
@extern public unsafe func gtk_im_context_set_client_window(ctx : *mut GtkIMContext, win : *mut void)
@extern public unsafe func gtk_im_context_focus_in(ctx : *mut GtkIMContext)
@extern public unsafe func gtk_im_context_focus_out(ctx : *mut GtkIMContext)
@extern public unsafe func gtk_im_context_filter_keypress(ctx : *mut GtkIMContext, ev : *mut void) : int
@extern public unsafe func gtk_im_context_get_preedit_string(ctx : *mut GtkIMContext, str : *mut *char, attrs : *mut *mut void, cursor : *mut int)
@extern public unsafe func gtk_im_context_set_cursor_location(ctx : *mut GtkIMContext, area : *mut GdkRectangle)
@extern public unsafe func gtk_im_context_reset(ctx : *mut GtkIMContext)
@extern public unsafe func g_free(ptr : *mut void)
// gtk_im_context_get_preedit_string returns a PangoAttrList (a refcounted
// object), not a g_malloc allocation. Passing it to g_free corrupts the heap
// with a real system engine (ibus returns a non-null attr list); release it
// with pango_attr_list_unref instead.
@extern public unsafe func pango_attr_list_unref(list : *mut void)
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
    // Monotonic counters let the host apply a preedit exactly once even when
    // several GTK signals fire inside one filter_key() call.
    var preedit_generation_value : u32
    var preedit_cursor_value : u32
    // Incremented for every non-empty preedit-changed signal. GTK may emit
    // preedit-end/commit before the host drains; generation alone then shows an
    // empty string and under-counts a real composition.
    var preedit_events_value : u32

    public func empty() : GtkImeBridge {
        return GtkImeBridge{context:null,preedit_value:string(),commit_value:string(),
            has_commit_value:false,active_value:false,focused_value:false,cursor:Rect.zero(),events:0u32,
            preedit_generation_value:0u32,preedit_cursor_value:0u32,preedit_events_value:0u32}
    }
    public unsafe func new(client_window : *mut void) : GtkImeBridge {
        var b=GtkImeBridge.empty()
        unsafe {
            b.context=gtk_im_multicontext_new()
            if(b.context!=null){
                gtk_im_context_set_use_preedit(b.context,1)
                if(client_window!=null){gtk_im_context_set_client_window(b.context,client_window)}
            }
        }
        return b
    }
    // Connect the IMContext signals to this bridge. The bridge address must be
    // stable from this call until close(); the host embeds it in its stable
    // GtkHost and tests keep it in a local variable.
    public func connect_signals(&mut self) {
        if(self.context==null){return}
        unsafe {
            var data=(self as *mut GtkImeBridge) as *mut void
            var _p=window::g_signal_connect_data(self.context as *mut void,"preedit-changed\0" as *char,gtk_ime_preedit_cb as *mut void,data,null,0)
            var _c=window::g_signal_connect_data(self.context as *mut void,"commit\0" as *char,gtk_ime_commit_cb as *mut void,data,null,0)
            var _e=window::g_signal_connect_data(self.context as *mut void,"preedit-end\0" as *char,gtk_ime_preedit_end_cb as *mut void,data,null,0)
        }
    }
    public func is_available(&self) : bool { return self.context!=null }
    public func engine_name(&self) : string_view {
        if(self.context==null){return string_view("none")}
        unsafe {
            var id=gtk_im_multicontext_get_context_id(self.context)
            if(id==null){return string_view("none")}
            return string_view.make_no_len(id)
        }
    }
    public func preedit(&self) : string_view { return self.preedit_value.to_view() }
    public func preedit_cursor(&self) : u32 { return self.preedit_cursor_value }
    public func preedit_generation(&self) : u32 { return self.preedit_generation_value }
    public func preedit_events(&self) : u32 { return self.preedit_events_value }
    public func is_active(&self) : bool { return self.active_value }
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
    public unsafe func filter_key(&mut self, ev : *mut void) : bool {
        if(self.context==null||ev==null){return false}
        unsafe { return gtk_im_context_filter_keypress(self.context,ev)!=0 }
    }
    public func reset(&mut self) {
        self.preedit_value.clear();self.commit_value.clear();self.has_commit_value=false;self.active_value=false
        self.preedit_cursor_value=0u32;self.preedit_generation_value=self.preedit_generation_value+1u32
        self.preedit_events_value=0u32
        unsafe { if(self.context!=null){gtk_im_context_reset(self.context)} }
    }
    public func on_preedit_changed(&mut self) {
        if(self.context==null){return}
        unsafe {
            var text:*char=null;var attrs:*mut void=null;var cursor:int=0
            gtk_im_context_get_preedit_string(self.context,&raw mut text,&raw mut attrs,&raw mut cursor)
            self.preedit_value.clear()
            if(text!=null){var v=string_view.make_no_len(text);self.preedit_value.append_view(&v);g_free(text as *mut void)}
            if(attrs!=null){pango_attr_list_unref(attrs)}
            if(cursor<0){cursor=0}
            self.preedit_cursor_value=cursor as u32
            self.active_value=self.preedit_value.size()>0u
            if(self.preedit_value.size()>0u) { self.preedit_events_value=self.preedit_events_value+1u32 }
            self.preedit_generation_value=self.preedit_generation_value+1u32
            self.events=self.events+1u32
        }
    }
    public unsafe func on_commit(&mut self, text : *char) {
        self.commit_value.clear();self.has_commit_value=false
        unsafe { if(text!=null){var v=string_view.make_no_len(text);self.commit_value.append_view(&v);self.has_commit_value=true} }
        self.active_value=false;self.preedit_value.clear();self.preedit_cursor_value=0u32
        self.events=self.events+1u32
    }
    public func on_preedit_end(&mut self) {
        self.active_value=false;self.preedit_value.clear();self.preedit_cursor_value=0u32
        self.preedit_generation_value=self.preedit_generation_value+1u32
        self.events=self.events+1u32
    }
    public func close(&mut self) {
        if(self.context!=null){unsafe{g_object_unref(self.context as *mut void)};self.context=null}
        self.preedit_value.clear();self.commit_value.clear();self.has_commit_value=false;self.active_value=false
        self.preedit_cursor_value=0u32;self.preedit_events_value=0u32
    }
}

@retained
public unsafe func gtk_ime_preedit_cb(ctx : *mut GtkIMContext, data : *mut void) : int {
    unsafe { var b=data as *mut GtkImeBridge;if(b!=null){b.on_preedit_changed()} }
    return 0
}
@retained
public unsafe func gtk_ime_commit_cb(ctx : *mut GtkIMContext, text : *char, data : *mut void) : int {
    unsafe { var b=data as *mut GtkImeBridge;if(b!=null){b.on_commit(text)} }
    return 0
}
@retained
public unsafe func gtk_ime_preedit_end_cb(ctx : *mut GtkIMContext, data : *mut void) : int {
    unsafe { var b=data as *mut GtkImeBridge;if(b!=null){b.on_preedit_end()} }
    return 0
}
