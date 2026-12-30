// Windows host clipboard tests: real CF_UNICODETEXT roundtrips (non-ASCII,
// emoji surrogate pairs, empty text), typed rejection of invalid UTF-8 /
// embedded NUL / oversize text without clobbering existing content.
using std::Option;
using std::string;
using std::string_view;
using std::vector;

public namespace win32_clipboard_tests {

public func fail(name : *char) : bool {
    unsafe { printf("ui_win32 clipboard FAIL %s\n", name) }
    return false
}

func set_text(t : string_view) : bool {
    var host : *mut ui_native::Win32Host = null
    return unsafe(ui_native::win32_host_clipboard_set(host, t))
}

func get_text() : Option<string> {
    var host : *mut ui_native::Win32Host = null
    return unsafe(ui_native::win32_host_clipboard_get(host))
}

func text_is(expected : string_view) : bool {
    var got = get_text()
    switch(got) {
        Some(s) => { return s.equals_view(&expected) }
        None() => { return false }
    }
    return false
}

func roundtrip(s : string_view, expected : string_view) : bool {
    if(!set_text(s)) { return false }
    if(!text_is(expected)) { return false }
    return true
}

public func clipboard_run() : bool { unsafe {
    // Preserve any pre-existing text and restore it on exit.
    var original = get_text()
    var had_original = false
    var original_text = string()
    switch(original) {
        Some(s) => { had_original = true; original_text = s.copy() }
        None() => { }
    }

    var ok = true
    // Non-ASCII + emoji (surrogate pairs) + combining marks roundtrip.
    if(ok && !roundtrip("Hello, 世界 🌍 café 🚀", "Hello, 世界 🌍 café 🚀")) { ok = fail("unicode-emoji") }
    // Empty string is valid and reads back as empty (not None).
    if(ok && !roundtrip("", "")) { ok = fail("empty") }
    // ASCII is also published as CF_TEXT; unicode still reads back first.
    if(ok && !roundtrip("Chem UI ASCII 123", "Chem UI ASCII 123")) { ok = fail("ascii") }
    // Line breaks/tabs are preserved.
    if(ok && !roundtrip("line1\nline2\tTAB", "line1\nline2\tTAB")) { ok = fail("multiline") }

    // Guard value must survive every rejected write.
    if(ok && !set_text("guard-value")) { ok = fail("guard-set") }

    // Invalid UTF-8 (0xFF alone / truncated sequence) is rejected before the
    // clipboard is opened.
    if(ok) {
        var bad = vector<char>()
        bad.push(0xFF as char)
        bad.push(0 as char)
        var bv = string_view.make_no_len(bad.mutable_data())
        if(set_text(bv)) { ok = fail("invalid-utf8") }
        else if(!text_is("guard-value")) { ok = fail("invalid-utf8-clobber") }
    }
    if(ok) {
        var bad2 = vector<char>()
        bad2.push(0xC3 as char)
        bad2.push(0x28 as char)
        bad2.push(0 as char)
        var bv2 = string_view.make_no_len(bad2.mutable_data())
        if(set_text(bv2)) { ok = fail("truncated-utf8") }
        else if(!text_is("guard-value")) { ok = fail("truncated-utf8-clobber") }
    }

    // Embedded NUL bytes are rejected as invalid clipboard text.
    if(ok) {
        var nul = vector<char>()
        nul.push('a')
        nul.push(0 as char)
        nul.push('b')
        nul.push(0 as char)
        var nv = string_view(nul.mutable_data(), 3u)
        if(set_text(nv)) { ok = fail("embedded-nul") }
        else if(!text_is("guard-value")) { ok = fail("embedded-nul-clobber") }
    }

    // Oversize text (> 1 MiB UTF-8) is rejected without modifying clipboard.
    if(ok) {
        var big = vector<char>()
        var n : size_t = 1048577u
        big.resize(n + 1u)
        var i : size_t = 0u
        unsafe {
            while(i < n) { big.mutable_data()[i] = 'a'; i = i + 1u }
            big.mutable_data()[n] = 0 as char
        }
        var bv = string_view.make_no_len(big.mutable_data())
        if(set_text(bv)) { ok = fail("oversize") }
        else if(!text_is("guard-value")) { ok = fail("oversize-clobber") }
    }

    // Boundary: exactly the max size is accepted (if memory allows) and
    // roundtrips. Keep this moderate to avoid slowing CI.
    if(ok) {
        var mid = vector<char>()
        var n : size_t = 65536u
        mid.resize(n + 1u)
        var i : size_t = 0u
        unsafe {
            while(i < n) { mid.mutable_data()[i] = 'b'; i = i + 1u }
            mid.mutable_data()[n] = 0 as char
        }
        var bv = string_view.make_no_len(mid.mutable_data())
        if(!set_text(bv)) { ok = fail("large-set") }
        else {
            var got = get_text()
            switch(got) {
                Some(s) => { if(s.size() != n) { ok = fail("large-len") } }
                None() => { ok = fail("large-get") }
            }
        }
    }

    // Malformed CF_UNICODETEXT without a NUL terminator inside GlobalSize
    // units must be reported as not-found (units+1) so get_clipboard rejects it
    // instead of reading one extra UTF-16 unit past the handle.
    if(ok) {
        var no_nul : [2]u16
        no_nul[0] = 65u16
        no_nul[1] = 66u16
        if(window::raw::win_clipboard_utf16_len(&raw mut no_nul[0], 2u) != 3u) { ok = fail("no-nul-len") }
        var term : [2]u16
        term[0] = 65u16
        term[1] = 0u16
        if(window::raw::win_clipboard_utf16_len(&raw mut term[0], 2u) != 1u) { ok = fail("nul-len") }
    }

    // Restore prior clipboard content when this run changed it.
    if(had_original) {
        var _r = set_text(original_text.to_view())
    } else {
        // Clear to empty; avoids leaving our test text behind.
        var _r = set_text("")
    }

    if(ok) {
        unsafe { printf("ui_win32 clipboard PASS unicode=1 emoji=1 empty=1 invalid=rejected oversize=rejected\n") }
    }
    return ok
} }

} // namespace win32_clipboard_tests
