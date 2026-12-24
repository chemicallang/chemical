// Windows-only direct launcher for `ui_cli run`.
//
// The shared process::Command wrapper on Windows runs every command through
// `cmd /c`, so its Child pid is cmd.exe, not the app, and bInheritHandles=TRUE
// leaks the CLI's stdio pipe handles into the debug app. Here we call
// CreateProcessA directly with the real app path, bInheritHandles=FALSE, and
// CREATE_NO_WINDOW so the reported pid is the app pid and `ui_cli run` returns
// as soon as the CLI exits even when its stdout is captured through a pipe.
public namespace ui_cli {

using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

if(def.windows) {
    @dllimport @stdcall @extern func TerminateProcess(hProcess : HANDLE, uExitCode : UINT) : BOOL

    const WIN_WAIT_OBJECT_0 : DWORD = 0 as DWORD
    const WIN_CREATE_NO_WINDOW : DWORD = 0x08000000 as DWORD

    func win_quote_arg(out : &mut string, arg : string_view) {
        out.append('"')
        var backslashes : size_t = 0u
        var i : size_t = 0u
        while(i < arg.size()) {
            var c = unsafe(arg.data()[i]) as u8
            if(c == 92u8) {
                backslashes = backslashes + 1u
            } else if(c == 34u8) {
                var k : size_t = 0u
                while(k < backslashes) { out.append('\\'); k = k + 1u }
                backslashes = 0u
                out.append('\\')
                out.append('"')
            } else {
                while(backslashes > 0u) {
                    out.append('\\')
                    backslashes = backslashes - 1u
                }
                out.append(c as char)
            }
            i = i + 1u
        }
        // Trailing backslashes precede the closing quote, so each one must be
        // doubled or it would escape the quote under CommandLineToArgvW rules.
        while(backslashes > 0u) {
            out.append('\\')
            out.append('\\')
            backslashes = backslashes - 1u
        }
        out.append('"')
    }

    /// A directly-spawned Windows app process. Drop closes the process handle.
    public struct SpawnedApp {
        internal var pid_val : int
        internal var handle : usize

        public func pid(&self) : int { return self.pid_val }

        /// Some(exit_code) once the process has exited, None while it runs.
        public func try_exit_code(&mut self) : Option<int> {
            if(self.handle == 0) { return Option.None<int>() }
            var h = self.handle as HANDLE
            var rc = unsafe(WaitForSingleObject(h, 0u32))
            if(rc != WIN_WAIT_OBJECT_0) { return Option.None<int>() }
            var code : DWORD = 0 as DWORD
            var ok = unsafe(GetExitCodeProcess(h, &raw mut code))
            if(ok == 0) { return Option.None<int>() }
            return Option.Some<int>(code as int)
        }

        public func kill(&mut self) {
            if(self.handle == 0) { return }
            var h = self.handle as HANDLE
            var _ = unsafe(TerminateProcess(h, 1u32))
        }

        public func close(&mut self) {
            if(self.handle == 0) { return }
            var h = self.handle as HANDLE
            unsafe { CloseHandle(h) }
            self.handle = 0
        }

        @delete
        func delete(&mut self) {
            self.close()
        }
    }

    /// Spawn `app_path` with `args` using CreateProcessA directly, without a
    /// cmd.exe hop and without inheriting parent process handles.
    public func spawn_detached(app_path : string_view, args : &vector<string>) : Result<SpawnedApp, UiCliError> {
        if(app_path.size() == 0u) {
            return Result.Err<SpawnedApp, UiCliError>(UiCliError.Usage(string("run needs an app path")))
        }
        var app_c = string(app_path)
        app_c.append(0 as char)
        var cmd = string()
        win_quote_arg(&mut cmd, app_path)
        var i : size_t = 0u
        while(i < args.size()) {
            cmd.append(' ')
            var argp = args.get_ptr(i)
            var arg = unsafe(&*argp)
            win_quote_arg(&mut cmd, arg.to_view())
            i = i + 1u
        }
        cmd.append(0 as char)
        var si = zeroed<STARTUPINFOA>()
        si.cb = sizeof(STARTUPINFOA) as DWORD
        var pi = zeroed<PROCESS_INFORMATION>()
        var ok = unsafe(CreateProcessA(
            app_c.data() as LPCSTR,
            cmd.mutable_data() as LPSTR,
            null,
            null,
            0, // bInheritHandles = FALSE: never leak CLI stdio pipes into the app
            WIN_CREATE_NO_WINDOW,
            null,
            null,
            &raw mut si,
            &raw mut pi
        ))
        if(ok == 0) {
            return Result.Err<SpawnedApp, UiCliError>(UiCliError.App(0, string("LaunchFailed"), string("cannot launch the app"), string()))
        }
        unsafe { CloseHandle(pi.hThread) }
        var pid = 0
        var handle : usize = 0
        unsafe {
            pid = pi.dwProcessId as int
            handle = pi.hProcess as usize
        }
        return Result.Ok<SpawnedApp, UiCliError>(SpawnedApp { pid_val : pid, handle : handle })
    }
}

} // namespace ui_cli
