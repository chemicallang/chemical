// P3.8 Windows accessibility: real MSAA IAccessible COM provider over the
// shared semantics tree. WM_GETOBJECT(OBJID_CLIENT) returns a marshaled
// IAccessible via oleacc!LresultFromObject; children are simple MSAA child
// ids (1..N) mapped to the live semantic nodes of the target window.
// Roles/states/names/values/actions/bounds/focus are read from the real
// SemanticsTree and default actions dispatch through the normal host event
// pipeline. No stubbed success: availability requires real oleacc/oleaut32/
// ole32 entry points and COM apartment initialization.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_native {

// ---------------------------------------------------------------------------
// MSAA constants (oleacc.h / winuser.h)
// ---------------------------------------------------------------------------

comptime const WIN32_WM_GETOBJECT : UINT = 0x003D as UINT
comptime const WIN32_OBJID_CLIENT : u32 = 0xFFFFFFFCu32

comptime const A11Y_S_OK : i32 = 0
comptime const A11Y_S_FALSE : i32 = 1
comptime const A11Y_E_NOTIMPL : i32 = 0x80004001u32 as i32
comptime const A11Y_E_NOINTERFACE : i32 = 0x80004002u32 as i32
comptime const A11Y_E_INVALIDARG : i32 = 0x80070057u32 as i32
comptime const A11Y_E_OUTOFMEMORY : i32 = 0x8007000Eu32 as i32
comptime const A11Y_DISP_E_MEMBERNOTFOUND : i32 = 0x80020003u32 as i32
comptime const A11Y_DISP_E_UNKNOWNNAME : i32 = 0x80020006u32 as i32

comptime const A11Y_VT_EMPTY : u16 = 0u16
comptime const A11Y_VT_I4 : u16 = 3u16

comptime const A11Y_ROLE_SYSTEM_CLIENT : i32 = 10
comptime const A11Y_ROLE_SYSTEM_WINDOW : i32 = 9
comptime const A11Y_ROLE_SYSTEM_PUSHBUTTON : i32 = 43
comptime const A11Y_ROLE_SYSTEM_CHECKBUTTON : i32 = 44
comptime const A11Y_ROLE_SYSTEM_RADIOBUTTON : i32 = 45
comptime const A11Y_ROLE_SYSTEM_COMBOBOX : i32 = 46
comptime const A11Y_ROLE_SYSTEM_TEXT : i32 = 42
comptime const A11Y_ROLE_SYSTEM_STATICTEXT : i32 = 41
comptime const A11Y_ROLE_SYSTEM_LINK : i32 = 30
comptime const A11Y_ROLE_SYSTEM_MENUITEM : i32 = 12
comptime const A11Y_ROLE_SYSTEM_MENUPOPUP : i32 = 11
comptime const A11Y_ROLE_SYSTEM_MENUBAR : i32 = 10
comptime const A11Y_ROLE_SYSTEM_PAGETAB : i32 = 37
comptime const A11Y_ROLE_SYSTEM_PAGETABLIST : i32 = 60
comptime const A11Y_ROLE_SYSTEM_LIST : i32 = 33
comptime const A11Y_ROLE_SYSTEM_LISTITEM : i32 = 34
comptime const A11Y_ROLE_SYSTEM_TABLE : i32 = 24
comptime const A11Y_ROLE_SYSTEM_CELL : i32 = 29
comptime const A11Y_ROLE_SYSTEM_ROW : i32 = 27
comptime const A11Y_ROLE_SYSTEM_COLUMNHEADER : i32 = 25
comptime const A11Y_ROLE_SYSTEM_OUTLINE : i32 = 35
comptime const A11Y_ROLE_SYSTEM_OUTLINEITEM : i32 = 36
comptime const A11Y_ROLE_SYSTEM_SLIDER : i32 = 51
comptime const A11Y_ROLE_SYSTEM_PROGRESSBAR : i32 = 48
comptime const A11Y_ROLE_SYSTEM_SEPARATOR : i32 = 21
comptime const A11Y_ROLE_SYSTEM_IMAGE : i32 = 28
comptime const A11Y_ROLE_SYSTEM_GROUPING : i32 = 20
comptime const A11Y_ROLE_SYSTEM_PANE : i32 = 16
comptime const A11Y_ROLE_SYSTEM_DIALOG : i32 = 18
comptime const A11Y_ROLE_SYSTEM_ALERT : i32 = 8
comptime const A11Y_ROLE_SYSTEM_TOOLBAR : i32 = 22
comptime const A11Y_ROLE_SYSTEM_TOOLTIP : i32 = 13

comptime const A11Y_STATE_UNAVAILABLE : i32 = 0x00000001
comptime const A11Y_STATE_SELECTED : i32 = 0x00000002
comptime const A11Y_STATE_FOCUSED : i32 = 0x00000004
comptime const A11Y_STATE_PRESSED : i32 = 0x00000008
comptime const A11Y_STATE_CHECKED : i32 = 0x00000010
comptime const A11Y_STATE_READONLY : i32 = 0x00000040
comptime const A11Y_STATE_EXPANDED : i32 = 0x00000200
comptime const A11Y_STATE_BUSY : i32 = 0x00000800
comptime const A11Y_STATE_INVISIBLE : i32 = 0x00008000
comptime const A11Y_STATE_OFFSCREEN : i32 = 0x00010000
comptime const A11Y_STATE_FOCUSABLE : i32 = 0x00100000

comptime const A11Y_SELFLAG_TAKEFOCUS : i32 = 0x1
comptime const A11Y_SELFLAG_TAKESELECTION : i32 = 0x2
comptime const A11Y_SELFLAG_FOCUS : i32 = 0x4

comptime const A11Y_NAVDIR_UP : i32 = 1
comptime const A11Y_NAVDIR_DOWN : i32 = 2
comptime const A11Y_NAVDIR_NEXT : i32 = 5
comptime const A11Y_NAVDIR_PREVIOUS : i32 = 6
comptime const A11Y_NAVDIR_FIRSTCHILD : i32 = 7
comptime const A11Y_NAVDIR_LASTCHILD : i32 = 8

comptime const A11Y_COINIT_APARTMENTTHREADED : u32 = 0x2u32
comptime const A11Y_MAX_OBJECTS : size_t = 16u

// ---------------------------------------------------------------------------
// COM ABI structures and dynamic API binding
// ---------------------------------------------------------------------------

@repr("C")
struct Win32Variant {
    var vt : u16
    var r1 : u16
    var r2 : u16
    var r3 : u16
    var data : [16]u8
}

type Win32CoInitializeExFn = (reserved : *mut void, coinit : u32) => i32
type Win32LresultFromObjectFn = (riid : *mut Win32Guid, wParam : WPARAM, punk : *mut void) => LRESULT
type Win32SysAllocStringLenFn = (psz : *u16, len : u32) => *mut u16
type Win32AccessibleObjectFromWindowFn = (hwnd : window::HWND, id : u32, riid : *mut Win32Guid, ppv : *mut *mut void) => i32

@extern @stdcall @dllimport public func GetParent(hwnd : window::HWND) : window::HWND
@extern @stdcall @dllimport public func GetDesktopWindow() : window::HWND

@never_destructed var g_a11y_tried : bool = false
@never_destructed var g_a11y_ready : bool = false
@never_destructed var g_a11y_oleacc : HMODULE = null
@never_destructed var g_a11y_oleaut : HMODULE = null
@never_destructed var g_a11y_ole32 : HMODULE = null
@never_destructed var p_a11y_lresult : Win32LresultFromObjectFn = null
@never_destructed var p_a11y_sysalloc : Win32SysAllocStringLenFn = null
@never_destructed var p_a11y_coinit : Win32CoInitializeExFn = null
@never_destructed var p_a11y_access_obj : Win32AccessibleObjectFromWindowFn = null
@never_destructed var g_a11y_served : u32 = 0u32
@never_destructed var g_a11y_vtbl_ready : bool = false

func win32_a11y_iid(which : u32) : Win32Guid {
    unsafe {
        var g = zeroed<Win32Guid>()
        if(which == 0u32) {
            // IID_IAccessible {618736E0-3C3D-11CF-810C-00AA00389B71}
            g.data1 = 0x618736E0u32; g.data2 = 0x3C3Du16; g.data3 = 0x11CFu16
            g.data4[0] = 0x81u8; g.data4[1] = 0x0Cu8; g.data4[2] = 0x00u8; g.data4[3] = 0xAAu8
            g.data4[4] = 0x00u8; g.data4[5] = 0x38u8; g.data4[6] = 0x9Bu8; g.data4[7] = 0x71u8
        } else if(which == 1u32) {
            // IID_IDispatch {00020400-0000-0000-C000-000000000046}
            g.data1 = 0x00020400u32; g.data2 = 0x0000u16; g.data3 = 0x0000u16
            g.data4[0] = 0xC0u8; g.data4[1] = 0x00u8; g.data4[2] = 0x00u8; g.data4[3] = 0x00u8
            g.data4[4] = 0x00u8; g.data4[5] = 0x00u8; g.data4[6] = 0x00u8; g.data4[7] = 0x46u8
        } else {
            // IID_IUnknown {00000000-0000-0000-C000-000000000046}
            g.data1 = 0u32; g.data2 = 0u16; g.data3 = 0u16
            g.data4[0] = 0xC0u8; g.data4[1] = 0x00u8; g.data4[2] = 0x00u8; g.data4[3] = 0x00u8
            g.data4[4] = 0x00u8; g.data4[5] = 0x00u8; g.data4[6] = 0x00u8; g.data4[7] = 0x46u8
        }
        return g
    }
}

func win32_a11y_guid_equals(a : *mut Win32Guid, b : *mut Win32Guid) : bool {
    unsafe {
        if(a == null || b == null) { return false }
        if(a.data1 != b.data1 || a.data2 != b.data2 || a.data3 != b.data3) { return false }
        var i : size_t = 0u
        while(i < 8u) {
            if(a.data4[i] != b.data4[i]) { return false }
            i = i + 1u
        }
        return true
    }
}

// ---------------------------------------------------------------------------
// IAccessible vtable function pointer types (stdcall/Win64 ABI)
// ---------------------------------------------------------------------------

type Win32AccQueryInterfaceFn = (this : *mut void, riid : *mut Win32Guid, ppv : *mut *mut void) => i32
type Win32AccAddRefFn = (this : *mut void) => u32
type Win32AccReleaseFn = (this : *mut void) => u32
type Win32AccGetTypeInfoCountFn = (this : *mut void, pctinfo : *mut u32) => i32
type Win32AccGetTypeInfoFn = (this : *mut void, iTInfo : u32, lcid : u32, ppTInfo : *mut *mut void) => i32
type Win32AccGetIDsOfNamesFn = (this : *mut void, riid : *mut Win32Guid, rgszNames : *mut *mut u16, cNames : u32, lcid : u32, rgDispId : *mut i32) => i32
type Win32AccInvokeFn = (this : *mut void, dispIdMember : i32, riid : *mut Win32Guid, lcid : u32, wFlags : u16, pDispParams : *mut void, pVarResult : *mut void, pExcepInfo : *mut void, puArgErr : *mut u32) => i32
type Win32AccGetAccParentFn = (this : *mut void, ppdispParent : *mut *mut void) => i32
type Win32AccGetAccChildCountFn = (this : *mut void, pcountChildren : *mut i32) => i32
type Win32AccGetAccChildFn = (this : *mut void, varChild : *mut Win32Variant, ppdispChild : *mut *mut void) => i32
type Win32AccGetAccNameFn = (this : *mut void, varChild : *mut Win32Variant, pszName : *mut *mut u16) => i32
type Win32AccGetAccValueFn = (this : *mut void, varChild : *mut Win32Variant, pszValue : *mut *mut u16) => i32
type Win32AccGetAccDescriptionFn = (this : *mut void, varChild : *mut Win32Variant, pszDescription : *mut *mut u16) => i32
type Win32AccGetAccRoleFn = (this : *mut void, varChild : *mut Win32Variant, pvarRole : *mut Win32Variant) => i32
type Win32AccGetAccStateFn = (this : *mut void, varChild : *mut Win32Variant, pvarState : *mut Win32Variant) => i32
type Win32AccGetAccHelpFn = (this : *mut void, varChild : *mut Win32Variant, pszHelp : *mut *mut u16) => i32
type Win32AccGetAccHelpTopicFn = (this : *mut void, pszHelpFile : *mut *mut u16, varChild : *mut Win32Variant, pidTopic : *mut i32) => i32
type Win32AccGetAccKeyboardShortcutFn = (this : *mut void, varChild : *mut Win32Variant, pszKeyboardShortcut : *mut *mut u16) => i32
type Win32AccGetAccFocusFn = (this : *mut void, pvarChild : *mut Win32Variant) => i32
type Win32AccGetAccSelectionFn = (this : *mut void, pvarChildren : *mut Win32Variant) => i32
type Win32AccGetAccDefaultActionFn = (this : *mut void, varChild : *mut Win32Variant, pszDefaultAction : *mut *mut u16) => i32
type Win32AccSelectFn = (this : *mut void, flagsSelect : i32, varChild : *mut Win32Variant) => i32
type Win32AccLocationFn = (this : *mut void, pxLeft : *mut i32, pyTop : *mut i32, pcxWidth : *mut i32, pcyHeight : *mut i32, varChild : *mut Win32Variant) => i32
type Win32AccNavigateFn = (this : *mut void, navDir : i32, varStart : *mut Win32Variant, pvarEndUpAt : *mut Win32Variant) => i32
type Win32AccHitTestFn = (this : *mut void, xLeft : i32, yTop : i32, pvarChild : *mut Win32Variant) => i32
type Win32AccDoDefaultActionFn = (this : *mut void, varChild : *mut Win32Variant) => i32
type Win32AccPutAccNameFn = (this : *mut void, varChild : *mut Win32Variant, szName : *mut u16) => i32
type Win32AccPutAccValueFn = (this : *mut void, varChild : *mut Win32Variant, szValue : *mut u16) => i32

@repr("C")
struct Win32AccessibleVtbl {
    var query_interface : Win32AccQueryInterfaceFn
    var add_ref : Win32AccAddRefFn
    var release : Win32AccReleaseFn
    var get_type_info_count : Win32AccGetTypeInfoCountFn
    var get_type_info : Win32AccGetTypeInfoFn
    var get_ids_of_names : Win32AccGetIDsOfNamesFn
    var invoke : Win32AccInvokeFn
    var get_acc_parent : Win32AccGetAccParentFn
    var get_acc_child_count : Win32AccGetAccChildCountFn
    var get_acc_child : Win32AccGetAccChildFn
    var get_acc_name : Win32AccGetAccNameFn
    var get_acc_value : Win32AccGetAccValueFn
    var get_acc_description : Win32AccGetAccDescriptionFn
    var get_acc_role : Win32AccGetAccRoleFn
    var get_acc_state : Win32AccGetAccStateFn
    var get_acc_help : Win32AccGetAccHelpFn
    var get_acc_help_topic : Win32AccGetAccHelpTopicFn
    var get_acc_keyboard_shortcut : Win32AccGetAccKeyboardShortcutFn
    var get_acc_focus : Win32AccGetAccFocusFn
    var get_acc_selection : Win32AccGetAccSelectionFn
    var get_acc_default_action : Win32AccGetAccDefaultActionFn
    var acc_select : Win32AccSelectFn
    var acc_location : Win32AccLocationFn
    var acc_navigate : Win32AccNavigateFn
    var acc_hit_test : Win32AccHitTestFn
    var acc_do_default_action : Win32AccDoDefaultActionFn
    var put_acc_name : Win32AccPutAccNameFn
    var put_acc_value : Win32AccPutAccValueFn
}

unsafe impl Zeroable for Win32AccessibleVtbl { }

@repr("C")
struct Win32AccessibleObj {
    var vtbl : *mut Win32AccessibleVtbl
    var refs : i32
    var hwnd : window::HWND
    var host : *mut Win32Host
    var extra : *mut Win32ExtraWindow
    var is_extra : bool
    var child_count : i32
}

@never_destructed var g_a11y_vtbl : Win32AccessibleVtbl = zeroed<Win32AccessibleVtbl>()
@never_destructed var g_a11y_objects : [16]Win32AccessibleObj = zeroed<[16]Win32AccessibleObj>()

// ---------------------------------------------------------------------------
// Dynamic library / COM initialization
// ---------------------------------------------------------------------------

func win32_a11y_ensure() : bool {
    unsafe {
        if(g_a11y_tried) { return g_a11y_ready }
        g_a11y_tried = true
        var ha = LoadLibraryA("oleacc.dll\0" as *char)
        if(ha == null) { return false }
        var hl = LoadLibraryA("oleaut32.dll\0" as *char)
        if(hl == null) { var _f = FreeLibrary(ha); return false }
        var ho = LoadLibraryA("ole32.dll\0" as *char)
        if(ho == null) { var _f1 = FreeLibrary(ha); var _f2 = FreeLibrary(hl); return false }
        var lr = GetProcAddress(ha, "LresultFromObject\0" as *char) as Win32LresultFromObjectFn
        var ao = GetProcAddress(ha, "AccessibleObjectFromWindow\0" as *char) as Win32AccessibleObjectFromWindowFn
        var sa = GetProcAddress(hl, "SysAllocStringLen\0" as *char) as Win32SysAllocStringLenFn
        var ci = GetProcAddress(ho, "CoInitializeEx\0" as *char) as Win32CoInitializeExFn
        if(lr == null || ao == null || sa == null || ci == null) {
            var _f1 = FreeLibrary(ha); var _f2 = FreeLibrary(hl); var _f3 = FreeLibrary(ho)
            return false
        }
        // STA so cross-process COM calls into the provider are dispatched on
        // the UI thread that pumps messages. Already-initialized modes are
        // tolerated (RPC_E_CHANGED_MODE = 0x80010106).
        var hr = ci(null, A11Y_COINIT_APARTMENTTHREADED)
        if(hr != 0 && hr != 1 && (hr as u32) != 0x80010106u32) {
            var _f1 = FreeLibrary(ha); var _f2 = FreeLibrary(hl); var _f3 = FreeLibrary(ho)
            return false
        }
        g_a11y_oleacc = ha
        g_a11y_oleaut = hl
        g_a11y_ole32 = ho
        p_a11y_lresult = lr
        p_a11y_access_obj = ao
        p_a11y_sysalloc = sa
        p_a11y_coinit = ci
        g_a11y_ready = true
        return true
    }
}

func win32_a11y_ensure_vtbl() {
    unsafe {
        if(g_a11y_vtbl_ready) { return }
        g_a11y_vtbl.query_interface = win32_acc_query_interface as Win32AccQueryInterfaceFn
        g_a11y_vtbl.add_ref = win32_acc_add_ref as Win32AccAddRefFn
        g_a11y_vtbl.release = win32_acc_release as Win32AccReleaseFn
        g_a11y_vtbl.get_type_info_count = win32_acc_get_type_info_count as Win32AccGetTypeInfoCountFn
        g_a11y_vtbl.get_type_info = win32_acc_get_type_info as Win32AccGetTypeInfoFn
        g_a11y_vtbl.get_ids_of_names = win32_acc_get_ids_of_names as Win32AccGetIDsOfNamesFn
        g_a11y_vtbl.invoke = win32_acc_invoke as Win32AccInvokeFn
        g_a11y_vtbl.get_acc_parent = win32_acc_get_parent as Win32AccGetAccParentFn
        g_a11y_vtbl.get_acc_child_count = win32_acc_child_count as Win32AccGetAccChildCountFn
        g_a11y_vtbl.get_acc_child = win32_acc_get_child as Win32AccGetAccChildFn
        g_a11y_vtbl.get_acc_name = win32_acc_get_name as Win32AccGetAccNameFn
        g_a11y_vtbl.get_acc_value = win32_acc_get_value as Win32AccGetAccValueFn
        g_a11y_vtbl.get_acc_description = win32_acc_get_description as Win32AccGetAccDescriptionFn
        g_a11y_vtbl.get_acc_role = win32_acc_get_role as Win32AccGetAccRoleFn
        g_a11y_vtbl.get_acc_state = win32_acc_get_state as Win32AccGetAccStateFn
        g_a11y_vtbl.get_acc_help = win32_acc_get_help as Win32AccGetAccHelpFn
        g_a11y_vtbl.get_acc_help_topic = win32_acc_get_help_topic as Win32AccGetAccHelpTopicFn
        g_a11y_vtbl.get_acc_keyboard_shortcut = win32_acc_get_keyboard_shortcut as Win32AccGetAccKeyboardShortcutFn
        g_a11y_vtbl.get_acc_focus = win32_acc_get_focus as Win32AccGetAccFocusFn
        g_a11y_vtbl.get_acc_selection = win32_acc_get_selection as Win32AccGetAccSelectionFn
        g_a11y_vtbl.get_acc_default_action = win32_acc_get_default_action as Win32AccGetAccDefaultActionFn
        g_a11y_vtbl.acc_select = win32_acc_select as Win32AccSelectFn
        g_a11y_vtbl.acc_location = win32_acc_location as Win32AccLocationFn
        g_a11y_vtbl.acc_navigate = win32_acc_navigate as Win32AccNavigateFn
        g_a11y_vtbl.acc_hit_test = win32_acc_hit_test as Win32AccHitTestFn
        g_a11y_vtbl.acc_do_default_action = win32_acc_do_default_action as Win32AccDoDefaultActionFn
        g_a11y_vtbl.put_acc_name = win32_acc_put_name as Win32AccPutAccNameFn
        g_a11y_vtbl.put_acc_value = win32_acc_put_value as Win32AccPutAccValueFn
        g_a11y_vtbl_ready = true
    }
}

public func win32_a11y_init() {
    var _r = win32_a11y_ensure()
    win32_a11y_ensure_vtbl()
}

public func win32_a11y_available() : bool {
    if(!win32_a11y_ensure()) { return false }
    win32_a11y_ensure_vtbl()
    return true
}

public func win32_a11y_served_count() : u32 {
    unsafe { return g_a11y_served }
}

// ---------------------------------------------------------------------------
// Semantic tree helpers
// ---------------------------------------------------------------------------

func win32_a11y_text(n : &ui_internal::SemanticsNode) : string_view {
    if(n.semantics.label.size() > 0u) { return n.semantics.label }
    if(n.semantics.value.size() > 0u) { return n.semantics.value }
    if(n.semantics.alt.size() > 0u) { return n.semantics.alt }
    if(n.semantics.description.size() > 0u) { return n.semantics.description }
    return ""
}

func win32_a11y_name_of(n : &ui_internal::SemanticsNode) : string_view {
    var t = win32_a11y_text(n)
    if(t.size() > 0u) { return t }
    if(n.test_id.size() > 0u) { return n.test_id }
    return ui_internal::semantics_role_name(n.semantics.role)
}

func win32_a11y_included(n : &ui_internal::SemanticsNode) : bool {
    var r = n.semantics.role
    if(n.focusable) { return true }
    if(!n.semantics.states.hidden) {
        if(r == Role.Button || r == Role.Checkbox || r == Role.Radio || r == Role.Switch ||
           r == Role.Slider || r == Role.TextField || r == Role.MultilineTextField ||
           r == Role.Combobox || r == Role.Spinbutton || r == Role.SearchBox ||
           r == Role.Link || r == Role.Tab || r == Role.MenuItem || r == Role.MenuButton ||
           r == Role.TreeItem || r == Role.Option || r == Role.ListItem || r == Role.Row) {
            return true
        }
    }
    if(win32_a11y_text(n).size() > 0u) { return true }
    if(r == Role.ProgressBar || r == Role.Separator || r == Role.Image) { return true }
    return false
}

func win32_a11y_msaa_role(n : &ui_internal::SemanticsNode) : i32 {
    var r = n.semantics.role
    switch(r) {
        Role.Link => { return A11Y_ROLE_SYSTEM_LINK }
        Role.MenuItem => { return A11Y_ROLE_SYSTEM_MENUITEM }
        Role.MenuButton, Role.Option => { return A11Y_ROLE_SYSTEM_PUSHBUTTON }
        Role.Tab => { return A11Y_ROLE_SYSTEM_PAGETAB }
        Role.ListItem, Role.Row => { return A11Y_ROLE_SYSTEM_LISTITEM }
        Role.TreeItem => { return A11Y_ROLE_SYSTEM_OUTLINEITEM }
        Role.Button, Role.Menu => { return A11Y_ROLE_SYSTEM_PUSHBUTTON }
        Role.Checkbox, Role.Switch => { return A11Y_ROLE_SYSTEM_CHECKBUTTON }
        Role.Radio => { return A11Y_ROLE_SYSTEM_RADIOBUTTON }
        Role.Combobox => { return A11Y_ROLE_SYSTEM_COMBOBOX }
        Role.TextField, Role.MultilineTextField, Role.SearchBox, Role.Spinbutton => { return A11Y_ROLE_SYSTEM_TEXT }
        Role.Slider => { return A11Y_ROLE_SYSTEM_SLIDER }
        Role.Heading, Role.Text, Role.Label, Role.Status => { return A11Y_ROLE_SYSTEM_STATICTEXT }
        Role.ProgressBar => { return A11Y_ROLE_SYSTEM_PROGRESSBAR }
        Role.Separator => { return A11Y_ROLE_SYSTEM_SEPARATOR }
        Role.Image => { return A11Y_ROLE_SYSTEM_IMAGE }
        Role.List, Role.Listbox => { return A11Y_ROLE_SYSTEM_LIST }
        Role.Table, Role.Grid => { return A11Y_ROLE_SYSTEM_TABLE }
        Role.Cell => { return A11Y_ROLE_SYSTEM_CELL }
        Role.ColumnHeader => { return A11Y_ROLE_SYSTEM_COLUMNHEADER }
        Role.Tree => { return A11Y_ROLE_SYSTEM_OUTLINE }
        Role.TabList => { return A11Y_ROLE_SYSTEM_PAGETABLIST }
        Role.TabPanel => { return A11Y_ROLE_SYSTEM_PANE }
        Role.MenuBar => { return A11Y_ROLE_SYSTEM_MENUBAR }
        Role.Toolbar => { return A11Y_ROLE_SYSTEM_TOOLBAR }
        Role.Dialog, Role.AlertDialog => { return A11Y_ROLE_SYSTEM_DIALOG }
        Role.Alert => { return A11Y_ROLE_SYSTEM_ALERT }
        Role.Tooltip => { return A11Y_ROLE_SYSTEM_TOOLTIP }
        Role.ScrollView => { return A11Y_ROLE_SYSTEM_PANE }
        default => { return A11Y_ROLE_SYSTEM_GROUPING }
    }
    return A11Y_ROLE_SYSTEM_GROUPING
}

func win32_a11y_msaa_state(n : &ui_internal::SemanticsNode) : i32 {
    var st : i32 = 0
    var s = n.semantics.states
    if(s.focusable && !s.disabled) { st = st | A11Y_STATE_FOCUSABLE }
    if(s.focused) { st = st | A11Y_STATE_FOCUSED }
    if(s.disabled) { st = st | A11Y_STATE_UNAVAILABLE }
    if(s.checked) { st = st | A11Y_STATE_CHECKED }
    if(s.selected) { st = st | A11Y_STATE_SELECTED }
    if(s.expanded) { st = st | A11Y_STATE_EXPANDED }
    if(s.pressed) { st = st | A11Y_STATE_PRESSED }
    if(s.readonly) { st = st | A11Y_STATE_READONLY }
    if(s.busy) { st = st | A11Y_STATE_BUSY }
    if(s.hidden) { st = st | A11Y_STATE_INVISIBLE }
    if(n.clipped) { st = st | A11Y_STATE_OFFSCREEN }
    return st
}

func win32_a11y_press_role(r : Role) : bool {
    switch(r) {
        Role.Button, Role.Link, Role.Checkbox, Role.Radio, Role.Switch,
        Role.MenuItem, Role.MenuButton, Role.Option, Role.Tab,
        Role.TreeItem, Role.ListItem, Role.Row => { return true }
        default => { }
    }
    return false
}

func win32_a11y_default_action_of(n : &ui_internal::SemanticsNode) : string_view {
    if(n.semantics.states.disabled) { return "" }
    var r = n.semantics.role
    if(n.semantics.actions.press && win32_a11y_press_role(r)) {
        if(r == Role.Checkbox || r == Role.Radio || r == Role.Switch) { return "Toggle" }
        return "Press"
    }
    if(n.focusable && n.semantics.actions.focus) { return "Focus" }
    return ""
}

func win32_a11y_live(obj : *mut Win32AccessibleObj) : bool {
    unsafe {
        if(obj == null || obj.hwnd == null || obj.host == null) { return false }
        return IsWindow(obj.hwnd) != 0
    }
}

func win32_a11y_obj_tree(obj : *mut Win32AccessibleObj) : *mut ui_internal::SemanticsTree {
    unsafe {
        if(!win32_a11y_live(obj)) { return null }
        if(obj.is_extra) {
            if(obj.extra == null) { return null }
            return &raw mut obj.extra.tree
        }
        var hp = obj.host
        return &raw mut hp.tree
    }
}

func win32_a11y_tree_count(tree : *mut ui_internal::SemanticsTree) : u32 {
    unsafe {
        if(tree == null) { return 0u32 }
        return ui_internal::semantics_count(unsafe(&*tree))
    }
}

func win32_a11y_tree_node(tree : *mut ui_internal::SemanticsTree, i : u32) : ui_internal::SemanticsNode {
    unsafe {
        return ui_internal::semantics_node_at(unsafe(&*tree), i)
    }
}

func win32_a11y_obj_state(obj : *mut Win32AccessibleObj) : *mut HeadlessState {
    unsafe {
        if(!win32_a11y_live(obj)) { return null }
        if(obj.is_extra) {
            if(obj.extra == null) { return null }
            return &raw mut obj.extra.state
        }
        return &raw mut obj.host.state
    }
}

func win32_a11y_obj_window_id(obj : *mut Win32AccessibleObj) : WindowId {
    unsafe {
        if(obj == null || obj.host == null) { return zeroed<WindowId>() }
        if(obj.is_extra && obj.extra != null) { return obj.extra.id }
        return obj.host.primary
    }
}

func win32_a11y_obj_scale(obj : *mut Win32AccessibleObj) : float {
    unsafe {
        if(!win32_a11y_live(obj)) { return 1.0f }
        if(obj.is_extra && obj.extra != null) {
            if(obj.extra.scale > 0.0f) { return obj.extra.scale }
            return 1.0f
        }
        if(obj.host.scale > 0.0f) { return obj.host.scale }
        return 1.0f
    }
}

func win32_a11y_obj_title(obj : *mut Win32AccessibleObj) : string_view {
    unsafe {
        if(!win32_a11y_live(obj)) { return "" }
        if(obj.is_extra && obj.extra != null) { return obj.extra.title.to_view() }
        return obj.host.options.title
    }
}

func win32_a11y_count(obj : *mut Win32AccessibleObj) : u32 {
    unsafe {
        var tree = win32_a11y_obj_tree(obj)
        if(tree == null) { return 0u32 }
        var n = win32_a11y_tree_count(tree)
        var i : u32 = 0u32
        var count : u32 = 0u32
        while(i < n) {
            var node = win32_a11y_tree_node(tree, i)
            if(win32_a11y_included(&node)) { count = count + 1u32 }
            i = i + 1u32
        }
        return count
    }
}

func win32_a11y_find_node(obj : *mut Win32AccessibleObj, child : i32) : Option<ui_internal::SemanticsNode> {
    unsafe {
        if(child <= 0) { return Option.None<ui_internal::SemanticsNode>() }
        var tree = win32_a11y_obj_tree(obj)
        if(tree == null) { return Option.None<ui_internal::SemanticsNode>() }
        var n = win32_a11y_tree_count(tree)
        var i : u32 = 0u32
        var ordinal : i32 = 0i32
        while(i < n) {
            var node = win32_a11y_tree_node(tree, i)
            if(win32_a11y_included(&node)) {
                ordinal = ordinal + 1i32
                if(ordinal == child) { return Option.Some<ui_internal::SemanticsNode>(node) }
            }
            i = i + 1u32
        }
        return Option.None<ui_internal::SemanticsNode>()
    }
}

func win32_a11y_child_of(v : *mut Win32Variant) : i32 {
    unsafe {
        if(v == null) { return 0 }
        if(v.vt == A11Y_VT_I4) {
            var p = &raw mut v.data[0] as *mut i32
            return p[0]
        }
        if(v.vt == A11Y_VT_EMPTY || v.vt == 1u16) { return 0 }
        return -1
    }
}

func win32_a11y_set_i4(v : *mut Win32Variant, val : i32) {
    unsafe {
        if(v == null) { return }
        v[0] = zeroed<Win32Variant>()
        v.vt = A11Y_VT_I4
        var p = &raw mut v.data[0] as *mut i32
        p[0] = val
    }
}

func win32_a11y_set_empty(v : *mut Win32Variant) {
    unsafe {
        if(v == null) { return }
        v[0] = zeroed<Win32Variant>()
        v.vt = A11Y_VT_EMPTY
    }
}

func win32_a11y_bstr(out : *mut *mut u16, view : string_view) : i32 {
    unsafe {
        if(out == null) { return A11Y_E_INVALIDARG }
        out[0] = null
        if(p_a11y_sysalloc == null) { return A11Y_E_NOTIMPL }
        if(view.size() == 0u) {
            var empty : u16 = 0u16
            var bse = p_a11y_sysalloc(&raw mut empty, 0u32)
            if(bse == null) { return A11Y_E_OUTOFMEMORY }
            out[0] = bse
            return A11Y_S_OK
        }
        var needed = MultiByteToWideChar(65001u32, 0u32, view.data(), view.size() as int, null, 0)
        if(needed <= 0) { return A11Y_E_INVALIDARG }
        var bs : *mut u16 = null
        if(needed <= 1024) {
            var wbuf : [1024]ushort
            var units = MultiByteToWideChar(65001u32, 0u32, view.data(), view.size() as int, &raw mut wbuf[0], 1024)
            if(units != needed) { return A11Y_E_INVALIDARG }
            bs = p_a11y_sysalloc(&raw mut wbuf[0] as *u16, units as u32)
        } else {
            var tmp = vector<ushort>()
            tmp.resize(needed as size_t)
            var units2 = MultiByteToWideChar(65001u32, 0u32, view.data(), view.size() as int, tmp.mutable_data(), needed)
            if(units2 != needed) { return A11Y_E_INVALIDARG }
            bs = p_a11y_sysalloc(tmp.mutable_data() as *u16, units2 as u32)
        }
        if(bs == null) { return A11Y_E_OUTOFMEMORY }
        out[0] = bs
        return A11Y_S_OK
    }
}

func win32_a11y_focus_node(obj : *mut Win32AccessibleObj, child : i32) : bool {
    unsafe {
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return false }
        var Some(node) = found else return false
        if(!node.focusable || node.semantics.states.disabled) { return false }
        var hp = obj.host
        if(hp == null || IsWindow(obj.hwnd) == 0) { return false }
        var st = win32_a11y_obj_state(obj)
        var tree = win32_a11y_obj_tree(obj)
        if(st == null || tree == null) { return false }
        var wid = win32_a11y_obj_window_id(obj)
        win32_host_bind_ctx_window(hp, st, wid)
        ui_ctx_set_focus(&mut hp.ctx, Option.Some<Key>(node.key))
        st.focus_key = Option.Some<Key>(node.key)
        win32_host_store_ctx_window(hp, st, wid)
        st.dirty = true
        // Update the already-published tree immediately so accFocus/accState
        // reflect the new focus even before the next paint rebuilds it.
        tree.focused_key = Option.Some<Key>(node.key)
        var n = win32_a11y_tree_count(tree)
        var i : u32 = 0u32
        while(i < n) {
            var cur = win32_a11y_tree_node(tree, i)
            var want = cur.key.equals_key(node.key)
            if(cur.semantics.states.focused != want) {
                cur.semantics.states.focused = want
                tree.nodes.get_ptr(i as size_t)[0] = cur
            }
            i = i + 1u32
        }
        if(obj.is_extra && obj.extra != null) { obj.extra.force_full = true }
        else { hp.force_full_present = true }
        win32_invalidate_window(hp, wid)
        return true
    }
}

func win32_a11y_focused_child(tree : *mut ui_internal::SemanticsTree) : i32 {
    unsafe {
        if(tree == null) { return 0 }
        var n = win32_a11y_tree_count(tree)
        var i : u32 = 0u32
        var ordinal : i32 = 0i32
        while(i < n) {
            var node = win32_a11y_tree_node(tree, i)
            if(win32_a11y_included(&node)) {
                ordinal = ordinal + 1i32
                if(node.semantics.states.focused) { return ordinal }
            }
            i = i + 1u32
        }
        return 0
    }
}

func win32_a11y_activate_node(obj : *mut Win32AccessibleObj, child : i32) : i32 {
    unsafe {
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        if(!node.semantics.actions.press) { return A11Y_S_FALSE }
        var hp = obj.host
        if(hp == null || IsWindow(obj.hwnd) == 0) { return A11Y_S_FALSE }
        var st = win32_a11y_obj_state(obj)
        if(st == null) { return A11Y_S_FALSE }
        var wid = win32_a11y_obj_window_id(obj)
        var cx = node.bounds.x + node.bounds.w * 0.5f
        var cy = node.bounds.y + node.bounds.h * 0.5f
        var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
        win32_host_bind_ctx_window(hp, st, wid)
        var down = headless_event_base(EventKind.Press, cx, cy, mods)
        down.window = wid
        down.pointer_button = 1u8
        down.payload = Payload.Pointer(PointerPayload {
            button : 1u8, press_count : 1u8, pointer_kind : 1u8,
            pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
        })
        var _dr = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut down)
        win32_host_store_ctx_window(hp, st, wid)
        var up = headless_event_base(EventKind.Release, cx, cy, mods)
        up.window = wid
        up.pointer_button = 1u8
        up.payload = Payload.Pointer(PointerPayload {
            button : 1u8, press_count : 1u8, pointer_kind : 1u8,
            pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
        })
        var _ur = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut up)
        win32_host_store_ctx_window(hp, st, wid)
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { st.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        st.dirty = true
        st.frame_requested = true
        if(obj.is_extra && obj.extra != null) { obj.extra.force_full = true }
        else { hp.force_full_present = true }
        win32_invalidate_window(hp, wid)
        return A11Y_S_OK
    }
}

// ---------------------------------------------------------------------------
// IUnknown / IDispatch
// ---------------------------------------------------------------------------

func win32_acc_query_interface(this : *mut void, riid : *mut Win32Guid, ppv : *mut *mut void) : i32 {
    unsafe {
        if(ppv == null || riid == null) { return A11Y_E_INVALIDARG }
        ppv[0] = null
        var iid_acc = win32_a11y_iid(0u32)
        var iid_disp = win32_a11y_iid(1u32)
        var iid_unk = win32_a11y_iid(2u32)
        if(win32_a11y_guid_equals(riid, &raw mut iid_acc) ||
           win32_a11y_guid_equals(riid, &raw mut iid_disp) ||
           win32_a11y_guid_equals(riid, &raw mut iid_unk)) {
            var _r = win32_acc_add_ref(this)
            ppv[0] = this
            return A11Y_S_OK
        }
        return A11Y_E_NOINTERFACE
    }
}

func win32_acc_add_ref(this : *mut void) : u32 {
    unsafe {
        var obj = this as *mut Win32AccessibleObj
        if(obj == null) { return 0u32 }
        if(obj.refs < 1i32) { obj.refs = 1i32 } else { obj.refs = obj.refs + 1i32 }
        return obj.refs as u32
    }
}

func win32_acc_release(this : *mut void) : u32 {
    unsafe {
        var obj = this as *mut Win32AccessibleObj
        if(obj == null) { return 0u32 }
        if(obj.refs > 0i32) { obj.refs = obj.refs - 1i32 }
        return obj.refs as u32
    }
}

func win32_acc_get_type_info_count(this : *mut void, pctinfo : *mut u32) : i32 {
    unsafe { if(pctinfo == null) { return A11Y_E_INVALIDARG }; pctinfo[0] = 0u32; return A11Y_S_OK }
}
func win32_acc_get_type_info(this : *mut void, iTInfo : u32, lcid : u32, ppTInfo : *mut *mut void) : i32 { return A11Y_E_NOTIMPL }
func win32_acc_get_ids_of_names(this : *mut void, riid : *mut Win32Guid, rgszNames : *mut *mut u16, cNames : u32, lcid : u32, rgDispId : *mut i32) : i32 {
    return A11Y_DISP_E_UNKNOWNNAME
}
func win32_acc_invoke(this : *mut void, dispIdMember : i32, riid : *mut Win32Guid, lcid : u32, wFlags : u16, pDispParams : *mut void, pVarResult : *mut void, pExcepInfo : *mut void, puArgErr : *mut u32) : i32 {
    return A11Y_DISP_E_MEMBERNOTFOUND
}

// ---------------------------------------------------------------------------
// IAccessible
// ---------------------------------------------------------------------------

func win32_acc_get_parent(this : *mut void, ppdispParent : *mut *mut void) : i32 {
    unsafe {
        if(ppdispParent == null) { return A11Y_E_INVALIDARG }
        ppdispParent[0] = null
        var obj = this as *mut Win32AccessibleObj
        if(!win32_a11y_live(obj) || p_a11y_access_obj == null) { return A11Y_S_FALSE }
        var parent = GetParent(obj.hwnd)
        if(parent == null) { parent = GetDesktopWindow() }
        if(parent == null || parent == obj.hwnd) { return A11Y_S_FALSE }
        var iid = win32_a11y_iid(0u32)
        var ppv : *mut void = null
        var hr = p_a11y_access_obj(parent, WIN32_OBJID_CLIENT, &raw mut iid, &raw mut ppv)
        if(hr != 0 || ppv == null) {
            // Non-client/desktop windows may only provide OBJID_WINDOW (0).
            hr = p_a11y_access_obj(parent, 0u32, &raw mut iid, &raw mut ppv)
        }
        if(hr != 0 || ppv == null) { return A11Y_S_FALSE }
        ppdispParent[0] = ppv
        return A11Y_S_OK
    }
}

func win32_acc_child_count(this : *mut void, pcountChildren : *mut i32) : i32 {
    unsafe {
        if(pcountChildren == null) { return A11Y_E_INVALIDARG }
        var obj = this as *mut Win32AccessibleObj
        var c = win32_a11y_count(obj) as i32
        obj.child_count = c
        pcountChildren[0] = c
        return A11Y_S_OK
    }
}

func win32_acc_get_child(this : *mut void, varChild : *mut Win32Variant, ppdispChild : *mut *mut void) : i32 {
    unsafe {
        if(ppdispChild == null) { return A11Y_E_INVALIDARG }
        ppdispChild[0] = null
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) { return A11Y_E_INVALIDARG }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        // Simple element child: clients use the parent IAccessible + child id.
        return A11Y_S_FALSE
    }
}

func win32_acc_get_name(this : *mut void, varChild : *mut Win32Variant, pszName : *mut *mut u16) : i32 {
    unsafe {
        if(pszName == null) { return A11Y_E_INVALIDARG }
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) {
            return win32_a11y_bstr(pszName, win32_a11y_obj_title(obj))
        }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        return win32_a11y_bstr(pszName, win32_a11y_name_of(&node))
    }
}

func win32_acc_get_value(this : *mut void, varChild : *mut Win32Variant, pszValue : *mut *mut u16) : i32 {
    unsafe {
        if(pszValue == null) { return A11Y_E_INVALIDARG }
        pszValue[0] = null
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) { return A11Y_S_FALSE }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        if(node.semantics.value.size() == 0u) { return A11Y_S_FALSE }
        return win32_a11y_bstr(pszValue, node.semantics.value)
    }
}

func win32_acc_get_description(this : *mut void, varChild : *mut Win32Variant, pszDescription : *mut *mut u16) : i32 {
    unsafe {
        if(pszDescription == null) { return A11Y_E_INVALIDARG }
        pszDescription[0] = null
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) { return A11Y_S_FALSE }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        if(node.semantics.description.size() > 0u) { return win32_a11y_bstr(pszDescription, node.semantics.description) }
        if(node.semantics.error.size() > 0u) { return win32_a11y_bstr(pszDescription, node.semantics.error) }
        if(node.semantics.placeholder.size() > 0u) { return win32_a11y_bstr(pszDescription, node.semantics.placeholder) }
        return A11Y_S_FALSE
    }
}

func win32_acc_get_role(this : *mut void, varChild : *mut Win32Variant, pvarRole : *mut Win32Variant) : i32 {
    unsafe {
        if(pvarRole == null) { return A11Y_E_INVALIDARG }
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) {
            win32_a11y_set_i4(pvarRole, A11Y_ROLE_SYSTEM_CLIENT)
            return A11Y_S_OK
        }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        win32_a11y_set_i4(pvarRole, win32_a11y_msaa_role(&node))
        return A11Y_S_OK
    }
}

func win32_acc_get_state(this : *mut void, varChild : *mut Win32Variant, pvarState : *mut Win32Variant) : i32 {
    unsafe {
        if(pvarState == null) { return A11Y_E_INVALIDARG }
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) {
            var st : i32 = A11Y_STATE_FOCUSABLE
            if(win32_a11y_live(obj) && obj.host.focused) { st = st | A11Y_STATE_FOCUSED }
            win32_a11y_set_i4(pvarState, st)
            return A11Y_S_OK
        }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        win32_a11y_set_i4(pvarState, win32_a11y_msaa_state(&node))
        return A11Y_S_OK
    }
}

func win32_acc_get_help(this : *mut void, varChild : *mut Win32Variant, pszHelp : *mut *mut u16) : i32 {
    unsafe { if(pszHelp == null) { return A11Y_E_INVALIDARG }; pszHelp[0] = null; return A11Y_S_FALSE }
}
func win32_acc_get_help_topic(this : *mut void, pszHelpFile : *mut *mut u16, varChild : *mut Win32Variant, pidTopic : *mut i32) : i32 {
    return A11Y_E_NOTIMPL
}
func win32_acc_get_keyboard_shortcut(this : *mut void, varChild : *mut Win32Variant, pszKeyboardShortcut : *mut *mut u16) : i32 {
    unsafe { if(pszKeyboardShortcut == null) { return A11Y_E_INVALIDARG }; pszKeyboardShortcut[0] = null; return A11Y_S_FALSE }
}

func win32_acc_get_focus(this : *mut void, pvarChild : *mut Win32Variant) : i32 {
    unsafe {
        if(pvarChild == null) { return A11Y_E_INVALIDARG }
        var obj = this as *mut Win32AccessibleObj
        var tree = win32_a11y_obj_tree(obj)
        var child = win32_a11y_focused_child(tree)
        if(child > 0) {
            win32_a11y_set_i4(pvarChild, child)
            return A11Y_S_OK
        }
        win32_a11y_set_empty(pvarChild)
        return A11Y_S_FALSE
    }
}

func win32_acc_get_selection(this : *mut void, pvarChildren : *mut Win32Variant) : i32 {
    unsafe {
        if(pvarChildren == null) { return A11Y_E_INVALIDARG }
        win32_a11y_set_empty(pvarChildren)
        return A11Y_S_FALSE
    }
}

func win32_acc_get_default_action(this : *mut void, varChild : *mut Win32Variant, pszDefaultAction : *mut *mut u16) : i32 {
    unsafe {
        if(pszDefaultAction == null) { return A11Y_E_INVALIDARG }
        pszDefaultAction[0] = null
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) { return A11Y_S_FALSE }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        var act = win32_a11y_default_action_of(&node)
        if(act.size() == 0u) { return A11Y_S_FALSE }
        return win32_a11y_bstr(pszDefaultAction, act)
    }
}

func win32_acc_select(this : *mut void, flagsSelect : i32, varChild : *mut Win32Variant) : i32 {
    unsafe {
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) {
            if((flagsSelect & A11Y_SELFLAG_TAKEFOCUS) != 0) {
                if(win32_a11y_live(obj)) {
                    win32_host_focus_window(obj.host, win32_a11y_obj_window_id(obj))
                }
                return A11Y_S_OK
            }
            return A11Y_S_FALSE
        }
        if((flagsSelect & (A11Y_SELFLAG_TAKEFOCUS | A11Y_SELFLAG_FOCUS)) != 0) {
            if(win32_a11y_focus_node(obj, child)) { return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        if((flagsSelect & (A11Y_SELFLAG_TAKESELECTION | 0x8)) != 0) {
            if(node.focusable && !node.semantics.states.disabled) { return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        return A11Y_S_FALSE
    }
}

func win32_acc_location(this : *mut void, pxLeft : *mut i32, pyTop : *mut i32, pcxWidth : *mut i32, pcyHeight : *mut i32, varChild : *mut Win32Variant) : i32 {
    unsafe {
        var obj = this as *mut Win32AccessibleObj
        if(obj == null || obj.hwnd == null || IsWindow(obj.hwnd) == 0) { return A11Y_E_INVALIDARG }
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        var left : i32 = 0i32
        var top : i32 = 0i32
        var width : i32 = 0i32
        var height : i32 = 0i32
        var origin = window::POINT { x : 0, y : 0 }
        var ok = ClientToScreen(obj.hwnd, &raw mut origin)
        if(ok == 0) { return A11Y_E_INVALIDARG }
        if(child == 0) {
            var rc = zeroed<window::RECT>()
            if(GetClientRect(obj.hwnd, &raw mut rc) == 0) { return A11Y_E_INVALIDARG }
            left = origin.x
            top = origin.y
            width = rc.right - rc.left
            height = rc.bottom - rc.top
        } else {
            var found = win32_a11y_find_node(obj, child)
            if(found.is_none()) { return A11Y_E_INVALIDARG }
            var Some(node) = found else return A11Y_E_INVALIDARG
            var sc = win32_a11y_obj_scale(obj)
            left = origin.x + (node.bounds.x * sc) as i32
            top = origin.y + (node.bounds.y * sc) as i32
            width = (node.bounds.w * sc) as i32
            height = (node.bounds.h * sc) as i32
        }
        if(pxLeft != null) { pxLeft[0] = left }
        if(pyTop != null) { pyTop[0] = top }
        if(pcxWidth != null) { pcxWidth[0] = width }
        if(pcyHeight != null) { pcyHeight[0] = height }
        return A11Y_S_OK
    }
}

func win32_acc_navigate(this : *mut void, navDir : i32, varStart : *mut Win32Variant, pvarEndUpAt : *mut Win32Variant) : i32 {
    unsafe {
        if(pvarEndUpAt == null) { return A11Y_E_INVALIDARG }
        win32_a11y_set_empty(pvarEndUpAt)
        var obj = this as *mut Win32AccessibleObj
        var start = win32_a11y_child_of(varStart)
        if(start < 0) { return A11Y_E_INVALIDARG }
        var count = win32_a11y_count(obj) as i32
        if(navDir == A11Y_NAVDIR_UP) {
            if(start > 0) { win32_a11y_set_i4(pvarEndUpAt, 0); return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        if(navDir == A11Y_NAVDIR_FIRSTCHILD || navDir == A11Y_NAVDIR_DOWN) {
            if(start == 0 && count > 0) { win32_a11y_set_i4(pvarEndUpAt, 1); return A11Y_S_OK }
            if(start > 0 && navDir == A11Y_NAVDIR_DOWN) { win32_a11y_set_i4(pvarEndUpAt, start); return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        if(navDir == A11Y_NAVDIR_LASTCHILD) {
            if(start == 0 && count > 0) { win32_a11y_set_i4(pvarEndUpAt, count); return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        if(navDir == A11Y_NAVDIR_NEXT) {
            if(start >= 0 && start < count) { win32_a11y_set_i4(pvarEndUpAt, start + 1); return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        if(navDir == A11Y_NAVDIR_PREVIOUS) {
            if(start > 0 && start <= count) { win32_a11y_set_i4(pvarEndUpAt, start - 1); return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        return A11Y_S_FALSE
    }
}

func win32_acc_hit_test(this : *mut void, xLeft : i32, yTop : i32, pvarChild : *mut Win32Variant) : i32 {
    unsafe {
        if(pvarChild == null) { return A11Y_E_INVALIDARG }
        var obj = this as *mut Win32AccessibleObj
        if(obj == null || obj.hwnd == null || IsWindow(obj.hwnd) == 0) { return A11Y_E_INVALIDARG }
        var pt = window::POINT { x : xLeft as i32, y : yTop as i32 }
        var ok = ScreenToClient(obj.hwnd, &raw mut pt)
        if(ok == 0) { win32_a11y_set_i4(pvarChild, 0); return A11Y_S_FALSE }
        var sc = win32_a11y_obj_scale(obj)
        var lx = (pt.x as float) / sc
        var ly = (pt.y as float) / sc
        var tree = win32_a11y_obj_tree(obj)
        if(tree != null) {
            var n = win32_a11y_tree_count(tree)
            var i : u32 = 0u32
            var ordinal : i32 = 0i32
            var best : i32 = 0i32
            while(i < n) {
                var node = win32_a11y_tree_node(tree, i)
                if(win32_a11y_included(&node)) {
                    ordinal = ordinal + 1i32
                    var b = node.bounds
                    if(lx >= b.x && ly >= b.y && lx < b.x + b.w && ly < b.y + b.h) {
                        best = ordinal
                    }
                }
                i = i + 1u32
            }
            win32_a11y_set_i4(pvarChild, best)
            return A11Y_S_OK
        }
        win32_a11y_set_i4(pvarChild, 0)
        return A11Y_S_OK
    }
}

func win32_acc_do_default_action(this : *mut void, varChild : *mut Win32Variant) : i32 {
    unsafe {
        var obj = this as *mut Win32AccessibleObj
        var child = win32_a11y_child_of(varChild)
        if(child < 0) { return A11Y_E_INVALIDARG }
        if(child == 0) { return A11Y_S_FALSE }
        var found = win32_a11y_find_node(obj, child)
        if(found.is_none()) { return A11Y_E_INVALIDARG }
        var Some(node) = found else return A11Y_E_INVALIDARG
        var act = win32_a11y_default_action_of(&node)
        if(act.size() == 0u) { return A11Y_S_FALSE }
        if(act.equals_with_len("Focus", 5u)) {
            if(win32_a11y_focus_node(obj, child)) { return A11Y_S_OK }
            return A11Y_S_FALSE
        }
        if(!node.semantics.actions.press) { return A11Y_S_FALSE }
        if(!win32_a11y_press_role(node.semantics.role)) { return A11Y_S_FALSE }
        return win32_a11y_activate_node(obj, child)
    }
}

func win32_acc_put_name(this : *mut void, varChild : *mut Win32Variant, szName : *mut u16) : i32 { return A11Y_E_NOTIMPL }
func win32_acc_put_value(this : *mut void, varChild : *mut Win32Variant, szValue : *mut u16) : i32 { return A11Y_E_NOTIMPL }

// ---------------------------------------------------------------------------
// WM_GETOBJECT bridge
// ---------------------------------------------------------------------------

func win32_a11y_object_for_window(hwnd : window::HWND) : *mut Win32AccessibleObj {
    unsafe {
        var hp = win32_host_current()
        if(hp == null || hwnd == null) { return null }
        var is_extra = false
        var ew : *mut Win32ExtraWindow = null
        if(hwnd == hp.hwnd) {
            is_extra = false
        } else {
            ew = win32_extra_for_hwnd(hp, hwnd)
            if(ew == null) { return null }
            is_extra = true
        }
        win32_a11y_ensure_vtbl()
        var i : size_t = 0u
        while(i < A11Y_MAX_OBJECTS) {
            var slot = &raw mut g_a11y_objects[i]
            if(slot.hwnd == hwnd) {
                slot.host = hp
                slot.extra = ew
                slot.is_extra = is_extra
                slot.vtbl = &raw mut g_a11y_vtbl
                if(slot.refs < 1i32) { slot.refs = 1i32 }
                return slot
            }
            i = i + 1u
        }
        i = 0u
        while(i < A11Y_MAX_OBJECTS) {
            var slot = &raw mut g_a11y_objects[i]
            // Do not recycle a slot that a COM client may still hold a reference
            // to: releasing/aliasing it would redirect the old window's client
            // to a different window. Only free (refs <= 0) dead slots are reused.
            if((slot.hwnd == null || IsWindow(slot.hwnd) == 0) && slot.refs <= 0i32) {
                slot.vtbl = &raw mut g_a11y_vtbl
                slot.refs = 1i32
                slot.hwnd = hwnd
                slot.host = hp
                slot.extra = ew
                slot.is_extra = is_extra
                slot.child_count = 0i32
                return slot
            }
            i = i + 1u
        }
        return null
    }
}

public func win32_a11y_forget_window(hwnd : window::HWND) {
    unsafe {
        if(hwnd == null) { return }
        var i : size_t = 0u
        while(i < A11Y_MAX_OBJECTS) {
            var slot = &raw mut g_a11y_objects[i]
            if(slot.hwnd == hwnd) {
                // Keep refs intact so a still-held COM object prevents slot
                // reuse; the slot becomes reusable once the client releases it.
                slot.hwnd = null
                slot.host = null
                slot.extra = null
                slot.is_extra = false
                slot.child_count = 0i32
            }
            i = i + 1u
        }
    }
}

public func win32_a11y_wm_getobject(hwnd : window::HWND, wp : WPARAM, lp : LPARAM) : LRESULT {
    unsafe {
        if((lp as u32) != WIN32_OBJID_CLIENT) { return 0 }
        if(!win32_a11y_ensure()) { return 0 }
        win32_a11y_ensure_vtbl()
        var obj = win32_a11y_object_for_window(hwnd)
        if(obj == null) { return 0 }
        var iid = win32_a11y_iid(0u32)
        var res = p_a11y_lresult(&raw mut iid, wp, obj as *mut void)
        if(res != 0) { g_a11y_served = g_a11y_served + 1u32 }
        return res
    }
}

} // namespace ui_native
