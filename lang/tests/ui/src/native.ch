// P3.6b native GTK menus, file/message dialogs and libnotify notifications.
//
// Real-display tests use a live GTK host. Menu activation goes through
// gtk_menu_item_activate (the GTK "activate" signal), not GDK key simulation.
// Dialog responses are delivered by a GLib timer through gtk_dialog_response:
// that is the same "response" signal a user click emits, and it proves the
// non-blocking path does not hang. One modal test drives gtk_dialog_run from a
// timer to prove the explicit blocking API is bounded by the response.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace native_tests {

// GTK native menus/dialogs/notifications are only available on non-Windows
// targets. The Windows build gets an honest BLOCKED entry point below.
if(!def.windows) {

func nfail(name : *char) : bool { unsafe { printf("native FAIL %s\n", name) }; return false }
func have_display() : bool {
    var d=environment::get("DISPLAY")
    if(d.is_some()) { switch(d) { Some(v) => { if(v.size() > 0u) { return true } } None() => { } } }
    var w=environment::get("WAYLAND_DISPLAY")
    if(w.is_some()) { switch(w) { Some(v) => { if(v.size() > 0u) { return true } } None() => { } } }
    return false
}
func png_dim(data : &[u8], at : size_t) : u32 {
    if(at + 3u >= data.size()) { return 0u }
    var a=unsafe(data.data()[at]) as u32; var b=unsafe(data.data()[at+1u]) as u32
    var c=unsafe(data.data()[at+2u]) as u32; var d=unsafe(data.data()[at+3u]) as u32
    return (a << 24u) | (b << 16u) | (c << 8u) | d
}
func png_ok(file_path : string_view) : bool {
    var p=path::PathBuf.from(file_path)
    var rd=fs::read(&p.as_path())
    if(rd is Result.Err) { return false }
    var Ok(d)=rd else return false
    if(d.size() < 24u) { return false }
    return png_dim(d.as_span(),16u) > 0u && png_dim(d.as_span(),20u) > 0u
}
func plan(quit_ms : u32) : ui_native::GtkTestPlan {
    return ui_native::GtkTestPlan {
        click_after_ms:0u32, click_x:0, click_y:0, direct_click:false,
        key_after_ms:0u32, key_keyval:0, key_shift:false,
        key2_after_ms:0u32, key2_keyval:0, key2_shift:false,
        resize_after_ms:0u32, resize_w:0, resize_h:0,
        quit_after_ms:quit_ms, idle_ms:0u32,
        first_png:"", click_png:"", resize_png:""
    }
}
func run_opts(w : int, h : int) : Options {
    var o=Options.make(); o.width=w; o.height=h; o.headless=false; o.fixed_time=true; o.scale=1.0f; o.max_frames=0u32
    return o
}

@thread_local @never_destructed var g_menu : ui_native::GtkNativeMenu = zeroed<ui_native::GtkNativeMenu>()
@thread_local @never_destructed var g_file : ui_native::GtkFileDialog = zeroed<ui_native::GtkFileDialog>()
@thread_local @never_destructed var g_msg : ui_native::GtkMessageDialog = zeroed<ui_native::GtkMessageDialog>()
@thread_local @never_destructed var g_modal : ui_native::GtkMessageDialog = zeroed<ui_native::GtkMessageDialog>()
@thread_local @never_destructed var g_menu_built : bool = false
@thread_local @never_destructed var g_file_built : bool = false
@thread_local @never_destructed var g_msg_built : bool = false
@thread_local @never_destructed var g_menu_shot : bool = false
@thread_local @never_destructed var g_file_shot : bool = false
@thread_local @never_destructed var g_file_save : bool = false
@thread_local @never_destructed var g_msg_shot : bool = false
@thread_local @never_destructed var g_caps_menus : bool = false
@thread_local @never_destructed var g_caps_notify : bool = false
@thread_local @never_destructed var g_modal_done : bool = false
@thread_local @never_destructed var g_modal_action : u32 = 0u32
@thread_local @never_destructed var g_modal_has : bool = false
@thread_local @never_destructed var g_modal_shot : bool = false

public struct NativeShellApp {
    var commands : u32
    var last : u32
}
impl Application for NativeShellApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Command){self.commands=self.commands+1u32;switch(ev.payload){Command(p)=>{self.last=p.id.raw()}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction { return CloseAction.Allow }
}

// ---- model / bounds (no GTK widget creation needed) -----------------------

func menu_bounds() : bool {
    var empty=vector<ui_native::NativeMenuItem>()
    var r0=ui_native::GtkNativeMenu.build(empty.as_span())
    if(r0 is Result.Ok) { return nfail("menu-empty-accepted") }

    var many=vector<ui_native::NativeMenuItem>()
    var i:u32=0u32
    while(i<33u32){many.push(ui_native::NativeMenuItem.item("Item",CommandId.make(100u32+i),true,false));i=i+1u32}
    var r1=ui_native::GtkNativeMenu.build(many.as_span())
    if(r1 is Result.Ok) { return nfail("menu-33-accepted") }

    var bad=vector<ui_native::NativeMenuItem>()
    bad.push(ui_native::NativeMenuItem.item("",CommandId.make(1u32),true,false))
    var r2=ui_native::GtkNativeMenu.build(bad.as_span())
    if(r2 is Result.Ok) { return nfail("menu-empty-label") }

    bad.clear()
    bad.push(ui_native::NativeMenuItem.item("x",CommandId.make(0u32),true,false))
    var r3=ui_native::GtkNativeMenu.build(bad.as_span())
    if(r3 is Result.Ok) { return nfail("menu-invalid-command") }

    var f=vector<ui_native::NativeFileFilter>()
    var j:u32=0u32
    while(j<9u32){f.push(ui_native::NativeFileFilter.filter("Text","*.txt"));j=j+1u32}
    var r4=unsafe(ui_native::GtkFileDialog.open("Open",f.as_span(),false,null))
    if(r4 is Result.Ok) { return nfail("file-9-filters") }

    var b=vector<ui_native::NativeMessageButton>()
    b.push(ui_native::NativeMessageButton.button("A",0u32,false))
    var r5=unsafe(ui_native::GtkMessageDialog.open("T","B",ui_native::NativeMessageKind.Info,b.as_span(),null))
    if(r5 is Result.Ok) { return nfail("msg-zero-action") }
    return true
}

// ---- real GTK menu ---------------------------------------------------------

@retained
func menu_open(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        if(host==null) { return 0 }
        var info=ui_native::gtk_host_info(host)
        g_caps_menus=info.caps.native_menus
        g_caps_notify=info.caps.notifications
        var items=vector<ui_native::NativeMenuItem>()
        items.push(ui_native::NativeMenuItem.item("Open",CommandId.make(301u32),true,false))
        items.push(ui_native::NativeMenuItem.item("Disabled",CommandId.make(302u32),false,false))
        items.push(ui_native::NativeMenuItem.sep())
        items.push(ui_native::NativeMenuItem.item("Quit",CommandId.make(303u32),true,false))
        var r=ui_native::GtkNativeMenu.build(items.as_span())
        if(r is Result.Err) { return 0 }
        var Ok(m)=r else return 0
        g_menu=m
        var s=g_menu.show_at(host,24.0f,24.0f)
        if(s is Result.Err) { return 0 }
        g_menu_built=true
        var _a=window::raw::g_timeout_add(80u32,menu_shot as *mut void,null)
        var _b=window::raw::g_timeout_add(160u32,menu_activate as *mut void,null)
        var _c=window::raw::g_timeout_add(300u32,menu_close as *mut void,null)
    }
    return 0
}
@retained
func menu_shot(data : *mut void) : int {
    unsafe {
        if(g_menu.is_valid()) {
            g_menu_shot=g_menu.snapshot_png("/tmp/ui_native_menu.png")
        }
    }
    return 0
}
@retained
func menu_activate(data : *mut void) : int {
    unsafe {
        if(!g_menu.is_valid()) { return 0 }
        var disabled=g_menu.activate_index(1u32)
        var separator=g_menu.activate_index(2u32)
        var enabled=g_menu.activate_index(0u32)
        if(disabled || separator || !enabled) { printf("native menu activation flags disabled=%d sep=%d enabled=%d\n",disabled as int,separator as int,enabled as int) }
    }
    return 0
}
@retained
func menu_close(data : *mut void) : int {
    unsafe { g_menu.close() }
    return 0
}

func menu_real() : bool {
    if(!have_display()) { unsafe { printf("native menu BLOCKED no DISPLAY/WAYLAND_DISPLAY\n") }; return true }
    unsafe {
        g_menu_built=false; g_menu_shot=false; g_caps_menus=false; g_caps_notify=false
        g_menu=ui_native::GtkNativeMenu.empty()
        var _t=window::raw::g_timeout_add(180u32,menu_open as *mut void,null)
    }
    var app=NativeShellApp{commands:0u32,last:0u32}
    ui_native::set_gtk_test_plan(plan(900u32))
    var r=run_with(&mut app,run_opts(260,220))
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err) { return nfail("menu-run") }
    if(!unsafe(g_menu_built)) { return nfail("menu-build") }
    if(app.commands!=1u32 || app.last!=301u32) { return nfail("menu-command") }
    if(!unsafe(g_caps_menus) || !unsafe(g_caps_notify)) { return nfail("menu-caps") }
    if(!unsafe(g_menu_shot) || !png_ok("/tmp/ui_native_menu.png")) { return nfail("menu-screenshot") }
    unsafe { printf("native menu PASS command=%u caps menus=%d notifications=%d screenshot=/tmp/ui_native_menu.png activate=gtk-signal\n",app.last as u32,g_caps_menus as int,g_caps_notify as int) }
    return true
}

// ---- real GTK file dialogs ------------------------------------------------

@retained
func file_open_common(save : bool, start_path : string_view) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        var parent:*mut ui_native::GtkWidget=null
        if(host!=null) { parent=ui_native::gtk_host_window(host) }
        var filters=vector<ui_native::NativeFileFilter>()
        filters.push(ui_native::NativeFileFilter.filter("Text","*.txt"))
        filters.push(ui_native::NativeFileFilter.filter("All","*"))
        var r=ui_native::GtkFileDialog.open("Native file",filters.as_span(),save,parent,start_path)
        if(r is Result.Err) { return 0 }
        var Ok(d)=r else return 0
        g_file=d
        g_file_built=true
        g_file_save=save
        if(save) { var _late=window::raw::g_timeout_add(750u32,file_shot as *mut void,null) } else { var _a=window::raw::g_timeout_add(300u32,file_shot as *mut void,null) }
        if(save) {
            var _n=window::raw::g_timeout_add(500u32,file_prepare_save as *mut void,null)
            var _c=window::raw::g_timeout_add(1800u32,file_accept as *mut void,null)
        } else {
            var _b=window::raw::g_timeout_add(600u32,file_cancel as *mut void,null)
        }
    }
    return 0
}
@retained
func file_open_cancel(data : *mut void) : int { return file_open_common(false,"") }
@retained
func file_open_accept(data : *mut void) : int { return file_open_common(true,"") }
@retained
func file_shot(data : *mut void) : int {
    unsafe {
        if(g_file.is_valid()) {
            if(g_file_save) { g_file_shot=g_file.snapshot_png("/tmp/ui_native_file_dialog_save.png") }
            else { g_file_shot=g_file.snapshot_png("/tmp/ui_native_file_dialog_open.png") }
        }
    }
    return 0
}
@retained
func file_cancel(data : *mut void) : int {
    unsafe { var _=g_file.respond_cancel() }
    return 0
}
@retained
func file_prepare_save(data : *mut void) : int {
    unsafe {
        var fold=g_file.set_start_folder("/tmp")
        var name=g_file.set_current_name("ui_native_dialog_target_new.txt")
        if(!fold || !name) { printf("native file save fields failed folder=%d name=%d\n",fold as int,name as int) }
    }
    return 0
}
@retained
func file_accept(data : *mut void) : int {
    unsafe {
        var acc=g_file.respond_accept()
        if(!acc) { printf("native file accept button missing\n") }
    }
    return 0
}

func file_cancel_real() : bool {
    if(!have_display()) { unsafe { printf("native file-cancel BLOCKED no display\n") }; return true }
    unsafe {
        g_file_built=false; g_file_shot=false
        g_file=ui_native::GtkFileDialog.empty()
        var _t=window::raw::g_timeout_add(180u32,file_open_cancel as *mut void,null)
    }
    var app=NativeShellApp{commands:0u32,last:0u32}
    ui_native::set_gtk_test_plan(plan(1400u32))
    var r=run_with(&mut app,run_opts(320,240))
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err) { return nfail("file-cancel-run") }
    if(!unsafe(g_file_built)) { return nfail("file-cancel-build") }
    if(g_file.status()!=ui_native::NativeDialogStatus.Cancelled) { return nfail("file-cancel-status") }
    if(g_file.take_path().is_some()) { return nfail("file-cancel-path") }
    if(!unsafe(g_file_shot) || !png_ok("/tmp/ui_native_file_dialog_open.png")) { return nfail("file-cancel-shot") }
    g_file.close()
    unsafe { printf("native file-cancel PASS status=cancelled screenshot=/tmp/ui_native_file_dialog_open.png\n") }
    return true
}

func file_accept_real() : bool {
    if(!have_display()) { unsafe { printf("native file-accept BLOCKED no display\n") }; return true }
    var target : string_view = "/tmp/ui_native_dialog_target_new.txt"
    var tp=path::PathBuf.from(target)
    var _rm=fs::remove_file(&tp.as_path())
    unsafe {
        g_file_built=false; g_file_shot=false
        g_file=ui_native::GtkFileDialog.empty()
        var _t=window::raw::g_timeout_add(180u32,file_open_accept as *mut void,null)
    }
    var app=NativeShellApp{commands:0u32,last:0u32}
    ui_native::set_gtk_test_plan(plan(3200u32))
    var r=run_with(&mut app,run_opts(320,240))
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err) { return nfail("file-accept-run") }
    if(!unsafe(g_file_built)) { return nfail("file-accept-build") }
    if(g_file.status()!=ui_native::NativeDialogStatus.Accepted) { unsafe{printf("native file accept final status=%d err=%s count=%u last=%d\n",g_file.status() as int,g_file.error().data(),g_file.response_count(),g_file.last_response())}; return nfail("file-accept-status") }
    var got=g_file.take_path()
    if(got.is_none()) { return nfail("file-accept-path") }
    var Some(v)=got else return false
    if(!v.to_view().equals_with_len(target.data(),target.size())) { return nfail("file-accept-value") }
    if(!unsafe(g_file_shot) || !png_ok("/tmp/ui_native_file_dialog_save.png")) { return nfail("file-accept-shot") }
    g_file.close()
    unsafe { printf("native file-accept PASS path=%s screenshot=/tmp/ui_native_file_dialog_save.png\n",v.data()) }
    return true
}

// ---- real GTK message dialogs --------------------------------------------

@retained
func msg_open(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        var parent:*mut ui_native::GtkWidget=null
        if(host!=null) { parent=ui_native::gtk_host_window(host) }
        var buttons=vector<ui_native::NativeMessageButton>()
        buttons.push(ui_native::NativeMessageButton.button("Yes",401u32,true))
        buttons.push(ui_native::NativeMessageButton.button("No",402u32,false))
        var r=unsafe(ui_native::GtkMessageDialog.open("Question","Continue?",ui_native::NativeMessageKind.Question,buttons.as_span(),parent))
        if(r is Result.Err) { return 0 }
        var Ok(d)=r else return 0
        g_msg=d
        g_msg_built=true
        var _a=window::raw::g_timeout_add(300u32,msg_shot as *mut void,null)
        var _b=window::raw::g_timeout_add(600u32,msg_respond as *mut void,null)
    }
    return 0
}
@retained
func msg_shot(data : *mut void) : int {
    unsafe { if(g_msg.is_valid()) { g_msg_shot=g_msg.snapshot_png("/tmp/ui_native_message_dialog.png") } }
    return 0
}
@retained
func msg_respond(data : *mut void) : int {
    unsafe { var _=g_msg.respond(401u32) }
    return 0
}

func message_real() : bool {
    if(!have_display()) { unsafe { printf("native message BLOCKED no display\n") }; return true }
    unsafe {
        g_msg_built=false; g_msg_shot=false
        g_msg=ui_native::GtkMessageDialog.empty()
        var _t=window::raw::g_timeout_add(180u32,msg_open as *mut void,null)
    }
    var app=NativeShellApp{commands:0u32,last:0u32}
    ui_native::set_gtk_test_plan(plan(1400u32))
    var r=run_with(&mut app,run_opts(320,240))
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err) { return nfail("msg-run") }
    if(!unsafe(g_msg_built)) { return nfail("msg-build") }
    var a=g_msg.take_action()
    if(a.is_none()) { return nfail("msg-action") }
    var Some(act)=a else return false
    if(act!=401u32) { return nfail("msg-action-value") }
    if(!unsafe(g_msg_shot) || !png_ok("/tmp/ui_native_message_dialog.png")) { return nfail("msg-shot") }
    g_msg.close()
    unsafe { printf("native message PASS action=%u screenshot=/tmp/ui_native_message_dialog.png\n",act) }
    return true
}

// Explicit modal API: run gtk_dialog_run from a timer and let another timer
// answer. This proves the blocking path returns instead of deadlocking.
@retained
func modal_open(data : *mut void) : int {
    unsafe {
        var host=ui_native::gtk_host_current()
        var parent:*mut ui_native::GtkWidget=null
        if(host!=null) { parent=ui_native::gtk_host_window(host) }
        var buttons=vector<ui_native::NativeMessageButton>()
        buttons.push(ui_native::NativeMessageButton.button("OK",501u32,true))
        buttons.push(ui_native::NativeMessageButton.button("Cancel",502u32,false))
        var r=unsafe(ui_native::GtkMessageDialog.open("Info","Modal path",ui_native::NativeMessageKind.Info,buttons.as_span(),parent))
        if(r is Result.Err) { return 0 }
        var Ok(d)=r else return 0
        g_modal=d
        var _snap=window::raw::g_timeout_add(120u32,modal_shot as *mut void,null)
        var _resp=window::raw::g_timeout_add(250u32,modal_respond as *mut void,null)
        var a=g_modal.run_modal()
        g_modal_done=true
        if(a.is_some()) { switch(a) { Some(v) => { g_modal_action=v; g_modal_has=true } None() => { } } }
    }
    return 0
}
@retained
func modal_shot(data : *mut void) : int {
    unsafe { if(g_modal.is_valid()) { g_modal_shot=g_modal.snapshot_png("/tmp/ui_native_modal.png") } }
    return 0
}
@retained
func modal_respond(data : *mut void) : int {
    unsafe { var _=g_modal.respond(502u32) }
    return 0
}

func message_modal() : bool {
    if(!have_display()) { unsafe { printf("native modal BLOCKED no display\n") }; return true }
    unsafe {
        g_modal_done=false; g_modal_has=false; g_modal_action=0u32; g_modal_shot=false
        g_modal=ui_native::GtkMessageDialog.empty()
        var _t=window::raw::g_timeout_add(180u32,modal_open as *mut void,null)
    }
    var app=NativeShellApp{commands:0u32,last:0u32}
    ui_native::set_gtk_test_plan(plan(1600u32))
    var r=run_with(&mut app,run_opts(320,240))
    ui_native::clear_gtk_test_plan()
    if(r is Result.Err) { return nfail("modal-run") }
    if(!unsafe(g_modal_done)) { return nfail("modal-return") }
    if(!unsafe(g_modal_has) || unsafe(g_modal_action)!=502u32) { return nfail("modal-action") }
    if(!unsafe(g_modal_shot)) { return nfail("modal-shot") }
    g_modal.close()
    unsafe { printf("native modal PASS action=502 screenshot=/tmp/ui_native_modal.png\n") }
    return true
}

// ---- notifications --------------------------------------------------------

func notifications() : bool {
    var empty=ui_native::NativeNotification.create("","body","")
    if(empty is Result.Ok) { return nfail("notify-empty-title") }
    var base=ui_native::notification_ref_count()
    var a=ui_native::NativeNotification.create("Chemical UI","P3.6b native notification","dialog-information")
    if(a is Result.Err) { unsafe { printf("native notification BLOCKED create (libnotify init)\n") }; return true }
    var Ok(na)=a else return false
    if(ui_native::notification_ref_count()!=base+1u32) { return nfail("notify-ref-one") }
    var b=ui_native::NativeNotification.create("Chemical UI 2","second","dialog-information")
    if(b is Result.Err) { return nfail("notify-second-create") }
    var Ok(nb)=b else return false
    if(ui_native::notification_ref_count()!=base+2u32) { return nfail("notify-ref-two") }
    var shown=na.show()
    if(shown is Result.Err) {
        unsafe { printf("native notification BLOCKED show: %s\n",na.error().data()) }
        na.close(); nb.close()
        if(ui_native::notification_ref_count()!=base) { return nfail("notify-ref-blocked") }
        return true
    }
    na.close()
    if(ui_native::notification_ref_count()!=base+1u32) { return nfail("notify-ref-close-one") }
    nb.close(); nb.close()
    if(ui_native::notification_ref_count()!=base) { return nfail("notify-ref-close-two") }
    unsafe { printf("native notification PASS shown=1 refs=0\n") }
    return true
}

public func run_native_tests() : bool {
    if(!menu_bounds()) { return false }
    if(!notifications()) { return false }
    if(!menu_real()) { return false }
    if(!file_cancel_real()) { return false }
    if(!file_accept_real()) { return false }
    if(!message_real()) { return false }
    if(!message_modal()) { return false }
    return true
}
} else {
// Windows has the Win32 host (P3.3), not GTK native shell surfaces.
public func run_native_tests() : bool {
    unsafe { printf("native BLOCKED Windows host does not provide GTK native menus/dialogs\n") }
    return true
}
}

} // namespace native_tests
