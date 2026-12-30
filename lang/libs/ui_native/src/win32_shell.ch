// P3.6b Windows native shell: Win32 popup menus + WM_COMMAND mapping, real
// comdlg32 open/save file dialogs (modal), a real Win32 modal message dialog,
// and a typed unsupported notification stub (no fake notification success).
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_native {

// ===========================================================================
// Shared public shell value types (mirrors the GTK native-shell surface)
// ===========================================================================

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

public enum NativeDialogStatus { Pending, Accepted, Cancelled, Failed }

@direct_init
public struct NativeFileFilter {
    var name : string_view
    var pattern : string_view
    public func filter(name : string_view, pattern : string_view) : NativeFileFilter {
        return NativeFileFilter { name : name, pattern : pattern }
    }
}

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

const NATIVE_MENU_MAX_ITEMS : u32 = 32u32
const NATIVE_MENU_MAX_LABEL : size_t = 256u
const NATIVE_FILE_MAX_FILTERS : u32 = 8u32
const NATIVE_FILE_MAX_PATTERN : size_t = 128u
const NATIVE_MESSAGE_MAX_BUTTONS : u32 = 3u32

// ===========================================================================
// Win32 declarations used by the shell
// ===========================================================================

@extern @stdcall @dllimport public func CreatePopupMenu() : window::HMENU
@extern @stdcall @dllimport public func AppendMenuW(hMenu : window::HMENU, uFlags : UINT, uIDNewItem : usize, lpNewItem : LPCWSTR) : BOOL
@extern @stdcall @dllimport public func DestroyMenu(hMenu : window::HMENU) : BOOL
@extern @stdcall @dllimport public unsafe func TrackPopupMenu(hMenu : window::HMENU, uFlags : UINT, x : int, y : int, nReserved : int, hWnd : window::HWND, prcRect : *mut window::RECT) : BOOL
@extern @stdcall @dllimport public func EndMenu() : BOOL
@extern @stdcall @dllimport public unsafe func ClientToScreen(hwnd : window::HWND, pt : *mut window::POINT) : BOOL
@extern @stdcall @dllimport public func IsWindow(hwnd : window::HWND) : BOOL
@extern @stdcall @dllimport public func LoadIconW(hInstance : HINSTANCE, lpIconName : LPCWSTR) : HANDLE
@extern @stdcall @dllimport public unsafe func Shell_NotifyIconW(dwMessage : u32, lpData : *mut Win32NotifyIconDataW) : BOOL
@extern @stdcall @dllimport public func EnableWindow(hwnd : window::HWND, bEnable : BOOL) : BOOL
@extern @stdcall @dllimport public unsafe func GetOpenFileNameW(ofn : *mut Win32OpenFileName) : BOOL
@extern @stdcall @dllimport public unsafe func GetSaveFileNameW(ofn : *mut Win32OpenFileName) : BOOL
@extern @stdcall @dllimport public func CommDlgExtendedError() : u32

comptime const WIN32_MF_STRING : UINT = 0x00000000u32
comptime const WIN32_MF_GRAYED : UINT = 0x00000001u32
comptime const WIN32_MF_DISABLED : UINT = 0x00000002u32
comptime const WIN32_MF_SEPARATOR : UINT = 0x00000800u32
comptime const WIN32_WM_COMMAND : UINT = 0x0111 as UINT
comptime const WIN32_WM_DESTROY : UINT = 0x0002 as UINT
comptime const WIN32_WM_CLOSE : UINT = 0x0010 as UINT

// NOTIFYICONDATAW (shellapi.h) x64 layout: size 976, hWnd at 8, uID at 16,
// uFlags at 20, uCallbackMessage at 24, hIcon at 32, szTip[128] at 40,
// dwState/dwStateMask at 296/300, szInfo[256] at 304, uTimeout at 816,
// szInfoTitle[64] at 820, dwInfoFlags at 948, guidItem at 952,
// hBalloonIcon at 968.
@repr("C")
public struct Win32Guid {
    var data1 : u32
    var data2 : u16
    var data3 : u16
    var data4 : [8]u8
}

@repr("C")
public struct Win32NotifyIconDataW {
    var cbSize : u32
    var hWnd : window::HWND
    var uID : u32
    var uFlags : u32
    var uCallbackMessage : u32
    var hIcon : HANDLE
    var szTip : [128]ushort
    var dwState : u32
    var dwStateMask : u32
    var szInfo : [256]ushort
    var uTimeoutOrVersion : u32
    var szInfoTitle : [64]ushort
    var dwInfoFlags : u32
    var guidItem : Win32Guid
    var hBalloonIcon : HANDLE
}

comptime const WIN32_NIF_MESSAGE : u32 = 0x00000001u32
comptime const WIN32_NIF_ICON : u32 = 0x00000002u32
comptime const WIN32_NIF_TIP : u32 = 0x00000004u32
comptime const WIN32_NIF_STATE : u32 = 0x00000008u32
comptime const WIN32_NIF_INFO : u32 = 0x00000010u32
comptime const WIN32_NIM_ADD : u32 = 0u32
comptime const WIN32_NIM_MODIFY : u32 = 1u32
comptime const WIN32_NIM_DELETE : u32 = 2u32
comptime const WIN32_NIS_HIDDEN : u32 = 0x00000001u32
comptime const WIN32_NIIF_INFO : u32 = 0x00000001u32
comptime const WIN32_NIIF_WARNING : u32 = 0x00000002u32
comptime const WIN32_NIIF_ERROR : u32 = 0x00000003u32
comptime const WIN32_IDI_APPLICATION_ICON : LPCWSTR = 32512 as LPCWSTR
comptime const NOTIFY_MAX_TITLE_UNITS : size_t = 63u
comptime const NOTIFY_MAX_BODY_UNITS : size_t = 255u
comptime const NOTIFY_MAX_ICON_BYTES : size_t = 64u
comptime const NOTIFY_WM_APP_CALLBACK : u32 = 0x8000u32 + 0x51u32

// OPENFILENAMEW (commdlg.h) layout for x64 Windows.
@repr("C")
public struct Win32OpenFileName {
    var lStructSize : u32
    var hwndOwner : window::HWND
    var hInstance : HINSTANCE
    var lpstrFilter : *ushort
    var lpstrCustomFilter : *ushort
    var nMaxCustFilter : u32
    var nFilterIndex : u32
    var lpstrFile : *ushort
    var nMaxFile : u32
    var lpstrFileTitle : *ushort
    var nMaxFileTitle : u32
    var lpstrInitialDir : *ushort
    var lpstrTitle : *ushort
    var Flags : u32
    var nFileOffset : u16
    var nFileExtension : u16
    var lpstrDefExt : *ushort
    var lCustData : LPARAM
    var lpfnHook : *mut void
    var lpTemplateName : *ushort
    var pvReserved : *mut void
    var dwReserved : u32
    var FlagsEx : u32
}

comptime const WIN32_OFN_READONLY : u32 = 0x00000001u32
comptime const WIN32_OFN_OVERWRITEPROMPT : u32 = 0x00000002u32
comptime const WIN32_OFN_HIDEREADONLY : u32 = 0x00000004u32
comptime const WIN32_OFN_NOCHANGEDIR : u32 = 0x00000008u32
comptime const WIN32_OFN_PATHMUSTEXIST : u32 = 0x00000800u32
comptime const WIN32_OFN_FILEMUSTEXIST : u32 = 0x00001000u32
comptime const WIN32_OFN_EXPLORER : u32 = 0x00080000u32

func shell_wide_from_view(v : string_view, buf : *mut ushort, cap : size_t) : size_t {
    unsafe {
        if(buf == null || cap == 0u) { return 0u }
        if(v.size() == 0u) { buf[0] = 0u16; return 0u }
        var n = MultiByteToWideChar(65001u32, 0u32, v.data(), v.size() as int, buf, (cap - 1u) as int)
        if(n < 0) { n = 0 }
        buf[n as size_t] = 0u16
        return n as size_t
    }
}

func shell_append_wide(buf : *mut ushort, cap : size_t, pos : size_t, text : string_view) : size_t {
    unsafe {
        if(buf == null || pos >= cap) { return pos }
        var room = cap - pos
        if(room <= 1u) { return pos }
        var n = MultiByteToWideChar(65001u32, 0u32, text.data(), text.size() as int, buf + pos, (room - 1u) as int)
        if(n < 0) { n = 0 }
        var p = pos + (n as size_t)
        buf[p] = 0u16
        return p
    }
}

func shell_utf8_from_wide(wide : *ushort, out : *mut char, cap : size_t) : size_t {
    unsafe {
        if(wide == null || out == null || cap == 0u) { return 0u }
        var n = WideCharToMultiByte(65001u32, 0u32, wide as *u16, -1, out, cap as int, null, null)
        if(n <= 0) { out[0] = 0 as char; return 0u }
        if((n as size_t) > cap) { return cap - 1u }
        return (n as size_t) - 1u
    }
}

// ===========================================================================
// Native popup menu + WM_COMMAND command mapping
// ===========================================================================

public struct Win32NativeMenu {
    var menu : window::HMENU
    var item_count_value : u32
    var commands : [32]u32
    var enabled : [32]bool
    var separator : [32]bool
    var owner : window::HWND

    public func empty() : Win32NativeMenu {
        return Win32NativeMenu {
            menu : null, item_count_value : 0u32,
            commands : zeroed:unsafe<[32]u32>(),
            enabled : zeroed:unsafe<[32]bool>(),
            separator : zeroed:unsafe<[32]bool>(),
            owner : null
        }
    }

    public func is_valid(&self) : bool { return self.menu != null }
    public func item_count(&self) : u32 { return self.item_count_value }

    public func build(items : &[NativeMenuItem]) : Result<Win32NativeMenu, UiError> {
        var n = items.size() as u32
        if(n == 0u32) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu needs at least one item")) }
        if(n > NATIVE_MENU_MAX_ITEMS) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu exceeds 32 items")) }
        var i : size_t = 0u
        while(i < items.size()) {
            var it = unsafe(items.data()[i])
            if(!it.separator) {
                if(it.label.size() == 0u) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu item has an empty label")) }
                if(it.label.size() > NATIVE_MENU_MAX_LABEL) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu label is too long")) }
                if(!it.command.is_valid()) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu item has an invalid command")) }
                if(it.command.raw() > 0xFFFFu32) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.InvalidArgument, "Win32 menu command id exceeds the WM_COMMAND 16-bit id range")) }
            }
            i = i + 1u
        }
        unsafe {
            var menu = CreatePopupMenu()
            if(menu == null) { return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.Platform, "CreatePopupMenu failed")) }
            var out = Win32NativeMenu.empty()
            out.menu = menu
            out.item_count_value = n
            i = 0u
            while(i < items.size()) {
                var it = unsafe(items.data()[i])
                if(it.separator) {
                    var ok = AppendMenuW(menu, WIN32_MF_SEPARATOR, 0 as usize, null)
                    if(ok == 0) { var _d = DestroyMenu(menu); return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.Platform, "AppendMenuW separator failed")) }
                    out.separator[i as size_t] = true
                    out.enabled[i as size_t] = false
                } else {
                    var wbuf : [512]ushort
                    var _n = shell_wide_from_view(it.label, &raw mut wbuf[0], 512u)
                    var flags = WIN32_MF_STRING
                    if(!it.enabled) { flags = flags | WIN32_MF_GRAYED | WIN32_MF_DISABLED }
                    var ok = AppendMenuW(menu, flags, it.command.raw() as usize, &raw mut wbuf[0])
                    if(ok == 0) { var _d = DestroyMenu(menu); return Result.Err<Win32NativeMenu,UiError>(UiError.make(ErrorCode.Platform, "AppendMenuW item failed")) }
                    out.commands[i as size_t] = it.command.raw()
                    out.enabled[i as size_t] = it.enabled
                    out.separator[i as size_t] = false
                }
                i = i + 1u
            }
            return Result.Ok<Win32NativeMenu,UiError>(out)
        }
    }

    public unsafe func bind_host(&mut self, host : *mut Win32Host) {
        unsafe {
            if(host == null) { return }
            var owner_hwnd = win32_host_active_window_hwnd(host)
            if(owner_hwnd != null) { self.owner = owner_hwnd }
        }
    }

    func show_screen(&mut self, x : int, y : int) : Result<Unit,UiError> {
        unsafe {
            if(self.menu == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu is not built")) }
            if(self.owner == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "native menu has no owner window")) }
            if(IsWindow(self.owner) == 0) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "native menu owner window is no longer alive")) }
            var _r = TrackPopupMenu(self.menu, 0u32, x, y, 0, self.owner, null)
            return Result.Ok<Unit,UiError>(Unit{})
        }
    }

    public unsafe func show_at(&mut self, host : *mut Win32Host, x : float, y : float) : Result<Unit,UiError> {
        return unsafe(self.show_at_rect(host, Rect.new(x, y, 1.0f, 1.0f)))
    }

    public unsafe func show_at_rect(&mut self, host : *mut Win32Host, rect : Rect) : Result<Unit,UiError> {
        unsafe {
            if(host == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "native menu needs a live Win32 host")) }
            var owner_hwnd = win32_host_active_window_hwnd(host)
            if(owner_hwnd == null) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Win32 host has no window")) }
            self.owner = owner_hwnd
            var pt = window::POINT { x : rect.x as int32_t, y : rect.y as int32_t }
            var _c = ClientToScreen(self.owner, &raw mut pt)
            return self.show_screen(pt.x as int, pt.y as int)
        }
    }

    // Real Win32 command activation path: posts WM_COMMAND to the owner window
    // with the item's command id; the host WndProc maps it to EventKind.Command.
    public func activate_index(&mut self, index : u32) : bool {
        unsafe {
            if(self.menu == null || self.owner == null || index >= self.item_count_value) { return false }
            if(self.separator[index as size_t] || !self.enabled[index as size_t]) { return false }
            if(IsWindow(self.owner) == 0) { return false }
            var cmd = self.commands[index as size_t]
            var _p = PostMessageW(self.owner, WIN32_WM_COMMAND, cmd as WPARAM, 0 as LPARAM)
            return _p != 0
        }
    }

    public func popdown(&mut self) {
        unsafe { var _e = EndMenu() }
    }

    public func snapshot_png(&self, path : string_view) : bool { return false }

    public func close(&mut self) {
        unsafe {
            if(self.menu != null) {
                var _d = DestroyMenu(self.menu)
                self.menu = null
            }
            self.item_count_value = 0u32
            self.owner = null
        }
    }
}

public func win32_shell_end_menu() {
    unsafe { var _e = EndMenu() }
}

// ===========================================================================
// Native file dialogs (comdlg32, modal)
// ===========================================================================

public struct Win32FileDialog {
    var valid : bool
    var save : bool
    var owner : window::HWND
    var title : string
    var start_folder : string
    var current_name : string
    var path : string
    var error_text : string
    var filter_names : vector<string>
    var filter_patterns : vector<string>
    var status_value : NativeDialogStatus
    var response_count_value : u32
    var last_response_value : int

    public func empty() : Win32FileDialog {
        return Win32FileDialog {
            valid : false, save : false, owner : null,
            title : string(), start_folder : string(), current_name : string(),
            path : string(), error_text : string(),
            filter_names : vector<string>(), filter_patterns : vector<string>(),
            status_value : NativeDialogStatus.Cancelled, response_count_value : 0u32,
            last_response_value : 0
        }
    }
    public func is_valid(&self) : bool { return self.valid }
    public func is_pending(&self) : bool { return self.valid && self.status_value == NativeDialogStatus.Pending }
    public func status(&self) : NativeDialogStatus { if(!self.valid) { return NativeDialogStatus.Failed }; return self.status_value }
    public func error(&self) : string_view { return self.error_text.to_view() }
    public func response_count(&self) : u32 { return self.response_count_value }
    public func last_response(&self) : int { return self.last_response_value }

    // The Win32 common dialogs are modal; open() validates and prepares the
    // dialog state, and run_modal() shows the real OS dialog.
    public func open(title : string_view, filters : &[NativeFileFilter], save : bool, parent : window::HWND, start_path : string_view = "") : Result<Win32FileDialog,UiError> {
        if(title.size() == 0u) { return Result.Err<Win32FileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file dialog needs a title")) }
        if(filters.size() > NATIVE_FILE_MAX_FILTERS as size_t) { return Result.Err<Win32FileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file dialog has more than 8 filters")) }
        var i : size_t = 0u
        while(i < filters.size()) {
            var f = unsafe(filters.data()[i])
            if(f.name.size() == 0u || f.pattern.size() == 0u) { return Result.Err<Win32FileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file filter name/pattern is empty")) }
            if(f.name.size() > 128u || f.pattern.size() > NATIVE_FILE_MAX_PATTERN) { return Result.Err<Win32FileDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "file filter is too long")) }
            i = i + 1u
        }
        var d = Win32FileDialog.empty()
        d.valid = true
        d.save = save
        d.owner = parent
        d.title.append_view(&title)
        if(start_path.size() > 0u) { d.path.append_view(&start_path) }
        d.status_value = NativeDialogStatus.Pending
        i = 0u
        while(i < filters.size()) {
            var f = unsafe(filters.data()[i])
            var nm = string(f.name)
            var pt = string(f.pattern)
            d.filter_names.push(nm)
            d.filter_patterns.push(pt)
            i = i + 1u
        }
        return Result.Ok<Win32FileDialog,UiError>(d)
    }

    public func set_filename(&mut self, path : string_view) : bool {
        if(!self.valid) { return false }
        self.path.clear(); self.path.append_view(&path)
        return true
    }
    public func set_start_folder(&mut self, dir_path : string_view) : bool {
        if(!self.valid) { return false }
        self.start_folder.clear(); self.start_folder.append_view(&dir_path)
        return true
    }
    public func set_current_name(&mut self, name : string_view) : bool {
        if(!self.valid) { return false }
        self.current_name.clear(); self.current_name.append_view(&name)
        return true
    }

    public func run_modal(&mut self) : NativeDialogStatus {
        unsafe {
            if(!self.valid) { return NativeDialogStatus.Failed }
            if(self.status_value == NativeDialogStatus.Accepted) { return self.status_value }
            var wtitle : [256]ushort
            var wfolder : [1024]ushort
            var wname : [1024]ushort
            var _t = shell_wide_from_view(self.title.to_view(), &raw mut wtitle[0], 256u)
            var folder_set = self.start_folder.size() > 0u
            if(folder_set) { var _f = shell_wide_from_view(self.start_folder.to_view(), &raw mut wfolder[0], 1024u) }
            var name_set = false
            if(self.save && self.current_name.size() > 0u) {
                var _n = shell_wide_from_view(self.current_name.to_view(), &raw mut wname[0], 1024u)
                name_set = true
            } else if(self.path.size() > 0u) {
                var _p = shell_wide_from_view(self.path.to_view(), &raw mut wname[0], 1024u)
                name_set = true
            } else {
                wname[0] = 0u16
            }
            var wfilter : [4096]ushort
            wfilter[0] = 0u16
            var fpos : size_t = 0u
            if(self.filter_names.size() > 0u) {
                var fi : size_t = 0u
                while(fi < self.filter_names.size() && fpos + 4u < 4096u) {
                    var nm = unsafe(&*self.filter_names.get_ptr(fi))
                    fpos = shell_append_wide(&raw mut wfilter[0], 4096u, fpos, nm.to_view())
                    fpos = fpos + 1u
                    if(fpos < 4096u) { wfilter[fpos] = 0u16 }
                    var pat = unsafe(&*self.filter_patterns.get_ptr(fi))
                    fpos = shell_append_wide(&raw mut wfilter[0], 4096u, fpos, pat.to_view())
                    fpos = fpos + 1u
                    if(fpos < 4096u) { wfilter[fpos] = 0u16 }
                    fi = fi + 1u
                }
                if(fpos < 4096u) { wfilter[fpos] = 0u16 }
            }
            var ofn = zeroed<Win32OpenFileName>()
            ofn.lStructSize = sizeof(Win32OpenFileName) as u32
            ofn.hwndOwner = self.owner
            ofn.lpstrFilter = if(self.filter_names.size() > 0u) &raw mut wfilter[0] else null
            ofn.nFilterIndex = 1u32
            ofn.lpstrFile = &raw mut wname[0]
            ofn.nMaxFile = 1024u32
            ofn.lpstrInitialDir = if(folder_set) &raw mut wfolder[0] else null
            ofn.lpstrTitle = &raw mut wtitle[0]
            var flags = WIN32_OFN_EXPLORER | WIN32_OFN_NOCHANGEDIR
            if(self.save) {
                flags = flags | WIN32_OFN_OVERWRITEPROMPT | WIN32_OFN_PATHMUSTEXIST | WIN32_OFN_HIDEREADONLY
            } else {
                flags = flags | WIN32_OFN_FILEMUSTEXIST | WIN32_OFN_PATHMUSTEXIST | WIN32_OFN_HIDEREADONLY
            }
            ofn.Flags = flags
            var ok : BOOL = 0
            win32_host_modal_enter()
            if(self.save) { ok = GetSaveFileNameW(&raw mut ofn) } else { ok = GetOpenFileNameW(&raw mut ofn) }
            win32_host_modal_leave()
            self.response_count_value = self.response_count_value + 1u32
            if(ok != 0) {
                var out : [2048]char
                var n = shell_utf8_from_wide(&raw mut wname[0], &raw mut out[0], 2048u)
                self.path.clear()
                self.path.append_view(&string_view.make_no_len(&raw mut out[0]).subview(0u, n))
                if(self.path.size() > 0u) {
                    self.status_value = NativeDialogStatus.Accepted
                    self.error_text.clear()
                    self.last_response_value = 1
                } else {
                    self.status_value = NativeDialogStatus.Failed
                    self.error_text.clear()
                    self.error_text.append_view(&string_view("Win32 dialog returned an empty selection"))
                    self.last_response_value = -1
                }
            } else {
                var err = CommDlgExtendedError()
                if(err == 0u32) {
                    self.status_value = NativeDialogStatus.Cancelled
                    self.error_text.clear()
                    self.last_response_value = -6
                } else {
                    self.status_value = NativeDialogStatus.Failed
                    self.error_text.clear()
                    self.error_text.append_view(&string_view("commdlg error "))
                    self.error_text.append_integer(err as bigint)
                    self.last_response_value = -1
                }
            }
            return self.status_value
        }
    }

    public func take_path(&mut self) : Option<string> {
        if(!self.valid || self.status_value != NativeDialogStatus.Accepted) { return Option.None<string>() }
        if(self.path.size() == 0u) { return Option.None<string>() }
        return Option.Some<string>(self.path.copy())
    }
    public func respond(&mut self, response : int) : bool {
        if(!self.valid || self.status_value != NativeDialogStatus.Pending) { return false }
        if(response == 0 || response < 0) {
            self.status_value = NativeDialogStatus.Cancelled
            self.last_response_value = response
            self.response_count_value = self.response_count_value + 1u32
            return true
        }
        return false
    }
    public func respond_cancel(&mut self) : bool { return self.respond(-6) }
    public func respond_accept(&mut self) : bool { return false }
    public func snapshot_png(&self, path : string_view) : bool { return false }
    public func close(&mut self) {
        self.valid = false
        self.status_value = NativeDialogStatus.Cancelled
    }
}

// ===========================================================================
// Native modal message dialog (real Win32 controls + WM_COMMAND actions)
// ===========================================================================

@thread_local @never_destructed var g_msg_dlg_class_ok : bool = false

public struct Win32MessageDialog {
    var valid : bool
    var owner : window::HWND
    var title : string
    var message : string
    var kind : NativeMessageKind
    var button_count : u32
    var labels : [3]string
    var actions : [3]u32
    var default_index : u32
    var status_value : NativeDialogStatus
    var action_value : u32
    var has_action_value : bool
    var last_response_value : int
    var response_count_value : u32
    var active_hwnd : window::HWND
    var closed : bool

    public func empty() : Win32MessageDialog {
        return Win32MessageDialog {
            valid : false, owner : null, title : string(), message : string(),
            kind : NativeMessageKind.Info, button_count : 0u32,
            labels : [string(), string(), string()], actions : [0u32, 0u32, 0u32],
            default_index : 0u32, status_value : NativeDialogStatus.Cancelled,
            action_value : 0u32, has_action_value : false,
            last_response_value : 0, response_count_value : 0u32,
            active_hwnd : null, closed : false
        }
    }
    public func is_valid(&self) : bool { return self.valid }
    public func is_pending(&self) : bool { return self.valid && self.status_value == NativeDialogStatus.Pending }
    public func status(&self) : NativeDialogStatus { if(!self.valid) { return NativeDialogStatus.Failed }; return self.status_value }
    public func take_action(&mut self) : Option<u32> {
        if(!self.has_action_value) { return Option.None<u32>() }
        return Option.Some<u32>(self.action_value)
    }

    public func open(title : string_view, message : string_view, kind : NativeMessageKind, buttons : &[NativeMessageButton], parent : window::HWND) : Result<Win32MessageDialog,UiError> {
        if(title.size() == 0u || message.size() == 0u) { return Result.Err<Win32MessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message dialog needs a title and body")) }
        if(buttons.size() > NATIVE_MESSAGE_MAX_BUTTONS as size_t) { return Result.Err<Win32MessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message dialog has more than 3 buttons")) }
        var i : size_t = 0u
        while(i < buttons.size()) {
            var b = unsafe(buttons.data()[i])
            if(b.label.size() == 0u || b.label.size() > 128u) { return Result.Err<Win32MessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message button label is empty or too long")) }
            if(b.action == 0u32) { return Result.Err<Win32MessageDialog,UiError>(UiError.make(ErrorCode.InvalidArgument, "message button action must be non-zero")) }
            i = i + 1u
        }
        var d = Win32MessageDialog.empty()
        d.valid = true
        d.owner = parent
        d.title.append_view(&title)
        d.message.append_view(&message)
        d.kind = kind
        d.status_value = NativeDialogStatus.Pending
        var count = buttons.size() as u32
        if(count == 0u32) {
            d.labels[0] = string("OK")
            d.actions[0] = 1u32
            d.button_count = 1u32
            d.default_index = 0u32
        } else {
            d.button_count = count
            i = 0u
            while(i < buttons.size()) {
                var b = unsafe(buttons.data()[i])
                d.labels[i as size_t] = string()
                d.labels[i as size_t].append_view(&b.label)
                d.actions[i as size_t] = b.action
                if(b.is_default) { d.default_index = i as u32 }
                i = i + 1u
            }
        }
        return Result.Ok<Win32MessageDialog,UiError>(d)
    }

    func ensure_class() : bool {
        unsafe {
            if(g_msg_dlg_class_ok) { return true }
            var hinst = window::GetModuleHandleW(null)
            if(hinst == null) { return false }
            var cname : [64]ushort
            var _c = shell_wide_from_view(string_view("chem_ui_msg_dialog"), &raw mut cname[0], 64u)
            var wc = zeroed<window::WNDCLASSEXW>()
            wc.cbSize = sizeof(window::WNDCLASSEXW) as UINT
            wc.style = 0u32
            wc.lpfnWndProc = win32_msg_dialog_proc as window::WNDPROC
            wc.hInstance = hinst
            wc.lpszClassName = &raw mut cname[0]
            var atom = window::RegisterClassExW(&raw mut wc)
            if(atom == 0u16) {
                // Another thread may have registered the same process-global
                // class first; treat ERROR_CLASS_ALREADY_EXISTS as success.
                var err = GetLastError()
                if(err != 1410u32) { return false }
            }
            g_msg_dlg_class_ok = true
            return true
        }
    }

    // Blocking modal dialog. The Win32 message loop is nested; a timer/respond
    // from the same UI thread delivers WM_COMMAND exactly like a button click.
    public func run_modal(&mut self) : Option<u32> {
        unsafe {
            if(!self.valid) { return Option.None<u32>() }
            if(!self.ensure_class()) { self.status_value = NativeDialogStatus.Failed; return Option.None<u32>() }
            var hinst = window::GetModuleHandleW(null)
            var wtitle : [256]ushort
            var wmsg : [2048]ushort
            var _t = shell_wide_from_view(self.title.to_view(), &raw mut wtitle[0], 256u)
            var _m = shell_wide_from_view(self.message.to_view(), &raw mut wmsg[0], 2048u)
            var cname : [64]ushort
            var _c = shell_wide_from_view(string_view("chem_ui_msg_dialog"), &raw mut cname[0], 64u)
            var static_cls : [16]ushort
            var _s = shell_wide_from_view(string_view("STATIC"), &raw mut static_cls[0], 16u)
            var button_cls : [16]ushort
            var _b = shell_wide_from_view(string_view("BUTTON"), &raw mut button_cls[0], 16u)
            var sw = window::GetSystemMetrics(0)
            var sh = window::GetSystemMetrics(1)
            var dw = 460
            var dh = 230
            var dx = (sw - dw) / 2
            var dy = (sh - dh) / 2
            if(dx < 0) { dx = 0 }
            if(dy < 0) { dy = 0 }
            self.status_value = NativeDialogStatus.Pending
            self.has_action_value = false
            self.closed = false
            var style : DWORD = (0x80000000u32 | 0x00C00000u32 | 0x00080000u32 | 0x10000000u32) as DWORD
            win32_host_modal_enter()
            var hwnd = window::CreateWindowExW(0u32 as DWORD, &raw mut cname[0], &raw mut wtitle[0], style,
                dx, dy, dw, dh, self.owner, null, hinst, null)
            if(hwnd == null) { win32_host_modal_leave(); self.status_value = NativeDialogStatus.Failed; return Option.None<u32>() }
            self.active_hwnd = hwnd
            var _u = window::SetWindowLongPtrW(hwnd, window::GWLP_USERDATA, self as LONG_PTR)
            var text_style : DWORD = (0x40000000u32 | 0x10000000u32) as DWORD
            var _txt = window::CreateWindowExW(0u32 as DWORD, &raw mut static_cls[0], &raw mut wmsg[0], text_style,
                16, 14, dw - 32, 120, hwnd, null, hinst, null)
            var count = self.button_count
            var i : u32 = 0u32
            while(i < count) {
                var wlbl : [256]ushort
                var _l = shell_wide_from_view(self.labels[i as size_t].to_view(), &raw mut wlbl[0], 256u)
                var bstyle : DWORD = (0x40000000u32 | 0x10000000u32 | 0x00010000u32) as DWORD
                if(i == self.default_index) { bstyle = bstyle | (0x00000001u32 as DWORD) }
                var bx = dw - 16 - ((count - i) as int) * 104 + 8
                var by = dh - 50
                var mid_u : usize = (i + 1u32) as usize
                var mid : window::HMENU = mid_u as window::HMENU
                var _btn = window::CreateWindowExW(0u32 as DWORD, &raw mut button_cls[0], &raw mut wlbl[0], bstyle,
                    bx, by, 96, 28, hwnd, mid, hinst, null)
                i = i + 1u32
            }
            if(self.owner != null) { var _dis = EnableWindow(self.owner, 0) }
            var _sw = window::ShowWindow(hwnd, 5)
            var _fg = window::SetForegroundWindow(hwnd)
            var _up = window::UpdateWindow(hwnd)
            var msg : window::MSG
            while(!self.closed) {
                var gm = window::GetMessageW(&raw mut msg, null, 0u32, 0u32)
                if(gm <= 0) { break }
                var _tr = window::TranslateMessage(&raw mut msg)
                var _dp = window::DispatchMessageW(&raw mut msg)
            }
            if(self.active_hwnd != null) {
                var _d = window::DestroyWindow(self.active_hwnd)
                self.active_hwnd = null
            }
            if(self.owner != null) { var _en = EnableWindow(self.owner, 1) }
            win32_host_modal_leave()
            if(self.status_value == NativeDialogStatus.Pending) {
                self.status_value = NativeDialogStatus.Cancelled
                self.last_response_value = -6
            }
            if(self.has_action_value) { return Option.Some<u32>(self.action_value) }
            return Option.None<u32>()
        }
    }

    public func respond(&mut self, action : u32) : bool {
        unsafe {
            if(!self.valid || self.active_hwnd == null || self.status_value != NativeDialogStatus.Pending) { return false }
            var i : u32 = 0u32
            while(i < self.button_count) {
                if(self.actions[i as size_t] == action) {
                    var _p = PostMessageW(self.active_hwnd, WIN32_WM_COMMAND, (i + 1u32) as WPARAM, 0 as LPARAM)
                    return true
                }
                i = i + 1u32
            }
            return false
        }
    }

    public func snapshot_png(&self, path : string_view) : bool { return false }
    public func close(&mut self) {
        unsafe {
            if(self.active_hwnd != null) {
                var _d = window::DestroyWindow(self.active_hwnd)
                self.active_hwnd = null
            }
        }
        self.valid = false
        self.status_value = NativeDialogStatus.Cancelled
    }
}

func win32_msg_dialog_proc(hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) : LRESULT {
    unsafe {
        var st = window::GetWindowLongPtrW(hwnd, window::GWLP_USERDATA) as *mut Win32MessageDialog
        if(st == null) { return window::DefWindowProcW(hwnd, msg, wp, lp) }
        if(msg == WIN32_WM_COMMAND) {
            // Only BN_CLICKED (notification code 0) is a user activation;
            // BN_SETFOCUS/BN_KILLFOCUS and other control notifications reuse
            // the same control id and must not accept the dialog.
            var notify = ((wp as u64) >> 16u64) & 0xFFFFu64
            if(notify != 0u64) { return 0 }
            var id = ((wp as u64) & 0xFFFFu64) as u32
            if(id >= 1u32 && id <= st.button_count) {
                if(st.status_value == NativeDialogStatus.Pending) {
                    st.action_value = st.actions[(id - 1u32) as size_t]
                    st.has_action_value = true
                    st.status_value = NativeDialogStatus.Accepted
                    st.last_response_value = id as int
                    st.response_count_value = st.response_count_value + 1u32
                }
                var _d = window::DestroyWindow(hwnd)
                return 0
            }
        }
        if(msg == WIN32_WM_CLOSE) {
            if(st.status_value == NativeDialogStatus.Pending) {
                st.status_value = NativeDialogStatus.Cancelled
                st.last_response_value = -6
                st.response_count_value = st.response_count_value + 1u32
            }
            var _d = window::DestroyWindow(hwnd)
            return 0
        }
        if(msg == WIN32_WM_DESTROY) {
            st.closed = true
            st.active_hwnd = null
            return 0
        }
        return window::DefWindowProcW(hwnd, msg, wp, lp)
    }
}

// ===========================================================================
// Notifications: real Shell_NotifyIconW tray icon + balloon (NIF_INFO)
// ===========================================================================

@thread_local @never_destructed var g_notify_refs : u32 = 0u32
@thread_local @never_destructed var g_notify_next_uid : u32 = 0u32
@thread_local @never_destructed var g_notify_class_ok : bool = false
@thread_local @never_destructed var g_notify_probe_tried : bool = false
@thread_local @never_destructed var g_notify_probe_available : bool = false

public func notification_ref_count() : u32 { unsafe { return g_notify_refs } }

func win32_notify_owner_proc(hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) : LRESULT {
    unsafe { return window::DefWindowProcW(hwnd, msg, wp, lp) }
}

func win32_notify_ensure_class() : bool {
    unsafe {
        if(g_notify_class_ok) { return true }
        var hinst = window::GetModuleHandleW(null)
        if(hinst == null) { return false }
        var cname : [64]ushort
        var _c = shell_wide_from_view(string_view("chem_ui_notification_owner"), &raw mut cname[0], 64u)
        var wc = zeroed<window::WNDCLASSEXW>()
        wc.cbSize = sizeof(window::WNDCLASSEXW) as UINT
        wc.style = 0u32
        wc.lpfnWndProc = win32_notify_owner_proc as window::WNDPROC
        wc.hInstance = hinst
        wc.lpszClassName = &raw mut cname[0]
        var atom = window::RegisterClassExW(&raw mut wc)
        if(atom == 0u16) {
            // ERROR_CLASS_ALREADY_EXISTS (1410) from a previous registration.
            var err = GetLastError()
            if(err != 1410u32) { return false }
        }
        g_notify_class_ok = true
        return true
    }
}

func win32_notify_create_owner() : window::HWND {
    unsafe {
        if(!win32_notify_ensure_class()) { return null }
        var hinst = window::GetModuleHandleW(null)
        if(hinst == null) { return null }
        var cname : [64]ushort
        var _c = shell_wide_from_view(string_view("chem_ui_notification_owner"), &raw mut cname[0], 64u)
        var wtitle : [4]ushort
        wtitle[0] = 0u16; wtitle[1] = 0u16; wtitle[2] = 0u16; wtitle[3] = 0u16
        // Hidden top-level owner window (no WS_VISIBLE); used only as the
        // notification-area callback/owner handle when no live host window
        // exists.
        return window::CreateWindowExW(0u32 as DWORD, &raw mut cname[0], &raw mut wtitle[0], 0u32 as DWORD,
            0, 0, 0, 0, null, null, hinst, null)
    }
}

func win32_notify_probe() : bool {
    unsafe {
        if(g_notify_probe_tried) { return g_notify_probe_available }
        g_notify_probe_tried = true
        g_notify_probe_available = false
        var owner = win32_notify_create_owner()
        if(owner == null) { return false }
        var nid = zeroed<Win32NotifyIconDataW>()
        nid.cbSize = sizeof(Win32NotifyIconDataW) as u32
        nid.hWnd = owner
        nid.uID = 0x7FFEu32
        nid.uFlags = WIN32_NIF_STATE
        nid.dwState = WIN32_NIS_HIDDEN
        nid.dwStateMask = WIN32_NIS_HIDDEN
        var ok = Shell_NotifyIconW(WIN32_NIM_ADD, &raw mut nid)
        if(ok != 0) {
            var _d = Shell_NotifyIconW(WIN32_NIM_DELETE, &raw mut nid)
            g_notify_probe_available = true
        } else {
            // Some shells reject hidden-only icons; retry with a normal icon
            // and delete it immediately so the probe stays side-effect free.
            var nid2 = zeroed<Win32NotifyIconDataW>()
            nid2.cbSize = sizeof(Win32NotifyIconDataW) as u32
            nid2.hWnd = owner
            nid2.uID = 0x7FFFu32
            nid2.uFlags = WIN32_NIF_ICON | WIN32_NIF_TIP
            nid2.hIcon = LoadIconW(null, WIN32_IDI_APPLICATION_ICON)
            var _t = shell_wide_from_view(string_view("Chemical UI"), &raw mut nid2.szTip[0], 128u)
            if(Shell_NotifyIconW(WIN32_NIM_ADD, &raw mut nid2) != 0) {
                var _d = Shell_NotifyIconW(WIN32_NIM_DELETE, &raw mut nid2)
                g_notify_probe_available = true
            }
        }
        var _w = window::DestroyWindow(owner)
        return g_notify_probe_available
    }
}

public func win32_notifications_available() : bool {
    return win32_notify_probe()
}

func win32_notify_utf8_valid_units(v : string_view, max_units : size_t) : bool {
    unsafe {
        if(v.size() == 0u) { return false }
        var src = v.data()
        var i : size_t = 0u
        while(i < v.size()) {
            if(src[i] == (0 as char)) { return false }
            i = i + 1u
        }
        var units = MultiByteToWideChar(65001u32, 8u32, src, v.size() as int, null, 0)
        if(units <= 0) { return false }
        return (units as size_t) <= max_units
    }
}

func win32_notify_info_flag(icon : string_view) : u32 {
    if(icon.equals(&string_view("warning")) || icon.equals(&string_view("warn"))) { return WIN32_NIIF_WARNING }
    if(icon.equals(&string_view("error")) || icon.equals(&string_view("danger"))) { return WIN32_NIIF_ERROR }
    return WIN32_NIIF_INFO
}

public struct NativeNotification {
    var title : string
    var body : string
    var icon : string
    var open : bool
    var last_error : string
    var owner_hwnd : window::HWND
    var owns_owner : bool
    var uid : u32
    var tray_added : bool

    public func empty() : NativeNotification {
        return NativeNotification {
            title : string(), body : string(), icon : string(), open : false,
            last_error : string(), owner_hwnd : null, owns_owner : false,
            uid : 0u32, tray_added : false
        }
    }
    public func is_open(&self) : bool { return self.open }
    public func error(&self) : string_view { return self.last_error.to_view() }
    public func create(title : string_view, body : string_view, icon : string_view) : Result<NativeNotification,UiError> {
        if(title.size() == 0u) { return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification needs a title")) }
        if(body.size() == 0u) { return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification needs a body")) }
        if(icon.size() > NOTIFY_MAX_ICON_BYTES) { return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification icon name is too long")) }
        if(!win32_notify_utf8_valid_units(title, NOTIFY_MAX_TITLE_UNITS)) {
            return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification title is invalid UTF-8, contains NUL, or exceeds 63 UTF-16 units"))
        }
        if(!win32_notify_utf8_valid_units(body, NOTIFY_MAX_BODY_UNITS)) {
            return Result.Err<NativeNotification,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification body is invalid UTF-8, contains NUL, or exceeds 255 UTF-16 units"))
        }
        var n = NativeNotification.empty()
        n.title.append_view(&title)
        n.body.append_view(&body)
        n.icon.append_view(&icon)
        return Result.Ok<NativeNotification,UiError>(n)
    }

    func cleanup_tray(&mut self) {
        unsafe {
            if(self.tray_added && self.owner_hwnd != null) {
                var nid = zeroed<Win32NotifyIconDataW>()
                nid.cbSize = sizeof(Win32NotifyIconDataW) as u32
                nid.hWnd = self.owner_hwnd
                nid.uID = self.uid
                var _d = Shell_NotifyIconW(WIN32_NIM_DELETE, &raw mut nid)
                self.tray_added = false
                if(g_notify_refs > 0u32) { g_notify_refs = g_notify_refs - 1u32 }
            }
            if(self.owns_owner && self.owner_hwnd != null) {
                if(IsWindow(self.owner_hwnd) != 0) {
                    var _w = window::DestroyWindow(self.owner_hwnd)
                }
            }
            self.owns_owner = false
            self.owner_hwnd = null
            self.open = false
        }
    }

    public func show(&mut self) : Result<Unit,UiError> {
        unsafe {
            self.last_error.clear()
            if(self.open || self.tray_added) { self.cleanup_tray() }
            if(!win32_notify_utf8_valid_units(self.title.to_view(), NOTIFY_MAX_TITLE_UNITS) ||
               !win32_notify_utf8_valid_units(self.body.to_view(), NOTIFY_MAX_BODY_UNITS)) {
                self.last_error.append_view(&string_view("Invalid notification title/body"))
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "notification title/body is invalid or too long"))
            }
            var owner : window::HWND = null
            var owns = false
            var hp = win32_host_current()
            if(hp != null && hp.hwnd != null) {
                var active_hwnd = win32_host_active_window_hwnd(hp)
                if(active_hwnd != null && IsWindow(active_hwnd) != 0) { owner = active_hwnd }
                else if(IsWindow(hp.hwnd) != 0) { owner = hp.hwnd }
            }
            if(owner == null) {
                owner = win32_notify_create_owner()
                if(owner == null) {
                    self.last_error.append_view(&string_view("Unsupported: no notification owner window"))
                    return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Unsupported, "Windows notification owner window unavailable"))
                }
                owns = true
            }
            g_notify_next_uid = g_notify_next_uid + 1u32
            if(g_notify_next_uid == 0u32) { g_notify_next_uid = 1u32 }
            var uid = g_notify_next_uid

            var nid = zeroed<Win32NotifyIconDataW>()
            nid.cbSize = sizeof(Win32NotifyIconDataW) as u32
            nid.hWnd = owner
            nid.uID = uid
            nid.uFlags = WIN32_NIF_MESSAGE | WIN32_NIF_ICON | WIN32_NIF_TIP
            nid.uCallbackMessage = NOTIFY_WM_APP_CALLBACK
            nid.hIcon = LoadIconW(null, WIN32_IDI_APPLICATION_ICON)
            if(nid.hIcon == null) { nid.uFlags = WIN32_NIF_MESSAGE | WIN32_NIF_TIP }
            var _tip = shell_wide_from_view(string_view("Chemical UI"), &raw mut nid.szTip[0], 128u)
            if(Shell_NotifyIconW(WIN32_NIM_ADD, &raw mut nid) == 0) {
                if(owns) { var _w = window::DestroyWindow(owner) }
                self.last_error.append_view(&string_view("Unsupported: Windows notification area is unavailable"))
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Unsupported, "Windows notification area is unavailable"))
            }
            // Balloon/toast content is delivered by NIM_MODIFY with NIF_INFO.
            var info = zeroed<Win32NotifyIconDataW>()
            info.cbSize = sizeof(Win32NotifyIconDataW) as u32
            info.hWnd = owner
            info.uID = uid
            info.uFlags = WIN32_NIF_INFO
            var _t = shell_wide_from_view(self.title.to_view(), &raw mut info.szInfoTitle[0], 64u)
            var _b = shell_wide_from_view(self.body.to_view(), &raw mut info.szInfo[0], 256u)
            info.dwInfoFlags = win32_notify_info_flag(self.icon.to_view())
            info.uTimeoutOrVersion = 5000u32
            if(Shell_NotifyIconW(WIN32_NIM_MODIFY, &raw mut info) == 0) {
                var _d = Shell_NotifyIconW(WIN32_NIM_DELETE, &raw mut nid)
                if(owns) { var _w = window::DestroyWindow(owner) }
                self.last_error.append_view(&string_view("Windows notification balloon could not be shown"))
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Windows notification balloon could not be shown"))
            }
            self.owner_hwnd = owner
            self.owns_owner = owns
            self.uid = uid
            self.tray_added = true
            self.open = true
            g_notify_refs = g_notify_refs + 1u32
            return Result.Ok<Unit,UiError>(Unit{})
        }
    }

    public func close(&mut self) {
        self.cleanup_tray()
        self.last_error.clear()
    }
}

// ===========================================================================
// Win32 GTK-compatible shell symbols (stubs for cross-platform compilation)
//
// The timeline-desktop app references GtkFileDialog / GtkNativeMenu /
// gtk_host_current / gtk_host_window from the GTK native shell. On Win32 there
// is no GTK host, so gtk_host_current() returns null and the app gracefully
// falls back to its typed fallbacks (text-input file picker, in-app menu).
// These stubs exist solely so the code compiles on Windows; they are never
// actually invoked at runtime because every call site checks host == null first.
// ===========================================================================

public func gtk_host_current() : *mut void { return null }

public unsafe func gtk_host_window(host : *mut void) : *mut void { return null }

@direct_init
public struct GtkNativeMenu {
    private var state : *mut void
    public func empty() : GtkNativeMenu { return GtkNativeMenu { state : null } }
    public func is_valid(&self) : bool { return false }
    public func item_count(&self) : u32 { return 0u32 }
    public func build(items : &[NativeMenuItem]) : Result<GtkNativeMenu, UiError> {
        return Result.Err<GtkNativeMenu,UiError>(UiError.make(ErrorCode.Platform, "native menu unavailable on Win32"))
    }
    public unsafe func show_at(&mut self, host : *mut void, x : float, y : float) : Result<Unit,UiError> {
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "native menu unavailable on Win32"))
    }
    public func close(&mut self) { }
}

@direct_init
public struct GtkFileDialog {
    private var state : *mut void
    public func empty() : GtkFileDialog { return GtkFileDialog { state : null } }
    public func is_valid(&self) : bool { return false }
    public func is_pending(&self) : bool { return false }
    public func status(&self) : NativeDialogStatus { return NativeDialogStatus.Failed }
    public func error(&self) : string_view { return "" }
    public func response_count(&self) : u32 { return 0u32 }
    public func last_response(&self) : int { return 0 }
    public unsafe func open(title : string_view, filters : &[NativeFileFilter], save : bool, parent : *mut void, start_path : string_view = "") : Result<GtkFileDialog,UiError> {
        return Result.Err<GtkFileDialog,UiError>(UiError.make(ErrorCode.Platform, "file dialog unavailable on Win32"))
    }
    public func run_modal(&mut self) : NativeDialogStatus { return NativeDialogStatus.Failed }
    public func take_path(&mut self) : Option<string> { return Option.None<string>() }
    public func set_filename(&mut self, path : string_view) : bool { return false }
    public func set_start_folder(&mut self, dir_path : string_view) : bool { return false }
    public func set_current_name(&mut self, name : string_view) : bool { return false }
    public func respond(&mut self, response : int) : bool { return false }
    public func respond_cancel(&mut self) : bool { return false }
    public func respond_accept(&mut self) : bool { return false }
    public func close(&mut self) { }
}

} // namespace ui_native
