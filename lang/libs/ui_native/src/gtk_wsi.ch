// P3.11c native GTK/GDK window handles for real Vulkan WSI.
//
// The GPU library must never invent a display or surface. This helper reads the
// handles GDK already owns for a realized/mapped GtkWidget:
//
//   * Wayland: gdk_wayland_display_get_wl_display() + gdk_wayland_window_get_wl_surface()
//   * X11:     gdk_x11_display_get_xdisplay()      + gdk_x11_window_get_xid()
//
// It also exposes the mapped/realized state and the physical GdkWindow size so a
// caller can build a swapchain at the actual window extent. The handles are
// borrowed for the lifetime of the GdkWindow; the caller must not destroy them.

public namespace ui_native {

public enum GtkNativeBackend { None, Wayland, X11 }

@direct_init
public struct GtkNativeHandles {
    var backend : GtkNativeBackend
    var wl_display : u64
    var wl_surface : u64
    var x11_display : u64
    var x11_window : u64
    var width : u32
    var height : u32
    var mapped : bool
    var realized : bool
    var scale : u32

    @make
    public func empty() : GtkNativeHandles {
        return GtkNativeHandles {
            backend : GtkNativeBackend.None, wl_display : 0u64, wl_surface : 0u64,
            x11_display : 0u64, x11_window : 0u64, width : 0u32, height : 0u32,
            mapped : false, realized : false, scale : 1u32
        }
    }
    public func ok(&self) : bool { return self.backend != GtkNativeBackend.None }
}

@extern public unsafe func gdk_wayland_display_get_wl_display(display : *mut window::GdkDisplay) : *mut void
@extern public unsafe func gdk_wayland_window_get_wl_surface(window_ : *mut window::GdkWindow) : *mut void
@extern public unsafe func gdk_x11_display_get_xdisplay(display : *mut window::GdkDisplay) : *mut void
@extern public unsafe func gdk_x11_window_get_xid(window_ : *mut window::GdkWindow) : u64
@extern public unsafe func gdk_window_get_width(window_ : *mut window::GdkWindow) : int
@extern public unsafe func gdk_window_get_height(window_ : *mut window::GdkWindow) : int
@extern public unsafe func gdk_window_set_opaque_region(window_ : *mut window::GdkWindow, region : *mut void)
@extern public unsafe func gdk_display_flush(display : *mut window::GdkDisplay) : int
@extern public unsafe func gtk_widget_get_realized(widget : *mut GtkWidget) : int
@extern public unsafe func gtk_widget_get_scale_factor(widget : *mut GtkWidget) : int
@extern public unsafe func cairo_region_create() : *mut void
@extern public unsafe func cairo_region_destroy(region : *mut void)

func gtk_env_equals(name : *char, value : *char) : bool {
    unsafe {
        var p = getenv(name)
        if(p == null) { return false }
        var i = 0
        while(p[i] != 0 as char && value[i] != 0 as char) {
            if(p[i] != value[i]) { return false }
            i = i + 1
        }
        return p[i] == 0 as char && value[i] == 0 as char
    }
}

// Read the native handles owned by a live GTK toplevel widget. Returns empty
// handles (backend None) when the widget is not realized or the display has no
// matching backend.
public unsafe func gtk_native_window_handles(widget : *mut void) : GtkNativeHandles {
    var h = GtkNativeHandles.empty()
    if(widget == null) { return h }
    unsafe {
        var gw = window::gtk_widget_get_window(widget as *mut GtkWidget)
        if(gw == null) { return h }
        var display = window::gdk_display_get_default()
        if(display == null) { return h }
        h.realized = gtk_widget_get_realized(widget as *mut GtkWidget) != 0
        h.mapped = gtk_widget_get_mapped(widget as *mut GtkWidget) != 0
        var w = gdk_window_get_width(gw)
        var ht = gdk_window_get_height(gw)
        if(w > 0 && ht > 0) {
            h.width = w as u32
            h.height = ht as u32
        }
        var scale = gtk_widget_get_scale_factor(widget as *mut GtkWidget)
        if(scale > 0) { h.scale = scale as u32 }

        // Honour an explicit GDK_BACKEND selection first so we never call the
        // other backend's getter (which would emit a GLib critical warning).
        var force_x11 = gtk_env_equals("GDK_BACKEND\0" as *char, "x11\0" as *char)
        var force_wayland = gtk_env_equals("GDK_BACKEND\0" as *char, "wayland\0" as *char)
        if(!force_x11) {
            var d = gdk_wayland_display_get_wl_display(display)
            var s = gdk_wayland_window_get_wl_surface(gw)
            if(d != null && s != null) {
                h.backend = GtkNativeBackend.Wayland
                h.wl_display = d as u64
                h.wl_surface = s as u64
                return h
            }
        }
        if(!force_wayland) {
            var d = gdk_x11_display_get_xdisplay(display)
            var xid = gdk_x11_window_get_xid(gw)
            if(d != null && xid != 0u64) {
                h.backend = GtkNativeBackend.X11
                h.x11_display = d as u64
                h.x11_window = xid
                return h
            }
        }
    }
    return h
}

// Pump pending GTK events for up to `wait_ms` (real time). Returns the number of
// iterations dispatched. Used to let a shown window realize/map before WSI.
public func gtk_native_pump(wait_ms : u32) : u32 {
    var iterations = 0u32
    var waited = 0u32
    while(true) {
        while(unsafe(window::gtk_events_pending()) != 0) {
            unsafe { window::gtk_main_iteration() }
            iterations = iterations + 1u32
            if(iterations > 100000u32) { break }
        }
        var display = unsafe(window::gdk_display_get_default())
        if(display != null) { unsafe { gdk_display_flush(display) } }
        if(waited >= wait_ms) { break }
        std::concurrent.sleep_ms(2u)
        waited = waited + 2u32
    }
    return iterations
}

// Pump until the toplevel is realized, mapped and has native handles, or the
// timeout expires. Returns the last handles read.
public unsafe func gtk_native_wait_mapped(widget : *mut void, timeout_ms : u32) : GtkNativeHandles {
    var h = unsafe(gtk_native_window_handles(widget))
    var waited = 0u32
    while(waited < timeout_ms) {
        if(h.realized && h.mapped && h.ok()) { return h }
        var _n = gtk_native_pump(10u32)
        h = unsafe(gtk_native_window_handles(widget))
        waited = waited + 10u32
    }
    return h
}

// Mark the whole GDK window as translucent (empty opaque region) so a
// PRE_MULTIPLIED Vulkan clear with alpha 0 stays invisible under a compositor
// that otherwise keeps an opaque-region hint from GDK. Test/helper only.
public unsafe func gtk_native_make_translucent(widget : *mut void) {
    if(widget == null) { return }
    unsafe {
        var gw = window::gtk_widget_get_window(widget as *mut GtkWidget)
        if(gw == null) { return }
        var region = cairo_region_create()
        gdk_window_set_opaque_region(gw, region)
        if(region != null) { cairo_region_destroy(region) }
        var display = window::gdk_display_get_default()
        if(display != null) { gdk_display_flush(display) }
    }
}

} // namespace ui_native
