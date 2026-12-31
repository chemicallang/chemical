// P2.1 system-first font provider. No font bytes are embedded or loaded by
// default; discovery is bounded and only metadata is retained until a face is
// explicitly loaded. Download/cache is P2.1b.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_fonts {

@direct_init
public struct FontFace {
    var family : string_view
    var style : string_view
    var path : string_view
    var face_index : u32
    var weight : u16
    var italic : bool
    var has_glyf : bool
    var has_cff : bool
    var bitmap_only : bool
    var latin : bool
    var cjk : bool
    var emoji : bool
    var arabic : bool
    var hebrew : bool
    var devanagari : bool
    var thai : bool
    var bytes : u64
    var sha256 : string_view
}

@direct_init
public struct FontProviderStats {
    var discovered_faces : u32
    var scanned_files : u32
    var cache_hits : u32
    var cache_misses : u32
    var evictions : u32
    var loaded_faces : u32
    var failed_loads : u32
}

public struct FontRecord {
    var family : string
    var style : string
    var path : string
    var face_index : u32
    var weight : u16
    var italic : bool
    var has_glyf : bool
    var has_cff : bool
    var bitmap_only : bool
    var latin : bool
    var cjk : bool
    var emoji : bool
    var arabic : bool
    var hebrew : bool
    var devanagari : bool
    var thai : bool
    var bytes : u64
    var sha256 : string
}

public struct LoadedRecord {
    var handle : FontHandle
    var path : string
    var face_index : u32
    var record_index : u32
}

public struct FontProvider {
    internal var faces : vector<FontRecord>
    internal var loaded : vector<LoadedRecord>
    internal var max_faces : u32
    internal var max_loaded : u32
    internal var max_files : u32
    internal var max_bytes : u64
    internal var scanned_files : u32
    internal var cache_hits : u32
    internal var cache_misses : u32
    internal var evictions : u32
    internal var failed_loads : u32
    internal var next_generation : u32

    @make
    public func new(max_faces_ : u32 = 1024u32, max_loaded_ : u32 = 16u32, max_files_ : u32 = 1024u32, max_bytes_ : u64 = 33554432u64) : FontProvider {
        return FontProvider {
            faces : vector<FontRecord>(),
            loaded : vector<LoadedRecord>(),
            max_faces : max_faces_, max_loaded : max_loaded_,
            max_files : max_files_, max_bytes : max_bytes_,
            scanned_files : 0u32, cache_hits : 0u32, cache_misses : 0u32,
            evictions : 0u32, failed_loads : 0u32, next_generation : 1u32
        }
    }

    public func stats(&self) : FontProviderStats {
        return FontProviderStats {
            discovered_faces : self.faces.size() as u32,
            scanned_files : self.scanned_files,
            cache_hits : self.cache_hits,
            cache_misses : self.cache_misses,
            evictions : self.evictions,
            loaded_faces : self.loaded.size() as u32,
            failed_loads : self.failed_loads
        }
    }

    public func close(&mut self) {
        self.faces.clear()
        self.loaded.clear()
        self.scanned_files = 0u32
        self.cache_hits = 0u32
        self.cache_misses = 0u32
        self.evictions = 0u32
        self.failed_loads = 0u32
        // Bump the generation so any handle issued before close is stale even
        // if the provider is reused.
        self.next_generation = self.next_generation + 1u32
    }

    @delete
    func delete(&mut self) {
        self.close()
    }

    public func face_count(&self) : u32 { return self.faces.size() as u32 }

    public func face_at(&self, index : u32) : Option<FontFace> {
        if(index as size_t >= self.faces.size()) { return Option.None<FontFace>() }
        var r = unsafe(self.faces.get_ptr(index as size_t))
        unsafe {
            return Option.Some<FontFace>(FontFace {
                family : r.family.to_view(), style : r.style.to_view(), path : r.path.to_view(),
                face_index : r.face_index, weight : r.weight, italic : r.italic,
                has_glyf : r.has_glyf, has_cff : r.has_cff, bitmap_only : r.bitmap_only,
                latin : r.latin, cjk : r.cjk, emoji : r.emoji,
                arabic : r.arabic, hebrew : r.hebrew, devanagari : r.devanagari, thai : r.thai,
                bytes : r.bytes, sha256 : r.sha256.to_view()
            })
        }
    }

    public func find_face(&self, family : string_view) : Option<FontFace> {
        var i : size_t = 0u
        while(i < self.faces.size()) {
            var r = unsafe(self.faces.get_ptr(i))
            if(unsafe(same_family(r.family.to_view(), family))) { return self.face_at(i as u32) }
            i = i + 1u
        }
        return Option.None<FontFace>()
    }

    public func discover(&mut self) : u32 {
        var before = self.faces.size()
        var dirs = vector<path::PathBuf>()
        add_system_dirs(&raw mut dirs)
        var i : size_t = 0u
        while(i < dirs.size()) {
            var p = dirs.get_ptr(i)
            var selfp = self as *mut FontProvider
            scan_dir(selfp, unsafe(&p.as_path()), 0u32)
            i = i + 1u
        }
        comptime if(def.windows) { windows_font_registry_scan(self as *mut FontProvider) }
        sort_records(self as *mut FontProvider)
        return (self.faces.size() - before) as u32
    }

    public func load_path(&mut self, path_text : string_view) : Result<FontHandle,FontError> {
        if(!safe_path(path_text)) { return Result.Err<FontHandle,FontError>(FontError.CacheFailed()) }
        var data = read_bounded(path_text, self.max_bytes)
        if(data is Result.Err) { self.failed_loads = self.failed_loads + 1u32; return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var Ok(bytes) = data else return Result.Err<FontHandle,FontError>(FontError.InvalidFormat())
        var loaded = font::Font.load_face(bytes.as_span(), 0u16)
        if(loaded is Result.Err) { self.failed_loads = self.failed_loads + 1u32; return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var Ok(f) = loaded else return Result.Err<FontHandle,FontError>(FontError.InvalidFormat())
        var sha = provider_sha_hex(bytes.as_span())
        var rec = make_face(f, path_text, 0u32, bytes.size() as u64, sha.to_view())
        var ri = self.add_record(rec)
        return self.load_record(ri)
    }


    public func find(&mut self, family : string_view, weight : u16, italic : bool) : Result<FontHandle,FontError> {
        var best : i32 = -1
        var best_score : i32 = 0x7fffffff
        var i : size_t = 0u
        while(i < self.faces.size()) {
            var r = unsafe(self.faces.get_ptr(i))
            if(unsafe(same_family(r.family.to_view(), family))) {
                var score = unsafe(weight_distance(r.weight, weight))
                if(unsafe(r.italic) != italic) { score = score + 20i32 }
                if(unsafe(r.italic) && !italic) { score = score + 2i32 }
                if(score < best_score) { best_score = score; best = i as i32 }
            }
            i = i + 1u
        }
        if(best < 0i32) { self.cache_misses = self.cache_misses + 1u32; return Result.Err<FontHandle,FontError>(FontError.NotFound(string(family))) }
        return self.load_record(best as u32)
    }

    public func find_script(&mut self, script : u32, weight : u16, italic : bool) : Result<FontHandle,FontError> {
        var stack = FontStack.system()
        var i : size_t = 0u
        while(i < stack.fallback.size()) {
            var fb = stack.fallback[i]
            if(fb.script == script) {
                var j : size_t = 0u
                while(j < fb.families.size()) {
                    var hit = self.find(fb.families[j], weight, italic)
                    if(hit is Result.Ok) { return hit }
                    j = j + 1u
                }
            }
            i = i + 1u
        }
        // A system may expose the script under a localized family name not
        // present in the static stack; coverage is the final safe fallback.
        var i2 : size_t = 0u
        while(i2 < self.faces.size()) {
            var r = unsafe(self.faces.get_ptr(i2))
            var covered = false
            if(script == 0x48616E69u32) { covered = unsafe(r.cjk) }
            else if(script == 0x456D6F6Au32) { covered = unsafe(r.emoji) }
            else if(script == 0x41726162u32) { covered = unsafe(r.arabic) }
            else if(script == 0x48656272u32) { covered = unsafe(r.hebrew) }
            else if(script == 0x44657661u32) { covered = unsafe(r.devanagari) }
            else if(script == 0x54686169u32) { covered = unsafe(r.thai) }
            else if(script == 0x4C61746Eu32) { covered = unsafe(r.latin) }
            else { covered = false }
            if(covered) { return self.load_record(i2 as u32) }
            i2 = i2 + 1u
        }
        self.cache_misses = self.cache_misses + 1u32
        return Result.Err<FontHandle,FontError>(FontError.NotFound(string("script fallback")))
    }



    public func load_font(&self, handle : FontHandle) : Result<font::Font,font::FontError> {
        var i = handle.index()
        if(i as size_t >= self.loaded.size()) { return Result.Err<font::Font,font::FontError>(font::FontError.FileNotFound()) }
        var e = unsafe(self.loaded.get_ptr(i as size_t))
        if(unsafe(e.handle.generation()) != handle.generation()) { return Result.Err<font::Font,font::FontError>(font::FontError.FileNotFound()) }
        var pb = path::PathBuf.from(unsafe(e.path.to_view()))
        return font::Font.from_path_face(&pb.as_path(), unsafe(e.face_index) as u16)
    }

    public func face_for(&self, handle : FontHandle) : Option<FontFace> {
        var i = handle.index()
        if(i as size_t >= self.loaded.size()) { return Option.None<FontFace>() }
        var e = unsafe(self.loaded.get_ptr(i as size_t))
        if(unsafe(e.handle.generation()) != handle.generation()) { return Option.None<FontFace>() }
        return self.face_at(unsafe(e.record_index))
    }

    // Safe additive method over the raw provider_handle_at pointer surface.
    public func handle_at(&mut self, index : u32) : Result<FontHandle,FontError> {
        return unsafe(provider_handle_at(unsafe(self as *mut FontProvider), index))
    }

    public func add_record(&mut self, rec : FontRecord) : u32 {
        if(self.faces.size() as u32 >= self.max_faces) { return 0u32 }
        var i : size_t = 0u
        while(i < self.faces.size()) {
            var r = unsafe(self.faces.get_ptr(i))
            if(unsafe(provider_path_equals(r.path.to_view(), rec.path.to_view())) && unsafe(r.face_index) == rec.face_index) { return i as u32 }
            i = i + 1u
        }
        self.faces.push(rec)
        return (self.faces.size() - 1u) as u32
    }

    func load_record(&mut self, record_index : u32) : Result<FontHandle,FontError> {
        if(record_index as size_t >= self.faces.size()) { return Result.Err<FontHandle,FontError>(FontError.NotFound(string("font record"))) }
        var r = unsafe(self.faces.get_ptr(record_index as size_t))
        var i : size_t = 0u
        while(i < self.loaded.size()) {
            var e = unsafe(self.loaded.get_ptr(i))
            if(unsafe(e.record_index) == record_index) {
                self.cache_hits = self.cache_hits + 1u32
                return Result.Ok<FontHandle,FontError>(unsafe(e.handle))
            }
            i = i + 1u
        }
        if(self.loaded.size() as u32 >= self.max_loaded) {
            if(self.loaded.size() == 0u) { return Result.Err<FontHandle,FontError>(FontError.OutOfMemory()) }
            self.loaded.remove_last()
            self.evictions = self.evictions + 1u32
        }
        var rpath = unsafe(r.path.to_view())
        var rface = unsafe(r.face_index)
        // The record was validated by discovery or load_path. The provider does
        // not retain a Font (or its bytes); load_font materializes on demand.
        var slot = self.loaded.size() as u32
        var gen = self.next_generation
        self.next_generation = self.next_generation + 1u32
        var handle = FontHandle.make(slot, gen)
        self.loaded.push(LoadedRecord { handle : handle, path : string(rpath), face_index : rface, record_index : record_index })
        self.cache_misses = self.cache_misses + 1u32
        return Result.Ok<FontHandle,FontError>(handle)
    }
}

func provider_load_blob(p : *mut FontProvider, raw_bytes : *u8, raw_len : size_t, family_name : string_view) : Result<FontHandle,FontError> {
    unsafe {
        if(raw_bytes == null || raw_len == 0u || raw_len as u64 > p.max_bytes) { return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var loaded = font::Font.load(unsafe(std::span<u8>(raw_bytes, raw_len)))
        if(loaded is Result.Err) { p.failed_loads = p.failed_loads + 1u32; return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var Ok(f) = loaded else return Result.Err<FontHandle,FontError>(FontError.InvalidFormat())
        var raw_span = unsafe(std::span<u8>(raw_bytes, raw_len))
        var sha = provider_sha_hex(raw_span)
        var rec = make_face(f, family_name, 0u32, raw_len as u64, sha.to_view())
        var ri = p.add_record(rec)
        return p.load_record(ri)
    }
}

func provider_load_memory(p : *mut FontProvider, raw_bytes : *u8, raw_len : size_t, family_name : string_view) : Result<FontHandle,FontError> {
    unsafe {
        if(raw_bytes == null || raw_len == 0u || raw_len as u64 > p.max_bytes) { return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var loaded = font::Font.load(unsafe(std::span<u8>(raw_bytes, raw_len)))
        if(loaded is Result.Err) { p.failed_loads = p.failed_loads + 1u32; return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var Ok(f) = loaded else return Result.Err<FontHandle,FontError>(FontError.InvalidFormat())
        var raw_span = unsafe(std::span<u8>(raw_bytes, raw_len))
        var sha = provider_sha_hex(raw_span)
        var rec = make_face(f, family_name, 0u32, raw_len as u64, sha.to_view())
        var ri = p.add_record(rec)
        return p.load_record(ri)
    }
}

func same_family(a : string_view, b : string_view) : bool {
    if(a.size() != b.size()) { return false }
    var i : size_t = 0u
    while(i < a.size()) {
        var ca = a.get(i)
        var cb = b.get(i)
        if(ca.is_none() || cb.is_none()) { return false }
        var va : u8 = 0u8
        var vb : u8 = 0u8
        switch(ca) { Some(v) => { va = v as u8 } None() => { } }
        switch(cb) { Some(v) => { vb = v as u8 } None() => { } }
        if(va >= 65u8 && va <= 90u8) { va = va + 32u8 }
        if(vb >= 65u8 && vb <= 90u8) { vb = vb + 32u8 }
        if(va != vb) { return false }
        i = i + 1u
    }
    return true
}

func weight_distance(a : u16, b : u16) : i32 {
    var d = a as i32 - b as i32
    if(d < 0i32) { d = 0i32 - d }
    return d
}

func safe_path(p : string_view) : bool {
    if(p.size() == 0u || p.size() > 4096u) { return false }
    var i : size_t = 0u
    while(i < p.size()) {
        var c = p.get(i)
        if(c.is_none()) { return false }
        var ch : u8 = 0u8
        switch(c) { Some(v) => { ch = v as u8 } None() => { } }
        if(ch == 0u8) { return false }
        i = i + 1u
    }
    return !p.contains(&string_view(".."))
}

func is_font_name(name : string_view) : bool {
    if(name.size() < 4u) { return false }
    var n = name.size()
    var pd = name.get(n - 4u)
    var c0 = name.get(n - 3u)
    var c1 = name.get(n - 2u)
    var c2 = name.get(n - 1u)
    if(pd.is_none() || c0.is_none() || c1.is_none() || c2.is_none()) { return false }
    var dot : u8 = 0u8; var e0 : u8 = 0u8; var e1 : u8 = 0u8; var e2 : u8 = 0u8
    switch(pd) { Some(v) => { dot = v as u8 } None() => { } }
    switch(c0) { Some(v) => { e0 = v as u8 } None() => { } }
    switch(c1) { Some(v) => { e1 = v as u8 } None() => { } }
    switch(c2) { Some(v) => { e2 = v as u8 } None() => { } }
    if(dot != '.' as u8) { return false }
    if(e0 >= 65u8 && e0 <= 90u8) { e0 = e0 + 32u8 }
    if(e1 >= 65u8 && e1 <= 90u8) { e1 = e1 + 32u8 }
    if(e2 >= 65u8 && e2 <= 90u8) { e2 = e2 + 32u8 }
    if(e0 == 't' as u8 && e1 == 't' as u8 && (e2 == 'f' as u8 || e2 == 'c' as u8)) { return true }
    if(e0 == 'o' as u8 && e1 == 't' as u8 && (e2 == 'f' as u8 || e2 == 'c' as u8)) { return true }
    return false
}

func read_bounded(path_text : string_view, limit : u64) : Result<vector<u8>, UiError> {
    var pb = path::PathBuf.from(path_text)
    var md = fs::metadata(&pb.as_path())
    if(md is Result.Err) { return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.NotFound, "font path not found")) }
    var Ok(m) = md else return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.NotFound, "font metadata"))
    if(m.is_symlink || !m.is_file) { return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.InvalidArgument, "font path is not a regular file")) }
    if(m.len == 0u || m.len as u64 > limit) { return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.InvalidArgument, "font file size rejected")) }
    var rd = fs::read(&pb.as_path())
    if(rd is Result.Err) { return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.Io, "font read failed")) }
    var Ok(bytes) = rd else return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.Io, "font read result"))
    if(bytes.size() == 0u || bytes.size() as u64 > limit) { return Result.Err<vector<u8>, UiError>(UiError.make(ErrorCode.ResourceExhausted, "font file too large")) }
    return Result.Ok<vector<u8>, UiError>(bytes)
}

public unsafe func provider_handle_at(provider : *mut FontProvider, index : u32) : Result<FontHandle,FontError> {
    unsafe {
        if(index as size_t >= provider.faces.size()) { return Result.Err<FontHandle,FontError>(FontError.NotFound(string("face"))) }
        return provider.load_record(index)
    }
}

func provider_sha_hex(bytes : &[u8]) : string {
    var digest = crypto::sha256(bytes)
    var out = string(); var hex = "0123456789abcdef" as *char; var i:size_t=0u
    while(i<32u) {
        var b=digest[i]
        out.append(unsafe(hex[(b >> 4u8) as size_t]))
        out.append(unsafe(hex[(b & 15u8) as size_t]))
        i=i+1u
    }
    return out
}

func lower_compare(a : string_view, b : string_view) : i32 {
    var n=a.size(); if(b.size()<n){n=b.size()}
    var i:size_t=0u
    while(i<n) {
        var ca=a.get(i); var cb=b.get(i); if(ca.is_none()||cb.is_none()){break}
        var va:u8=0u8; var vb:u8=0u8
        switch(ca){Some(v)=>{va=v as u8}None()=>{}}
        switch(cb){Some(v)=>{vb=v as u8}None()=>{}}
        if(va>=65u8&&va<=90u8){va=va+32u8}; if(vb>=65u8&&vb<=90u8){vb=vb+32u8}
        if(va<vb){return -1i32}; if(va>vb){return 1i32}
        i=i+1u
    }
    if(a.size()<b.size()){return -1i32}; if(a.size()>b.size()){return 1i32}; return 0i32
}

func record_cmp(a : *mut FontRecord, b : *mut FontRecord) : i32 {
    unsafe {
        var c = lower_compare(a.family.to_view(), b.family.to_view())
        if(c != 0i32) { return c }
        c = lower_compare(a.style.to_view(), b.style.to_view())
        if(c != 0i32) { return c }
        if(a.weight < b.weight) { return -1i32 }; if(a.weight > b.weight) { return 1i32 }
        if(a.italic != b.italic) { if(a.italic) { return 1i32 }; return -1i32 }
        c = lower_compare(a.path.to_view(), b.path.to_view())
        if(c != 0i32) { return c }
        if(a.face_index < b.face_index) { return -1i32 }; if(a.face_index > b.face_index) { return 1i32 }
        return lower_compare(a.sha256.to_view(), b.sha256.to_view())
    }
}

func sort_records(provider : *mut FontProvider) {
    unsafe {
        var i:size_t=0u
        while(i<provider.faces.size()) {
            var j:size_t=0u
            while(j+1u<provider.faces.size()) {
                var a=provider.faces.get_ptr(j); var b=provider.faces.get_ptr(j+1u)
                if(record_cmp(a, b) > 0i32) {
                    std::swap<FontRecord>(unsafe(&mut *a), unsafe(&mut *b))
                }
                j=j+1u
            }
            i=i+1u
        }
    }
}

func make_face(f : font::Font, path_text : string_view, face_index : u32, bytes : u64, sha : string_view) : FontRecord {
    var family = string()
    if(f.family().size() > 0u) { family.append_view(&f.family()) }
    else { var pb=path::PathBuf.from(path_text); family = pb.as_string() }
    var style = string()
    style.append_view(&f.style())
    var latin = f.glyph(0x41u32) is Result.Ok
    var cjk = f.glyph(0x4E2Du32) is Result.Ok
    var emoji = f.glyph(0x1F600u32) is Result.Ok
    var arabic = f.glyph(0x0627u32) is Result.Ok
    var hebrew = f.glyph(0x05D0u32) is Result.Ok
    var devanagari = f.glyph(0x0915u32) is Result.Ok
    var thai = f.glyph(0x0E01u32) is Result.Ok
    return FontRecord {
        family : family, style : style, path : string(path_text),
        face_index : face_index, weight : f.weight(), italic : f.is_italic(),
        has_glyf : f.has_glyf(), has_cff : f.has_cff(),
        bitmap_only : !f.has_glyf() && !f.has_cff(),
        latin : latin, cjk : cjk, emoji : emoji,
        arabic : arabic, hebrew : hebrew, devanagari : devanagari, thai : thai,
        bytes : bytes, sha256 : string(sha)
    }
}

func add_system_dirs(out : *mut vector<path::PathBuf>) {
    unsafe {
        comptime if(def.windows) {
            var windir = environment::get("WINDIR")
            if(windir.is_none()) { windir = environment::get("SystemRoot") }
            var got_sys = false
            if(windir.is_some()) {
                switch(windir) { Some(v) => { if(v.size() > 0u) { got_sys = true; out.push(path::PathBuf.from(v.to_view()).join(&path::PathBuf.from("Fonts").as_path())) } } None() => { } }
            }
            if(!got_sys) { out.push(path::PathBuf.from("C:/Windows/Fonts")) }
            var local = environment::get("LOCALAPPDATA")
            if(local.is_some()) {
                switch(local) { Some(v) => { if(v.size() > 0u) { out.push(path::PathBuf.from(v.to_view()).join(&path::PathBuf.from("Microsoft/Windows/Fonts").as_path())) } } None() => { } }
            }
        } else if(def.macos) {
            out.push(path::PathBuf.from("/System/Library/Fonts"))
            out.push(path::PathBuf.from("/Library/Fonts"))
            var home = environment::get("HOME")
            if(home.is_some()) {
                switch(home) { Some(v) => { if(v.size() > 0u) { out.push(path::PathBuf.from(v.to_view()).join(&path::PathBuf.from("Library/Fonts").as_path())) } } None() => { } }
            }
        } else {
            out.push(path::PathBuf.from("/usr/share/fonts"))
            out.push(path::PathBuf.from("/usr/local/share/fonts"))
            var home = environment::get("HOME")
            if(home.is_some()) {
                switch(home) { Some(v) => {
                    if(v.size() > 0u) {
                        var h = path::PathBuf.from(v.to_view())
                        out.push(h.join(&path::PathBuf.from(".local/share/fonts").as_path()))
                        out.push(h.join(&path::PathBuf.from(".fonts").as_path()))
                    }
                } None() => { } }
            }
        }
    }
}

func scan_dir(provider : *mut FontProvider, dir : &path::Path, depth : u32) {
    unsafe {
        if(depth > 4u32) { return }
        var rd = fs::read_dir(dir)
        if(rd is Result.Err) { return }
        var Ok(entries) = rd else return
        var i : size_t = 0u
        while(i < entries.size()) {
            var e = entries.get_ptr(i)
            var ep = e.path()
            var emd = fs::metadata(&ep.as_path())
            if(emd is Result.Ok) {
                var Ok(em) = emd else return
                if(!em.is_symlink) {
                    if(em.is_dir) { scan_dir(provider, &ep.as_path(), depth + 1u32) }
                    else {
                        var name = e.file_name()
                        if(is_font_name(name.to_view())) { scan_font_file(provider, ep.as_view(), ep.as_path()) }
                    }
                }
            }
            i = i + 1u
        }
    }
}

func provider_path_equals(a : string_view, b : string_view) : bool {
    if(a.size() != b.size()) { return false }
    var i : size_t = 0u
    while(i < a.size()) {
        var ca = unsafe(a.data()[i]) as u8
        var cb = unsafe(b.data()[i]) as u8
        comptime if(def.windows) {
            if(ca == '/' as u8) { ca = '\\' as u8 }
            if(cb == '/' as u8) { cb = '\\' as u8 }
            if(ca >= 65u8 && ca <= 90u8) { ca = ca + 32u8 }
            if(cb >= 65u8 && cb <= 90u8) { cb = cb + 32u8 }
        }
        if(ca != cb) { return false }
        i = i + 1u
    }
    return true
}

func provider_has_path(p : *mut FontProvider, path_text : string_view) : bool {
    unsafe {
        var i : size_t = 0u
        while(i < p.faces.size()) {
            var r = p.faces.get_ptr(i)
            if(provider_path_equals(r.path.to_view(), path_text)) { return true }
            i = i + 1u
        }
    }
    return false
}

func scan_font_file(provider : *mut FontProvider, path_text : string_view, path_ref : &path::Path) {
    unsafe {
        var p = provider
        if(p.scanned_files >= p.max_files) { return }
        // Directory and registry scans can surface the same file; skip already
        // indexed paths before spending a read/parse and max_files budget.
        if(provider_has_path(p, path_text)) { return }
        var md = fs::metadata(path_ref)
        if(md is Result.Err) { return }
        var Ok(m) = md else return
        if(m.is_symlink || !m.is_file || m.len == 0u || m.len as u64 > p.max_bytes) { return }
        p.scanned_files = p.scanned_files + 1u32
        var rd = fs::read(path_ref)
        if(rd is Result.Err) { return }
        var Ok(bytes) = rd else return
        if(bytes.size() == 0u || bytes.size() as u64 > p.max_bytes) { return }
        var count = font::collection_face_count(bytes.as_span())
        if(count == 0u32) { return }
        var sha = provider_sha_hex(bytes.as_span())
        var face_limit = count
        if(face_limit > 4u32) { face_limit = 4u32 }
        var fi : u32 = 0u32
        while(fi < face_limit) {
            if(p.faces.size() as u32 >= p.max_faces) { return }
            var loaded = font::Font.load_face(bytes.as_span(), fi as u16)
            if(loaded is Result.Ok) {
                var Ok(f) = loaded else return
                var rec = make_face(f, path_text, fi, bytes.size() as u64, sha.to_view())
                var _ = p.add_record(rec)
            }
            fi = fi + 1u32
        }
    }
}

@thread_local @never_destructed
var g_provider : FontProvider
@thread_local @never_destructed
var g_provider_ready : bool = false
@thread_local @never_destructed
var g_default_handle : FontHandle
@thread_local @never_destructed
var g_default_ready : bool = false

func provider() : *mut FontProvider {
    unsafe {
        if(!g_provider_ready) {
            g_provider = FontProvider.new()
            g_provider_ready = true
        }
        return &raw mut g_provider
    }
}

public func shutdown() {
    shutdown_cache()
    unsafe {
        if(g_provider_ready) {
            g_provider.close()
            g_provider_ready = false
        }
        g_default_handle = FontHandle.make(0u32, 0u32)
        g_default_ready = false
    }
}

public func system_stack() : FontStack {
    return FontStack.system()
}

public func add_file(path : string_view) : Result<FontHandle,FontError> {
    var p = unsafe(provider())
    return unsafe(p.load_path(path))
}

public func add_bytes(bytes : &[u8], name : string_view) : Result<FontHandle,FontError> {
    var p = unsafe(provider())
    return provider_load_memory(p, bytes.data(), bytes.size(), name)
}

public func set_default(handle : FontHandle) {
    unsafe { g_default_handle = handle; g_default_ready = true }
}

public func default_handle() : FontHandle {
    unsafe {
        if(g_default_ready) { return g_default_handle }
    }
    return FontHandle.make(0u32, 0u32)
}

public func fetch(url : string_view, sha256 : string_view) : Result<FontHandle,FontError> {
    return Result.Err<FontHandle,FontError>(FontError.DownloadFailed())
}
public func fetch_async(url : string_view, sha256 : string_view) : FontRequest { return FontRequest {} }
public func use_inter_latin() : Result<FontHandle,FontError> {
    return Result.Err<FontHandle,FontError>(FontError.DownloadFailed())
}

} // namespace ui_fonts
