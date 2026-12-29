// P3.6b native Linux shell integration: GTK3 menus, file/message dialogs and
// libnotify notifications.
//
// This file is the only place that creates native popup/dialog widgets. The UI
// core never draws fake menus or dialogs. Menu activation and dialog responses
// are delivered back through the same host queue the GTK input path uses.
//
// Threading/blocking:
//   * `GtkNativeMenu`, `GtkFileDialog.open`, `GtkMessageDialog.open` and
//     `NativeNotification` are non-blocking; they return immediately and the
//     GTK main loop delivers the response.
//   * `GtkFileDialog.run_modal` and `GtkMessageDialog.run_modal` call
//     `gtk_dialog_run`, which spins a nested GTK loop and blocks until the user
//     responds. They are the explicit modal API and must not be called from
//     `view`, `update` or `paint`.
//   * Notifications require a session bus + notification daemon. `show`
//     returns a typed `UiError.Platform` when libnotify cannot show it; it never
//     reports a fake success.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;

public namespace ui_native {

// ---------------------------------------------------------------------------
// GTK3 symbols used by the native shell. GTK headers are not available in this
// environment, so these are hand-written externs like gtk.ch.
// ---------------------------------------------------------------------------

@no_init @extern public struct GtkFileFilter {}

@extern public unsafe func gtk_menu_new() : *mut GtkWidget
@extern public unsafe func gtk_menu_item_new_with_label(label : *char) : *mut GtkWidget
@extern public unsafe func gtk_separator_menu_item_new() : *mut GtkWidget
@extern public unsafe func gtk_menu_shell_append(shell : *mut GtkWidget, child : *mut GtkWidget)
@extern public unsafe func gtk_menu_item_activate(item : *mut GtkWidget)
@extern public unsafe func gtk_menu_popup_at_rect(menu : *mut GtkWidget, rect_window : *mut GdkWindow, rect : *mut GdkRectangle, rect_anchor : int, menu_anchor : int, trigger_event : *mut void)
@extern public unsafe func gtk_menu_popdown(menu : *mut GtkWidget)
@extern public unsafe func gtk_widget_set_sensitive(widget : *mut GtkWidget, sensitive : int)

@extern public unsafe func gtk_dialog_new() : *mut GtkWidget
@extern public unsafe func gtk_dialog_add_button(dialog : *mut GtkWidget, button_text : *char, response_id : int) : *mut GtkWidget
@extern public unsafe func gtk_dialog_get_content_area(dialog : *mut GtkWidget) : *mut GtkWidget
@extern public unsafe func gtk_dialog_set_default_response(dialog : *mut GtkWidget, response_id : int)
@extern public unsafe func gtk_dialog_response(dialog : *mut GtkWidget, response_id : int)
@extern public unsafe func gtk_dialog_get_widget_for_response(dialog : *mut GtkWidget, response_id : int) : *mut GtkWidget
@extern public unsafe func gtk_button_clicked(button : *mut GtkWidget)
@extern public unsafe func gtk_dialog_run(dialog : *mut GtkWidget) : int
@extern public unsafe func gtk_window_set_modal(window : *mut GtkWidget, modal : int)
@extern public unsafe func gtk_window_set_transient_for(window : *mut GtkWidget, parent : *mut GtkWidget)

@extern public unsafe func gtk_file_chooser_dialog_new(title : *char, parent : *mut GtkWidget, action : int, _ : any...) : *mut GtkWidget
@extern public unsafe func gtk_file_chooser_add_filter(chooser : *mut GtkWidget, filter_ : *mut GtkFileFilter)
@extern public unsafe func gtk_file_chooser_get_filename(chooser : *mut GtkWidget) : *char
@extern public unsafe func gtk_file_chooser_set_filename(chooser : *mut GtkWidget, filename : *char) : int
@extern public unsafe func gtk_file_chooser_set_current_folder(chooser : *mut GtkWidget, filename : *char) : int
@extern public unsafe func gtk_file_chooser_set_current_name(chooser : *mut GtkWidget, name : *char)
@extern public unsafe func gtk_file_chooser_get_current_name(chooser : *mut GtkWidget) : *char
@extern public unsafe func gtk_file_chooser_get_current_folder(chooser : *mut GtkWidget) : *char
@extern public unsafe func gtk_file_chooser_set_do_overwrite_confirmation(chooser : *mut GtkWidget, confirm : int)
@extern public unsafe func gtk_file_filter_new() : *mut GtkFileFilter
@extern public unsafe func gtk_file_filter_set_name(filter_ : *mut GtkFileFilter, name : *char)
@extern public unsafe func gtk_file_filter_add_pattern(filter_ : *mut GtkFileFilter, pattern : *char)

@extern public unsafe func gtk_box_pack_start(box : *mut GtkWidget, child : *mut GtkWidget, expand : int, fill : int, padding : u32)
@extern public unsafe func gtk_image_new_from_icon_name(icon_name : *char, size : int) : *mut GtkWidget
@extern public unsafe func gtk_label_new(text : *char) : *mut GtkWidget
@extern public unsafe func gtk_label_set_line_wrap(label : *mut GtkWidget, wrap : int)
@extern public unsafe func gtk_label_set_max_width_chars(label : *mut GtkWidget, chars : int)
@extern public unsafe func gtk_widget_set_halign(widget : *mut GtkWidget, align : int)
@extern public unsafe func gtk_widget_draw(widget : *mut GtkWidget, cr : *mut cairo_t)
@extern public unsafe func cairo_image_surface_create(format_ : int, width : int, height : int) : *mut cairo_surface_t
@extern public unsafe func cairo_create(target : *mut cairo_surface_t) : *mut cairo_t
@extern public unsafe func cairo_destroy(cr : *mut cairo_t)

// libnotify. Linking is Linux-only (see chemical.mod); init/ref/uninit is
// tracked below so repeated clients and repeated create/close are safe.
@no_init public struct NativeGError {
    var domain : u32
    var code : int
    var message : *char
}
@extern public unsafe func notify_init(app_name : *char) : int
@extern public unsafe func notify_uninit()
@extern public unsafe func notify_is_initted() : int
@extern public unsafe func notify_notification_new(summary : *char, body : *char, icon : *char) : *mut void
@extern public unsafe func notify_notification_show(notification : *mut void, error : *mut *mut NativeGError) : int
@extern public unsafe func g_error_free(error : *mut NativeGError)

const GTK_RESPONSE_ACCEPT : int = -3
const GTK_RESPONSE_CANCEL : int = -6

const GTK_FILE_CHOOSER_ACTION_OPEN : int = 0
const GTK_FILE_CHOOSER_ACTION_SAVE : int = 1

const GDK_GRAVITY_NORTH_WEST : int = 1
const GTK_ICON_SIZE_DIALOG : int = 6

const NATIVE_MENU_MAX_ITEMS : u32 = 32u32
const NATIVE_MENU_MAX_LABEL : size_t = 256u
const NATIVE_FILE_MAX_FILTERS : u32 = 8u32
const NATIVE_FILE_MAX_PATTERN : size_t = 128u
const NATIVE_MESSAGE_MAX_BUTTONS : u32 = 3u32

// Evidence/debug helper: render the real GTK widget (not a Chemical-drawn
// imitation) into a PNG through cairo. Used by the P3.6b real-display tests
// because the compositor denies full-screen capture on this Wayland session.
@retained
func native_widget_snapshot(widget : *mut GtkWidget, path : string_view) : bool {
    if(widget == null) { return false }
    unsafe {
        var w = gtk_widget_get_allocated_width(widget)
        var h = gtk_widget_get_allocated_height(widget)
        if(w <= 1 || h <= 1) { return false }
        var surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h)
        if(surface == null) { return false }
        var cr = cairo_create(surface)
        if(cr == null) { cairo_surface_destroy(surface); return false }
        gtk_widget_draw(widget, cr)
        cairo_destroy(cr)
        var p = string(path)
        var rc = cairo_surface_write_to_png(surface, p.data())
        cairo_surface_destroy(surface)
        return rc == 0
    }
}

// ---------------------------------------------------------------------------
// Native menu
// ---------------------------------------------------------------------------

@direct_init
public struct NativeMenuItem {
    var label : string_view
    var command : CommandId
    var enabled : bool
    var separator : bool

    public func item(label : string_view, command : CommandId, enabled : bool = true, separator : bool = false) : NativeMenuItem {
        return NativeMenuItem { label : label, command : command, enabled : enabled, separator : separator }
    }
    public func sep() : NativeMenuItem {
        return NativeMenuItem { label : "", command : CommandId.make(0u32), enabled : false, separator : true }
    }
}

protected struct NativeMenuActivation {
    var host : *mut GtkHost // host boundary
    var command : u32
    var enabled : bool
    var separator : bool
}

protected struct NativeMenuState {
    var menu : *mut GtkWidget // host boundary
    var item_count : u32
    var item_widgets : [32]*mut GtkWidget // host boundary
    var item_commands : [32]u32
    var item_enabled : [32]bool
    var item_separator : [32]bool
    var activations : [32]NativeMenuActivation
    var host : *mut GtkHost // host boundary
    var closed : bool
}

public struct GtkNativeMenu {
    private var state : *mut NativeMenuState // host boundary

    public func empty() : GtkNativeMenu {
        return GtkNativeMenu { state : null }
    }

    public func is_valid(&self) : bool {
        return self.state != null
    }

    public func item_count(&self) : u32 {
        if(self.state == null) { return 0u32 }
        unsafe { return self.state.item_count }
    }

    // Bounded construction: at most 32 items, non-separators need a non-empty
    // label (<=256 bytes) and a valid CommandId. The labels are copied by GTK;
    // the caller's string_views do not need to outlive this call.
    public func build(items : &[NativeMenuItem]) : Result<GtkNativeMenu, UiError> {
        var n = items.size() as u32
        if(n == 0u32) { return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu needs at least one item")) }
        if(n > NATIVE_MENU_MAX_ITEMS) { return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu exceeds 32 items")) }
        var i : size_t = 0u
        while(i < items.size()) {
            var it = unsafe(items.data()[i])
            if(!it.separator) {
                if(it.label.size() == 0u) { return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu item has an empty label")) }
                if(it.label.size() > NATIVE_MENU_MAX_LABEL) { return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu label is too long")) }
                if(!it.command.is_valid()) { return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu item has an invalid command")) }
            }
            i = i + 1u
        }
        unsafe {
            var st = new NativeMenuState // host boundary
            if(st == null) { return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.Internal, "native menu allocation failed")) }
            memset(st as *mut void, 0, sizeof(NativeMenuState))
            st.menu = gtk_menu_new()
            if(st.menu == null) { delete st; return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.Platform, "gtk_menu_new failed")) }
            i = 0u
            while(i < items.size()) {
                var it = unsafe(items.data()[i])
                var w : *mut GtkWidget = null // host boundary
                if(it.separator) {
                    w = gtk_separator_menu_item_new()
                    st.item_separator[i as size_t] = true
                    st.item_enabled[i as size_t] = false
                    st.item_commands[i as size_t] = 0u32
                } else {
                    var label = string(it.label)
                    w = gtk_menu_item_new_with_label(label.data())
                    st.item_separator[i as size_t] = false
                    st.item_enabled[i as size_t] = it.enabled
                    st.item_commands[i as size_t] = it.command.raw()
                    var sensitive : int = 0
                    if(it.enabled) { sensitive = 1 }
                    gtk_widget_set_sensitive(w, sensitive)
                }
                if(w == null) {
                    window::gtk_widget_destroy(st.menu)
                    delete st
                    return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.Platform, "GTK menu item creation failed"))
                }
                st.item_widgets[i as size_t] = w
                if(!it.separator) {
                    st.activations[i as size_t].command = it.command.raw()
                    st.activations[i as size_t].enabled = it.enabled
                    st.activations[i as size_t].separator = false
                    st.activations[i as size_t].host = null
                    var cbdata = &raw mut st.activations[i as size_t] // host boundary
                    var _sig = window::g_signal_connect_data(w as *mut void, "activate\0" as *char,
                        gtk_native_menu_activate_cb as *mut void, cbdata as *mut void, null, 0)
                }
                gtk_menu_shell_append(st.menu, w)
                i = i + 1u
            }
            st.item_count = n
            window::gtk_widget_show_all(st.menu)
            return Result.Ok<GtkNativeMenu,UiError>(GtkNativeMenu { state : st })
        }
    }

    public unsafe func show_at(&mut self, host : *mut GtkHost, x : float, y : float) : Result<Unit,UiError> {
        return unsafe(self.show_at_rect(host, Rect.new(x, y, 1.0f, 1.0f)))
    }

    public unsafe func show_at_rect(&mut self, host : *mut GtkHost, rect : Rect) : Result<Unit,UiError> {
        if(self.state == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu is not built")) }
        if(host == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu needs a live GTK host")) }
        unsafe {
            var st = self.state
            var area = host.area
            if(area == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK host has no drawing area")) }
            var gdkwin = window::gtk_widget_get_window(area)
            if(gdkwin == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK drawing area has no GdkWindow")) }
            var i : u32 = 0u32
            while(i < st.item_count) {
                st.activations[i as size_t].host = host
                i = i + 1u32
            }
            st.host = host
            var gw = rect.w
            if(gw < 1.0f) { gw = 1.0f }
            var gh = rect.h
            if(gh < 1.0f) { gh = 1.0f }
            var gr = GdkRectangle { x : rect.x as i32, y : rect.y as i32, width : gw as i32, height : gh as i32 }
            gtk_menu_popup_at_rect(st.menu, gdkwin, &raw mut gr, GDK_GRAVITY_NORTH_WEST, GDK_GRAVITY_NORTH_WEST, null) // host boundary
            return Result.Ok<Unit,UiError>(Unit{})
        }
    }

    // Programmatic activation through the GTK "activate" signal. This is not a
    // GDK key simulation; it exercises the same signal a real menu item fires.
    public func activate_index(&mut self, index : u32) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(index >= st.item_count) { return false }
            if(st.item_separator[index as size_t] || !st.item_enabled[index as size_t]) { return false }
            var w = st.item_widgets[index as size_t]
            if(w == null) { return false }
            gtk_menu_item_activate(w)
            return true
        }
    }

    public func popdown(&mut self) {
        if(self.state == null) { return }
        unsafe { if(self.state.menu != null) { gtk_menu_popdown(self.state.menu) } }
    }

    public func snapshot_png(&self, path : string_view) : bool {
        if(self.state == null) { return false }
        unsafe { return native_widget_snapshot(self.state.menu, path) }
    }

    public func close(&mut self) {
        if(self.state == null) { return }
        unsafe {
            var st = self.state
            if(st.menu != null) {
                gtk_menu_popdown(st.menu)
                window::gtk_widget_destroy(st.menu)
                st.menu = null
            }
            delete st
            self.state = null
        }
    }
}

@retained
func gtk_native_menu_activate_cb(item : *mut GtkWidget, data : *mut void) {
    unsafe {
        var a = data as *mut NativeMenuActivation // host boundary
        if(a == null) { return }
        if(a.separator || !a.enabled) { return }
        if(a.host != null) {
            gtk_host_enqueue_command(a.host, CommandId.make(a.command))
        }
    }
}

// ---------------------------------------------------------------------------
// File dialogs
// ---------------------------------------------------------------------------

public enum NativeDialogStatus { Pending, Accepted, Cancelled, Failed }

@direct_init
public struct NativeFileFilter {
    var name : string_view
    var pattern : string_view
    public func filter(name : string_view, pattern : string_view) : NativeFileFilter {
        return NativeFileFilter { name : name, pattern : pattern }
    }
}

protected struct NativeFileDialogState {
    var dialog : *mut GtkWidget // host boundary
    var status : NativeDialogStatus
    var path : string
    var error : string
    var save : bool
    var response_count : u32
    var last_response : int
    var pending_folder : string
    var pending_name : string
    var start_folder : string
}

public struct GtkFileDialog {
    private var state : *mut NativeFileDialogState // host boundary

    public func empty() : GtkFileDialog {
        return GtkFileDialog { state : null }
    }
    public func is_valid(&self) : bool { return self.state != null }
    public func is_pending(&self) : bool {
        if(self.state == null) { return false }
        unsafe { return self.state.status == NativeDialogStatus.Pending }
    }
    public func status(&self) : NativeDialogStatus {
        if(self.state == null) { return NativeDialogStatus.Failed }
        unsafe { return self.state.status }
    }
    public func error(&self) : string_view {
        if(self.state == null) { return "" }
        unsafe { return self.state.error.to_view() }
    }
    public func response_count(&self) : u32 {
        if(self.state == null) { return 0u32 }
        unsafe { return self.state.response_count }
    }
    public func last_response(&self) : int {
        if(self.state == null) { return 0 }
        unsafe { return self.state.last_response }
    }

    // Non-blocking: creates and shows the dialog, then returns. The GTK main
    // loop delivers the "response" signal into this handle.
    public unsafe func open(title : string_view, filters : &[NativeFileFilter], save : bool, parent : *mut GtkWidget, start_path : string_view = "") : Result<GtkFileDialog,UiError> {
        if(title.size() == 0u) { return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file dialog needs a title")) }
        if(filters.size() > NATIVE_FILE_MAX_FILTERS as size_t) { return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file dialog has more than 8 filters")) }
        var i : size_t = 0u
        while(i < filters.size()) {
            var f = unsafe(filters.data()[i])
            if(f.name.size() == 0u || f.pattern.size() == 0u) { return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file filter name/pattern is empty")) }
            if(f.name.size() > 128u || f.pattern.size() > NATIVE_FILE_MAX_PATTERN) { return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file filter is too long")) }
            i = i + 1u
        }
        unsafe {
            var st = new NativeFileDialogState // host boundary
            if(st == null) { return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.Internal, "file dialog allocation failed")) }
            memset(st as *mut void, 0, sizeof(NativeFileDialogState))
            st.path = string()
            st.error = string()
            st.pending_folder = string()
            st.pending_name = string()
            st.start_folder = string()
            st.status = NativeDialogStatus.Pending
            st.save = save
            var t = string(title)
            var action = GTK_FILE_CHOOSER_ACTION_OPEN
            var accept_label : *char = "_Open\0" as *char
            if(save) { action = GTK_FILE_CHOOSER_ACTION_SAVE; accept_label = "_Save\0" as *char }
            var dlg = gtk_file_chooser_dialog_new(t.data(), parent, action,
                accept_label, GTK_RESPONSE_ACCEPT as int,
                "_Cancel\0" as *char, GTK_RESPONSE_CANCEL as int, null)
            if(dlg == null) { delete st; return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.Platform, "gtk_file_chooser_dialog_new failed")) }
            st.dialog = dlg
            if(parent != null) { gtk_window_set_transient_for(dlg, parent) }
            gtk_window_set_modal(dlg, 1)
            if(save) { gtk_file_chooser_set_do_overwrite_confirmation(dlg, 1) }
            i = 0u
            while(i < filters.size()) {
                var f = unsafe(filters.data()[i])
                var name = string(f.name)
                var pat = string(f.pattern)
                var filter_ = gtk_file_filter_new()
                if(filter_ != null) {
                    gtk_file_filter_set_name(filter_, name.data())
                    gtk_file_filter_add_pattern(filter_, pat.data())
                    gtk_file_chooser_add_filter(dlg, filter_)
                }
                i = i + 1u
            }
            if(start_path.size() > 0u) {
                var sp = string(start_path)
                if(save) { gtk_file_chooser_set_current_name(dlg, sp.data()) }
                else { var _set = gtk_file_chooser_set_filename(dlg, sp.data()) }
            }
            var _sig = window::g_signal_connect_data(dlg as *mut void, "response\0" as *char,
                gtk_file_dialog_response_cb as *mut void, st as *mut void, null, 0)
            window::gtk_widget_show_all(dlg)
            return Result.Ok<GtkFileDialog,UiError>(GtkFileDialog { state : st })
        }
    }

    // Explicit modal API. Blocks in a nested GTK loop until the user responds.
    // Do not call from view/update/paint.
    public func run_modal(&mut self) : NativeDialogStatus {
        if(self.state == null) { return NativeDialogStatus.Failed }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return st.status }
            var _r = gtk_dialog_run(st.dialog)
            if(st.status == NativeDialogStatus.Pending) { st.status = NativeDialogStatus.Cancelled }
            window::gtk_widget_hide(st.dialog)
            return st.status
        }
    }

    public func take_path(&mut self) : Option<string> {
        if(self.state == null) { return Option.None<string>() }
        unsafe {
            var st = self.state
            if(st.status != NativeDialogStatus.Accepted) { return Option.None<string>() }
            return Option.Some<string>(st.path.copy())
        }
    }

    public func set_filename(&mut self, path : string_view) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return false }
            var s = string(path)
            return gtk_file_chooser_set_filename(st.dialog, s.data()) != 0
        }
    }
    public func set_start_folder(&mut self, dir_path : string_view) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return false }
            var s = string(dir_path)
            var ok = gtk_file_chooser_set_current_folder(st.dialog, s.data()) != 0
            if(ok) { st.start_folder.clear(); st.start_folder.append_view(&dir_path) }
            return ok
        }
    }
    public func set_current_name(&mut self, name : string_view) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return false }
            var s = string(name)
            gtk_file_chooser_set_current_name(st.dialog, s.data())
            return true
        }
    }

    // Programmatic response for automation/tests. A real GTK dialog emits these
    // through user input; the response signal path is identical.
    public func respond(&mut self, response : int) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return false }
            gtk_dialog_response(st.dialog, response)
            return true
        }
    }
    public func respond_cancel(&mut self) : bool { return self.respond(GTK_RESPONSE_CANCEL) }
    public func respond_accept(&mut self) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return false }
            st.pending_folder.clear()
            st.pending_name.clear()
            var folder = gtk_file_chooser_get_current_folder(st.dialog)
            var name = gtk_file_chooser_get_current_name(st.dialog)
            if(folder != null) { var fv = string_view.make_no_len(folder); st.pending_folder.append_view(&fv); g_free(folder as *mut void) }
            if(name != null) { var nv = string_view.make_no_len(name); st.pending_name.append_view(&nv); g_free(name as *mut void) }
            var btn = gtk_dialog_get_widget_for_response(st.dialog, GTK_RESPONSE_ACCEPT)
            if(btn == null) { return false }
            gtk_button_clicked(btn)
            return true
        }
    }

    public func snapshot_png(&self, path : string_view) : bool {
        if(self.state == null) { return false }
        unsafe { return native_widget_snapshot(self.state.dialog, path) }
    }

    public func close(&mut self) {
        if(self.state == null) { return }
        unsafe {
            var st = self.state
            if(st.dialog != null) {
                window::gtk_widget_hide(st.dialog)
                window::gtk_widget_destroy(st.dialog)
                st.dialog = null
            }
            delete st
            self.state = null
        }
    }
}

@retained
func gtk_file_dialog_response_cb(dialog : *mut GtkWidget, response : int, data : *mut void) {
    unsafe {
        var st = data as *mut NativeFileDialogState // host boundary
        if(st == null) { return }
        st.response_count = st.response_count + 1u32
        st.last_response = response
        if(response == GTK_RESPONSE_ACCEPT) {
            var p = gtk_file_chooser_get_filename(dialog)
            st.path.clear()
            if(p != null) {
                var v = string_view.make_no_len(p)
                st.path.append_view(&v)
                g_free(p as *mut void)
            }
            if(st.path.size() == 0u && st.save) {
                // Some GTK3 save-chooser paths return an empty filename even
                // though the folder + name entry are set; compose them.
                var folder = gtk_file_chooser_get_current_folder(dialog)
                var name = gtk_file_chooser_get_current_name(dialog)
                var fv : string_view = st.pending_folder.to_view()
                var nv : string_view = st.pending_name.to_view()
                if(folder != null) { fv = string_view.make_no_len(folder) }
                if(name != null) { nv = string_view.make_no_len(name) }
                if(fv.size() == 0u) { fv = st.start_folder.to_view() }
                if(fv.size() > 0u && nv.size() > 0u) {
                    st.path.append_view(&fv)
                    if(!fv.ends_with(&string_view("/"))) { st.path.append_view(&string_view("/")) }
                    st.path.append_view(&nv)
                }
                if(folder != null) { g_free(folder as *mut void) }
                if(name != null) { g_free(name as *mut void) }
            }
            if(st.path.size() > 0u) {
                st.status = NativeDialogStatus.Accepted
                st.error.clear()
            } else {
                st.status = NativeDialogStatus.Failed
                st.error.clear()
                st.error.append_view(&string_view("GTK returned an empty selection"))
            }
        } else {
            st.status = NativeDialogStatus.Cancelled
        }
        window::gtk_widget_hide(dialog)
    }
}

// ---------------------------------------------------------------------------
// Message dialogs
// ---------------------------------------------------------------------------

public enum NativeMessageKind { Info, Warning, Error, Question }

@direct_init
public struct NativeMessageButton {
    var label : string_view
    var action : u32
    var is_default : bool
    public func button(label : string_view, action : u32, is_default : bool = false) : NativeMessageButton {
        return NativeMessageButton { label : label, action : action, is_default : is_default }
    }
}

protected struct NativeMessageDialogState {
    var dialog : *mut GtkWidget // host boundary
    var status : NativeDialogStatus
    var action : u32
    var has_action : bool
    var actions : [3]u32
    var button_count : u32
}

public struct GtkMessageDialog {
    private var state : *mut NativeMessageDialogState // host boundary

    public func empty() : GtkMessageDialog {
        return GtkMessageDialog { state : null }
    }
    public func is_valid(&self) : bool { return self.state != null }
    public func is_pending(&self) : bool {
        if(self.state == null) { return false }
        unsafe { return self.state.status == NativeDialogStatus.Pending }
    }
    public func status(&self) : NativeDialogStatus {
        if(self.state == null) { return NativeDialogStatus.Failed }
        unsafe { return self.state.status }
    }
    public func take_action(&mut self) : Option<u32> {
        if(self.state == null) { return Option.None<u32>() }
        unsafe {
            var st = self.state
            if(!st.has_action) { return Option.None<u32>() }
            return Option.Some<u32>(st.action)
        }
    }

    // Non-blocking: creates and shows the dialog, then returns.
    public unsafe func open(title : string_view, message : string_view, kind : NativeMessageKind, buttons : &[NativeMessageButton], parent : *mut GtkWidget) : Result<GtkMessageDialog,UiError> {
        if(title.size() == 0u || message.size() == 0u) { return Result.Err<GtkMessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message dialog needs a title and body")) }
        if(buttons.size() > NATIVE_MESSAGE_MAX_BUTTONS as size_t) { return Result.Err<GtkMessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message dialog has more than 3 buttons")) }
        var i : size_t = 0u
        while(i < buttons.size()) {
            var b = unsafe(buttons.data()[i])
            if(b.label.size() == 0u || b.label.size() > 128u) { return Result.Err<GtkMessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message button label is empty or too long")) }
            if(b.action == 0u32) { return Result.Err<GtkMessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message button action must be non-zero")) }
            i = i + 1u
        }
        unsafe {
            var st = new NativeMessageDialogState // host boundary
            if(st == null) { return Result.Err<GtkMessageDialog,UiError>(UiError.make(ErrorCode.Internal, "message dialog allocation failed")) }
            memset(st as *mut void, 0, sizeof(NativeMessageDialogState))
            st.status = NativeDialogStatus.Pending
            var dlg = gtk_dialog_new()
            if(dlg == null) { delete st; return Result.Err<GtkMessageDialog,UiError>(UiError.make(ErrorCode.Platform, "gtk_dialog_new failed")) }
            st.dialog = dlg
            if(parent != null) { gtk_window_set_transient_for(dlg, parent) }
            gtk_window_set_modal(dlg, 1)
            var t = string(title)
            window::gtk_window_set_title(dlg as *mut window::GtkWindow, t.data())
            var content = gtk_dialog_get_content_area(dlg)
            var icon_name : *char = "dialog-information\0" as *char
            switch(kind) {
                NativeMessageKind.Info => { icon_name = "dialog-information\0" as *char }
                NativeMessageKind.Warning => { icon_name = "dialog-warning\0" as *char }
                NativeMessageKind.Error => { icon_name = "dialog-error\0" as *char }
                NativeMessageKind.Question => { icon_name = "dialog-question\0" as *char }
            }
            var icon = gtk_image_new_from_icon_name(icon_name, GTK_ICON_SIZE_DIALOG)
            if(icon != null && content != null) { gtk_box_pack_start(content, icon, 0, 0, 0u32) }
            var m = string(message)
            var label = gtk_label_new(m.data())
            if(label != null) {
                gtk_label_set_line_wrap(label, 1)
                gtk_label_set_max_width_chars(label, 72)
                gtk_widget_set_halign(label, 1)
                if(content != null) { gtk_box_pack_start(content, label, 1, 1, 0u32) }
            }
            var count = buttons.size() as u32
            if(count == 0u32) {
                var _b = gtk_dialog_add_button(dlg, "OK\0" as *char, 1)
                st.actions[0] = 1u32
                st.button_count = 1u32
                gtk_dialog_set_default_response(dlg, 1)
            } else {
                i = 0u
                while(i < buttons.size()) {
                    var b = unsafe(buttons.data()[i])
                    var bl = string(b.label)
                    var _bw = gtk_dialog_add_button(dlg, bl.data(), b.action as int)
                    st.actions[i as size_t] = b.action
                    if(b.is_default) { gtk_dialog_set_default_response(dlg, b.action as int) }
                    i = i + 1u
                }
                st.button_count = count
            }
            var _sig = window::g_signal_connect_data(dlg as *mut void, "response\0" as *char,
                gtk_message_dialog_response_cb as *mut void, st as *mut void, null, 0)
            window::gtk_widget_show_all(dlg)
            return Result.Ok<GtkMessageDialog,UiError>(GtkMessageDialog { state : st })
        }
    }

    // Explicit modal API. Blocks in a nested GTK loop until the user responds.
    // Do not call from view/update/paint.
    public func run_modal(&mut self) : Option<u32> {
        if(self.state == null) { return Option.None<u32>() }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return self.take_action() }
            var _r = gtk_dialog_run(st.dialog)
            if(st.status == NativeDialogStatus.Pending) { st.status = NativeDialogStatus.Cancelled }
            window::gtk_widget_hide(st.dialog)
            return self.take_action()
        }
    }

    // Programmatic response for automation/tests; the GTK response signal path
    // is identical to a real button press.
    public func respond(&mut self, action : u32) : bool {
        if(self.state == null) { return false }
        unsafe {
            var st = self.state
            if(st.dialog == null) { return false }
            gtk_dialog_response(st.dialog, action as int)
            return true
        }
    }

    public func snapshot_png(&self, path : string_view) : bool {
        if(self.state == null) { return false }
        unsafe { return native_widget_snapshot(self.state.dialog, path) }
    }

    public func close(&mut self) {
        if(self.state == null) { return }
        unsafe {
            var st = self.state
            if(st.dialog != null) {
                window::gtk_widget_hide(st.dialog)
                window::gtk_widget_destroy(st.dialog)
                st.dialog = null
            }
            delete st
            self.state = null
        }
    }
}

@retained
func gtk_message_dialog_response_cb(dialog : *mut GtkWidget, response : int, data : *mut void) {
    unsafe {
        var st = data as *mut NativeMessageDialogState // host boundary
        if(st == null) { return }
        if(response > 0) {
            var i : u32 = 0u32
            while(i < st.button_count) {
                if(st.actions[i as size_t] == response as u32) {
                    st.action = response as u32
                    st.has_action = true
                    st.status = NativeDialogStatus.Accepted
                    break
                }
                i = i + 1u32
            }
            if(!st.has_action) { st.status = NativeDialogStatus.Cancelled }
        } else {
            st.status = NativeDialogStatus.Cancelled
        }
        window::gtk_widget_hide(dialog)
    }
}

// ---------------------------------------------------------------------------
// Notifications (libnotify)
// ---------------------------------------------------------------------------

@thread_local @never_destructed
var g_notify_refs : u32 = 0u32
@thread_local @never_destructed
var g_notify_owned : bool = false

public func notification_ref_count() : u32 {
    unsafe { return g_notify_refs }
}

func notification_acquire() : bool {
    unsafe {
        if(g_notify_refs > 0u32) { g_notify_refs = g_notify_refs + 1u32; return true }
        if(notify_is_initted() == 0) {
            if(notify_init("Chemical UI\0" as *char) == 0) { return false }
            g_notify_owned = true
        } else {
            g_notify_owned = false
        }
        g_notify_refs = 1u32
        return true
    }
}
func notification_release() {
    unsafe {
        if(g_notify_refs == 0u32) { return }
        g_notify_refs = g_notify_refs - 1u32
        if(g_notify_refs == 0u32) {
            if(g_notify_owned) { notify_uninit() }
            g_notify_owned = false
        }
    }
}

public struct NativeNotification {
    private var handle : *mut void // host boundary
    private var open : bool
    private var last_error : string

    public func empty() : NativeNotification {
        return NativeNotification { handle : null, open : false, last_error : string() }
    }
    public func is_open(&self) : bool { return self.open }
    public func error(&self) : string_view { return self.last_error.to_view() }
    public func close(&mut self) {
        unsafe {
            if(self.handle != null) {
                g_object_unref(self.handle)
                self.handle = null
                notification_release()
            }
        }
        self.open = false
    }

    // Creates the notification and takes one libnotify init reference. Returns
    // Platform when libnotify is missing/uninitialisable.
    public func create(title : string_view, body : string_view, icon : string_view) : Result<NativeNotification,UiError> {
        if(title.size() == 0u) { return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification title is empty")) }
        if(title.size() > 256u || body.size() > 4096u || icon.size() > 256u) { return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification text is too long")) }
        if(!notification_acquire()) { return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.Platform, "libnotify init failed")) }
        unsafe {
            var t = string(title)
            var b = string(body)
            var icon_ptr : *char = null
            var ic = string(icon)
            if(icon.size() > 0u) { icon_ptr = ic.data() }
            var h = notify_notification_new(t.data(), b.data(), icon_ptr)
            if(h == null) {
                notification_release()
                return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.Platform, "libnotify could not create a notification"))
            }
            return Result.Ok<NativeNotification,UiError>(NativeNotification { handle : h, open : true, last_error : string() })
        }
    }

    public func show(&mut self) : Result<Unit,UiError> {
        if(self.handle == null || !self.open) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification is closed")) }
        unsafe {
            var err : *mut NativeGError = null
            var ok = notify_notification_show(self.handle, &raw mut err) // host boundary
            if(ok == 0) {
                self.last_error.clear()
                if(err != null) {
                    if(err.message != null) {
                        var v = string_view.make_no_len(err.message)
                        self.last_error.append_view(&v)
                    }
                    g_error_free(err)
                }
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "libnotify could not show the notification"))
            }
            return Result.Ok<Unit,UiError>(Unit{})
        }
    }
}

} // namespace ui_native
