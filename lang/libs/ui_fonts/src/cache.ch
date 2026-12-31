// P2.1b bounded font cache. No network is used unless an explicit injected
// transport is installed and the source opts in with allow_network.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_fonts {

@direct_init
public struct FontSource {
    var path : string_view
    var url : string_view
    var sha256 : string_view
    var bytes : u64
    var license : string_view
    var source_url : string_view
    var version : string_view
    var allow_network : bool
}

@direct_init
public struct CachePut {
    var family : string_view
    var style : string_view
    var variant_name : string_view
    var expected_sha : string_view
    var license : string_view
    var source_url : string_view
    var version : string_view
    var pinned : bool
}

@direct_init
public struct FontCacheRecord {
    var key : string_view
    var family : string_view
    var style : string_view
    var variant_name : string_view
    var path : string_view
    var sha256 : string_view
    var bytes : u64
    var license : string_view
    var source_url : string_view
    var version : string_view
    var pinned : bool
    var last_used : u64
}

public type FontFetchTransport = (url : string_view, max_bytes : u64) => Result<vector<u8>, FontError>
@thread_local @never_destructed
var g_fetch_transport : FontFetchTransport
public func set_fetch_transport(transport : FontFetchTransport) { unsafe { g_fetch_transport = transport } }
public func clear_fetch_transport() { unsafe { g_fetch_transport = null } }

@direct_init
public struct CacheEntry {
    var key : string
    var family : string
    var style : string
    var variant_name : string
    var file_name : string
    var path : string
    var sha256 : string
    var bytes : u64
    var license : string
    var source_url : string
    var version : string
    var pinned : bool
    var last_used : u64
}

public struct FontCache {
    internal var dir : string
    internal var records : vector<CacheEntry>
    internal var manifest : string
    internal var provider : FontProvider
    internal var max_entries : u32
    internal var max_bytes : u64
    internal var next_seq : u64
    internal var hits : u32
    internal var misses : u32
    internal var evictions : u32
    internal var closed : bool

    @make
    public func new() : FontCache {
        return FontCache {
            dir : string(), records : vector<CacheEntry>(), manifest : string(),
            provider : FontProvider.new(), max_entries : 16u32,
            max_bytes : 32u64 << 20u64, next_seq : 1u64,
            hits : 0u32, misses : 0u32, evictions : 0u32, closed : false
        }
    }

    public func open(dir_text : string_view, max_entries_ : u32 = 16u32, max_bytes_ : u64 = 33554432u64) : Result<FontCache,FontError> {
        if(!safe_cache_path(dir_text)) { return Result.Err<FontCache,FontError>(FontError.CacheFailed()) }
        var pb = path::PathBuf.from(dir_text)
        if(!fs::exists(&pb.as_path())) {
            var made = fs::create_dir_all(&pb.as_path())
            if(made is Result.Err) { return Result.Err<FontCache,FontError>(FontError.CacheFailed()) }
        }
        var md = fs::metadata(&pb.as_path())
        if(md is Result.Err) { return Result.Err<FontCache,FontError>(FontError.CacheFailed()) }
        var Ok(m) = md else return Result.Err<FontCache,FontError>(FontError.CacheFailed())
        if(m.is_symlink || !m.is_dir) { return Result.Err<FontCache,FontError>(FontError.CacheFailed()) }
        var c = FontCache.new()
        c.dir = string(dir_text)
        c.max_entries = max_entries_
        c.max_bytes = max_bytes_
        c.manifest = string(dir_text)
        c.manifest.append_view(&string_view("/manifest.txt"))
        var lr = load_manifest(&raw mut c)
        if(lr is Result.Err) { return Result.Err<FontCache,FontError>(FontError.CacheFailed()) }
        return Result.Ok<FontCache,FontError>(c)
    }

    public func close(&mut self) {
        if(self.closed) { return }
        self.records.clear()
        self.provider.close()
        self.closed = true
        self.hits = 0u32
        self.misses = 0u32
        self.evictions = 0u32
    }


    @delete
    func delete(&mut self) { self.close() }

    public func count(&self) : u32 { return self.records.size() as u32 }
    public func hits_value(&self) : u32 { return self.hits }
    public func misses_value(&self) : u32 { return self.misses }
    public func evictions_value(&self) : u32 { return self.evictions }

    // Safe additive methods over the raw cache_* pointer surface.
    public func record_at(&self, index : u32) : Option<FontCacheRecord> {
        return unsafe(cache_record_at(unsafe(self as *mut FontCache), index))
    }
    public func find_entry(&mut self, family : string_view, style : string_view, variant_name : string_view) : Result<FontCacheRecord,FontError> {
        return unsafe(cache_find_entry(unsafe(self as *mut FontCache), family, style, variant_name))
    }
    public func load_entry(&mut self, family : string_view, style : string_view, variant_name : string_view) : Result<FontHandle,FontError> {
        return unsafe(cache_load_entry(unsafe(self as *mut FontCache), family, style, variant_name))
    }
    public func load_font(&self, handle : FontHandle) : Result<font::Font,font::FontError> {
        return unsafe(cache_load_font(unsafe(self as *mut FontCache), handle))
    }
    public func pin_family(&mut self, family : string_view) : Result<u32,FontError> {
        return unsafe(cache_pin_family(unsafe(self as *mut FontCache), family))
    }
    public func unpin_family(&mut self, family : string_view) : Result<u32,FontError> {
        return unsafe(cache_unpin_family(unsafe(self as *mut FontCache), family))
    }
    public func store_file(&mut self, source_path : string_view, spec : &CachePut) : Result<FontHandle,FontError> {
        return unsafe(cache_store_file(unsafe(self as *mut FontCache), source_path, spec))
    }
    public func store_bytes(&mut self, bytes : &[u8], spec : &CachePut) : Result<FontHandle,FontError> {
        return unsafe(cache_store_bytes(unsafe(self as *mut FontCache), bytes, spec))
    }
    public func add_source(&mut self, source : &FontSource, spec : &CachePut) : Result<FontHandle,FontError> {
        return unsafe(cache_add_source(unsafe(self as *mut FontCache), source, spec))
    }
    public func bytes_used(&self) : u64 {
        return unsafe(cache_bytes_used(unsafe(self as *mut FontCache)))
    }
}

// ── helpers ────────────────────────────────────────────────────────────────

public unsafe func cache_record_at(cache : *FontCache, index : u32) : Option<FontCacheRecord> {
    unsafe {
        if(index as size_t >= cache.records.size()) { return Option.None<FontCacheRecord>() }
        var e=cache.records.get_ptr(index as size_t)
        var rec=FontCacheRecord {
            key:e.key.to_view(), family:e.family.to_view(), style:e.style.to_view(),
            variant_name:e.variant_name.to_view(), path:e.path.to_view(), sha256:e.sha256.to_view(),
            bytes:e.bytes, license:e.license.to_view(), source_url:e.source_url.to_view(),
            version:e.version.to_view(), pinned:e.pinned, last_used:e.last_used
        }
        return Option.Some<FontCacheRecord>(rec)
    }
}

public unsafe func cache_find_entry(cache : *mut FontCache, family : string_view, style : string_view, variant_name : string_view) : Result<FontCacheRecord,FontError> {
    unsafe {
        if(cache.closed) { return Result.Err<FontCacheRecord,FontError>(FontError.CacheFailed()) }
        var i:size_t=0u
        while(i<cache.records.size()) {
            var e=cache.records.get_ptr(i)
            if(family_equal(e.family.to_view(), family) && family_equal(e.style.to_view(), style) && family_equal(e.variant_name.to_view(), variant_name)) {
                if(!file_exists_valid(e.path.to_view(), e.sha256.to_view(), e.bytes)) {
                    var bad_path=e.path.copy()
                    cache.records.remove(i)
                    var _ = fs::remove_file(&path::PathBuf.from(bad_path.to_view()).as_path())
                    var _m=write_manifest(cache)
                    return Result.Err<FontCacheRecord,FontError>(FontError.InvalidFormat())
                }
                e.last_used=cache.next_seq; cache.next_seq=cache.next_seq+1u64
                var _m=write_manifest(cache)
                cache.hits=cache.hits+1u32
                var got=cache_record_at(cache, i as u32)
                switch(got) {
                    Some(v) => { return Result.Ok<FontCacheRecord,FontError>(v) }
                    None() => { }
                }
                return Result.Err<FontCacheRecord,FontError>(FontError.NotFound(string(family)))
            }
            i=i+1u
        }
        cache.misses=cache.misses+1u32
        return Result.Err<FontCacheRecord,FontError>(FontError.NotFound(string(family)))
    }
}

public unsafe func cache_load_entry(cache : *mut FontCache, family : string_view, style : string_view, variant_name : string_view) : Result<FontHandle,FontError> {
    unsafe {
        var rec=cache_find_entry(cache, family, style, variant_name)
        if(rec is Result.Err) { return Result.Err<FontHandle,FontError>(FontError.NotFound(string(family))) }
        var Ok(r)=rec else return Result.Err<FontHandle,FontError>(FontError.NotFound(string(family)))
        return cache.provider.load_path(r.path)
    }
}

public unsafe func cache_load_font(cache : *mut FontCache, handle : FontHandle) : Result<font::Font,font::FontError> {
    unsafe { return cache.provider.load_font(handle) }
}

public unsafe func cache_pin_family(cache : *mut FontCache, family : string_view) : Result<u32,FontError> {
    unsafe {
        var n:u32=0u; var i:size_t=0u
        while(i<cache.records.size()) {
            var e=cache.records.get_ptr(i)
            if(family_equal(e.family.to_view(), family)) { e.pinned=true; n=n+1u32 }
            i=i+1u
        }
        if(n==0u32) { return Result.Err<u32,FontError>(FontError.NotFound(string(family))) }
        var _m=write_manifest(cache)
        return Result.Ok<u32,FontError>(n)
    }
}

public unsafe func cache_unpin_family(cache : *mut FontCache, family : string_view) : Result<u32,FontError> {
    unsafe {
        var n:u32=0u; var i:size_t=0u
        while(i<cache.records.size()) {
            var e=cache.records.get_ptr(i)
            if(family_equal(e.family.to_view(), family)) { e.pinned=false; n=n+1u32 }
            i=i+1u
        }
        if(n==0u32) { return Result.Err<u32,FontError>(FontError.NotFound(string(family))) }
        var _m=write_manifest(cache)
        return Result.Ok<u32,FontError>(n)
    }
}

public unsafe func cache_store_file(cache : *mut FontCache, source_path : string_view, spec : &CachePut) : Result<FontHandle,FontError> {
    unsafe {
        if(!safe_cache_path(source_path)) { return Result.Err<FontHandle,FontError>(FontError.CacheFailed()) }
        var data = read_file_bounded(source_path, cache.max_bytes)
        if(data is Result.Err) { return Result.Err<FontHandle,FontError>(FontError.CacheFailed()) }
        var Ok(bytes) = data else return Result.Err<FontHandle,FontError>(FontError.CacheFailed())
        return cache_store_bytes(cache, bytes.as_span(), spec)
    }
}

public unsafe func cache_store_bytes(cache : *mut FontCache, bytes : &[u8], spec : &CachePut) : Result<FontHandle,FontError> {
    unsafe {
        if(cache.closed) { return Result.Err<FontHandle,FontError>(FontError.CacheFailed()) }
        if(bytes.size() == 0u || bytes.size() as u64 > cache.max_bytes) { return Result.Err<FontHandle,FontError>(FontError.CacheFailed()) }
        var actual = sha_hex(bytes)
        if(spec.expected_sha.size() > 0u && !hex_equal(actual.to_view(), spec.expected_sha)) { return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        if(actual.size() != 64u) { return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
        var key = make_key(spec.family, spec.style, spec.variant_name, actual.to_view())
        var existing = find_key(cache, key.to_view())
        if(existing >= 0i32) {
            var e = cache.records.get_ptr(existing as size_t)
            e.last_used = cache.next_seq; cache.next_seq = cache.next_seq + 1u64
            e.pinned = e.pinned || spec.pinned
            var _ = write_manifest(cache)
            return cache_load_key(cache, actual.to_view())
        }
        var file_name = string(actual.to_view()); file_name.append_view(&string_view(".font"))
        var file_path = cache.dir.copy(); file_path.append_view(&string_view("/")); file_path.append_view(&file_name.to_view())
        if(!file_exists_valid(file_path.to_view(), actual.to_view(), bytes.size() as u64)) {
            var wr = write_atomic(file_path.to_view(), bytes)
            if(wr is Result.Err) { return Result.Err<FontHandle,FontError>(FontError.CacheFailed()) }
            if(!file_exists_valid(file_path.to_view(), actual.to_view(), bytes.size() as u64)) {
                var _bad = fs::remove_file(&path::PathBuf.from(file_path.to_view()).as_path())
                return Result.Err<FontHandle,FontError>(FontError.CacheFailed())
            }
        }
        while(cache.records.size() as u32 >= cache.max_entries || cache_bytes_used(cache) + (bytes.size() as u64) > cache.max_bytes) {
            if(!evict_one(cache)) {
                var _ = fs::remove_file(&path::PathBuf.from(file_path.to_view()).as_path())
                return Result.Err<FontHandle,FontError>(FontError.CacheFailed())
            }
        }
        cache.records.push(CacheEntry {
            key:key, family:string(spec.family), style:string(spec.style), variant_name:string(spec.variant_name),
            file_name:file_name, path:file_path, sha256:actual, bytes:bytes.size() as u64,
            license:string(spec.license), source_url:string(spec.source_url), version:string(spec.version),
            pinned:spec.pinned, last_used:cache.next_seq
        })
        cache.next_seq = cache.next_seq + 1u64
        var _m = write_manifest(cache)
        return cache_load_key(cache, actual.to_view())
    }
}

public unsafe func cache_add_source(cache : *mut FontCache, source : &FontSource, spec : &CachePut) : Result<FontHandle,FontError> {
    unsafe {
        if(source.path.size() > 0u) { return cache_store_file(cache, source.path, spec) }
        if(source.url.size() > 0u) {
            if(is_file_url(source.url)) {
                var p = file_url_path(source.url)
                if(p.is_none()) { return Result.Err<FontHandle,FontError>(FontError.DownloadFailed()) }
                var Some(pp)=p else return Result.Err<FontHandle,FontError>(FontError.DownloadFailed())
                return cache_store_file(cache, pp, spec)
            }
            if(!source.allow_network) { return Result.Err<FontHandle,FontError>(FontError.DownloadFailed()) }
            if(g_fetch_transport == null) { return Result.Err<FontHandle,FontError>(FontError.DownloadFailed()) }
            var fetched = g_fetch_transport(source.url, cache.max_bytes)
            if(fetched is Result.Err) { return Result.Err<FontHandle,FontError>(FontError.DownloadFailed()) }
            var Ok(bytes)=fetched else return Result.Err<FontHandle,FontError>(FontError.DownloadFailed())
            if(source.bytes > 0u64 && bytes.size() as u64 != source.bytes) { return Result.Err<FontHandle,FontError>(FontError.InvalidFormat()) }
            return cache_store_bytes(cache, bytes.as_span(), spec)
        }
        return Result.Err<FontHandle,FontError>(FontError.DownloadFailed())
    }
}

func cache_load_key(cache : *mut FontCache, key_sha : string_view) : Result<FontHandle,FontError> {
    unsafe {
        var i:size_t=0u
        while(i<cache.records.size()) {
            var e=cache.records.get_ptr(i)
            if(hex_equal(e.sha256.to_view(), key_sha)) { return cache.provider.load_path(e.path.to_view()) }
            i=i+1u
        }
        return Result.Err<FontHandle,FontError>(FontError.CacheFailed())
    }
}

public unsafe func cache_bytes_used(cache : *FontCache) : u64 {
    unsafe {
        var n:u64=0u64; var i:size_t=0u
        while(i<cache.records.size()) { n=n+cache.records.get_ptr(i).bytes; i=i+1u }
        return n
    }
}

func family_equal(a : string_view, b : string_view) : bool {
    if(a.size() != b.size()) { return false }
    var i:size_t=0u
    while(i<a.size()) {
        var ca=a.get(i); var cb=b.get(i)
        if(ca.is_none() || cb.is_none()) { return false }
        var va:u8=0u8; var vb:u8=0u8
        switch(ca){Some(v)=>{va=v as u8}None()=>{}}
        switch(cb){Some(v)=>{vb=v as u8}None()=>{}}
        if(va>=65u8 && va<=90u8){va=va+32u8}
        if(vb>=65u8 && vb<=90u8){vb=vb+32u8}
        if(va!=vb){return false}
        i=i+1u
    }
    return true
}

func safe_cache_path(p : string_view) : bool {
    if(p.size()==0u || p.size()>4096u) { return false }
    var i:size_t=0u
    while(i<p.size()) {
        var c=p.get(i); if(c.is_none()){return false}
        var ch:u8=0u8; switch(c){Some(v)=>{ch=v as u8}None()=>{}}
        if(ch==0u8){return false}
        i=i+1u
    }
    return !p.contains(&string_view(".."))
}

func sha_hex(bytes : &[u8]) : string {
    var digest = crypto::sha256(bytes)
    var out=string()
    var hex="0123456789abcdef" as *char
    var i:size_t=0u
    while(i<32u) {
        var b=digest[i]
        out.append(unsafe(hex[(b >> 4u8) as size_t]))
        out.append(unsafe(hex[(b & 15u8) as size_t]))
        i=i+1u
    }
    return out
}

func hex_equal(a : string_view, b : string_view) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u
    while(i<a.size()) {
        var ca=a.get(i); var cb=b.get(i); if(ca.is_none()||cb.is_none()){return false}
        var va:u8=0u8; var vb:u8=0u8
        switch(ca){Some(v)=>{va=v as u8}None()=>{}}
        switch(cb){Some(v)=>{vb=v as u8}None()=>{}}
        if(va>=65u8&&va<=90u8){va=va+32u8}; if(vb>=65u8&&vb<=90u8){vb=vb+32u8}
        if(va!=vb){return false}; i=i+1u
    }
    return true
}

func make_key(family : string_view, style : string_view, variant_name : string_view, sha : string_view) : string {
    var k=string(family); k.append('|'); k.append_view(&style); k.append('|'); k.append_view(&variant_name); k.append('|'); k.append_view(&sha); return k
}

func find_key(cache : *FontCache, key : string_view) : i32 {
    unsafe {
    var i:size_t=0u
    while(i<cache.records.size()) {
        var e=cache.records.get_ptr(i)
        if(e.key.to_view().equals(&key)) { return i as i32 }
        i=i+1u
    }
    return -1i32    }
}


func read_file_bounded(path_text : string_view, limit : u64) : Result<vector<u8>,UiError> {
    var pb=path::PathBuf.from(path_text)
    var md=fs::metadata(&pb.as_path())
    if(md is Result.Err){return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.NotFound,"cache source missing"))}
    var Ok(m)=md else return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.NotFound,"cache source metadata"))
    if(m.is_symlink || !m.is_file || m.len==0u || m.len as u64>limit) { return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.InvalidArgument,"cache source unsafe")) }
    var rd=fs::read(&pb.as_path()); if(rd is Result.Err){return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Io,"cache source read"))}
    var Ok(b)=rd else return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Io,"cache source result"))
    if(b.size()==0u || b.size() as u64>limit){return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.ResourceExhausted,"cache source too large"))}
    return Result.Ok<vector<u8>,UiError>(b)
}

func file_exists_valid(path_text : string_view, sha : string_view, bytes : u64) : bool {
    var pb=path::PathBuf.from(path_text); var md=fs::metadata(&pb.as_path())
    if(md is Result.Err){return false}; var Ok(m)=md else return false
    if(m.is_symlink || !m.is_file || m.len as u64!=bytes){return false}
    var rd=fs::read(&pb.as_path()); if(rd is Result.Err){return false}
    var Ok(b)=rd else return false
    if(b.size() as u64!=bytes){return false}
    var actual = sha_hex(b.as_span())
    return hex_equal(actual.to_view(), sha)
}

func write_atomic(path_text : string_view, bytes : &[u8]) : Result<Unit,FontError> {
    var tmp_text = string(path_text); tmp_text.append_view(&string_view(".tmp"))
    var tb=path::PathBuf.from(tmp_text.to_view())
    var _rm0 = fs::remove_file(&tb.as_path())
    var fb=path::PathBuf.from(path_text)
    var f=fs::File.create(&tb.as_path())
    if(f is Result.Err){return Result.Err<Unit,FontError>(FontError.CacheFailed())}
    var Ok(file)=f else return Result.Err<Unit,FontError>(FontError.CacheFailed())
    var wr=file.write_all(bytes)
    if(wr is Result.Err){ var _cl1=fs::raw::file_close_ref(&mut file); var _rm1=fs::remove_file(&tb.as_path()); return Result.Err<Unit,FontError>(FontError.CacheFailed()) }
    var fl=file.flush()
    if(fl is Result.Err){ var _cl2=fs::raw::file_close_ref(&mut file); var _rm2=fs::remove_file(&tb.as_path()); return Result.Err<Unit,FontError>(FontError.CacheFailed()) }
    var _cl3=fs::raw::file_close_ref(&mut file)
    var mv=fs::move_path(&tb.as_path(), &fb.as_path())
    if(mv is Result.Err){var _rm3=fs::remove_file(&tb.as_path()); return Result.Err<Unit,FontError>(FontError.CacheFailed())}
    return Result.Ok<Unit,FontError>(Unit{})
}

func evict_one(cache : *FontCache) : bool {
    unsafe {
    var best=-1i32; var best_seq:u64=0xffffffffffffffffu64; var i:size_t=0u
    while(i<cache.records.size()) {
        var e=cache.records.get_ptr(i)
        if(!e.pinned && e.last_used<best_seq){best_seq=e.last_used; best=i as i32}
        i=i+1u
    }
    if(best<0i32){return false}
    var e=cache.records.get_ptr(best as size_t); var p=e.path.copy()
    cache.records.remove(best as size_t)
    var _=fs::remove_file(&path::PathBuf.from(p.to_view()).as_path())
    cache.evictions=cache.evictions+1u32
    return true    }
}


func next_field(line : string_view, pos : *mut size_t) : string_view {
    unsafe {
    var p=pos[0]
    var start=p
    while(p<line.size()) { var c=line.get(p); if(c.is_none()){break}; var ch:u8=0u8; switch(c){Some(v)=>{ch=v as u8}None()=>{}}; if(ch=='|' as u8){break}; p=p+1u }
    var out=line.subview(start,p)
    if(p<line.size()){p=p+1u}
    unsafe { *pos = p }
    return out
    }
}


func parse_u64(v : string_view) : u64 {
    var n:u64=0u; var i:size_t=0u
    while(i<v.size()){var c=v.get(i);if(c.is_none()){break};var ch:u8=0u8;switch(c){Some(x)=>{ch=x as u8}None()=>{}};if(ch<'0' as u8||ch>'9' as u8){break};n=n*10u64+(ch-'0' as u8) as u64;i=i+1u}
    return n
}

func write_manifest(cache : *FontCache) : Result<Unit,FontError> {
    unsafe {
    var text=string()
    var i:size_t=0u
    while(i<cache.records.size()) {
        var e=cache.records.get_ptr(i)
        text.append_string(&e.family); text.append('|'); text.append_string(&e.style); text.append('|'); text.append_string(&e.variant_name); text.append('|')
        text.append_string(&e.file_name); text.append('|'); text.append_string(&e.sha256); text.append('|'); text.append_uinteger(e.bytes); text.append('|')
        text.append_string(&e.license); text.append('|'); text.append_string(&e.source_url); text.append('|'); text.append_string(&e.version); text.append('|')
        if(e.pinned){text.append('1')}else{text.append('0')}; text.append('|'); text.append_uinteger(e.last_used); text.append('\n')
        i=i+1u
    }
    return write_atomic(cache.manifest.to_view(), text.to_view().as_bytes())    }
}


func load_manifest(cache : *FontCache) : Result<Unit,FontError> {
    unsafe {
    var mb=path::PathBuf.from(cache.manifest.to_view())
    if(!fs::exists(&mb.as_path())){return Result.Ok<Unit,FontError>(Unit{})}
    var md=fs::metadata(&mb.as_path()); if(md is Result.Err){return Result.Ok<Unit,FontError>(Unit{})}
    var Ok(m)=md else return Result.Ok<Unit,FontError>(Unit{})
    if(m.is_symlink || !m.is_file || m.len as u64 > (cache.max_entries as u64) * 4096u64) { return Result.Err<Unit,FontError>(FontError.CacheFailed()) }
    var rd=fs::read_to_string(&mb.as_path()); if(rd is Result.Err){return Result.Ok<Unit,FontError>(Unit{})}
    var Ok(text)=rd else return Result.Ok<Unit,FontError>(Unit{})
    var v=text.to_view(); var pos:size_t=0u
    while(pos<v.size() && cache.records.size()<cache.max_entries as size_t) {
        var end=pos; while(end<v.size()){var c=v.get(end);if(c.is_none()){break};var ch:u8=0u8;switch(c){Some(x)=>{ch=x as u8}None()=>{}};if(ch=='\n' as u8){break};end=end+1u}
        var line=v.subview(pos,end)
        if(end<v.size()) { pos=end+1u } else { pos=end }
        if(line.size()==0u){continue}
        var fp:size_t=0u
        var family=next_field(line,&raw mut fp); var style=next_field(line,&raw mut fp); var variant_name=next_field(line,&raw mut fp)
        var file_name=next_field(line,&raw mut fp); var sha=next_field(line,&raw mut fp); var bytes=next_field(line,&raw mut fp); var license=next_field(line,&raw mut fp)
        var source=next_field(line,&raw mut fp); var version=next_field(line,&raw mut fp); var pin=next_field(line,&raw mut fp); var used=next_field(line,&raw mut fp)
        if(file_name.size()==0u || file_name.contains(&string_view("..")) || file_name.contains(&string_view("/")) || sha.size()!=64u){continue}
        var full=cache.dir.copy(); full.append_view(&string_view("/")); full.append_view(&file_name)
        var pbytes=parse_u64(bytes)
        if(!file_exists_valid(full.to_view(),sha,pbytes)){ var _=fs::remove_file(&path::PathBuf.from(full.to_view()).as_path()); continue }
        var reconstructed=make_key(family,style,variant_name,sha)
        cache.records.push(CacheEntry { key:reconstructed,family:string(family),style:string(style),variant_name:string(variant_name),file_name:string(file_name),path:full,sha256:string(sha),bytes:pbytes,license:string(license),source_url:string(source),version:string(version),pinned:(pin.size()>0u && pin.get(0).is_some() && (pin.get(0).unwrap_or('0' as char) == '1' as char)),last_used:parse_u64(used) })
        if(parse_u64(used)>=cache.next_seq){cache.next_seq=parse_u64(used)+1u64}
    }
    return Result.Ok<Unit,FontError>(Unit{})    }
}


func is_file_url(url : string_view) : bool { return url.size()>=7u && url.subview(0u,7u).equals(&string_view("file://")) }
func file_url_path(url : string_view) : Option<string_view> {
    if(!is_file_url(url)){return Option.None<string_view>()}
    var p=url.subview(7u,url.size()); if(p.size()==0u){return Option.None<string_view>()}
    return Option.Some<string_view>(p)
}

@thread_local @never_destructed
var g_cache_dir : string
@thread_local @never_destructed
var g_cache_dir_ready : bool=false
func ensure_cache_dir() {
    unsafe {
        if(g_cache_dir_ready){return}
        comptime if(def.windows) {
            var v=environment::get("LOCALAPPDATA")
            if(v.is_some()){switch(v){Some(x)=>{g_cache_dir=string(x.to_view());g_cache_dir.append_view(&string_view("/Chemical/fonts"))}None()=>{}}}
            if(g_cache_dir.size()==0u){
                var t=environment::get("TEMP")
                if(t.is_none()){t=environment::get("TMP")}
                if(t.is_some()){switch(t){Some(x)=>{g_cache_dir=string(x.to_view());g_cache_dir.append_view(&string_view("/Chemical/fonts"))}None()=>{}}}
            }
            if(g_cache_dir.size()==0u){g_cache_dir=string("C:/Windows/Temp/Chemical/fonts")}
        } else if(def.macos) {
            var v=environment::get("HOME")
            if(v.is_some()){switch(v){Some(x)=>{g_cache_dir=string(x.to_view());g_cache_dir.append_view(&string_view("/Library/Caches/Chemical/fonts"))}None()=>{}}}
        } else {
            var xdg=environment::get("XDG_CACHE_HOME")
            if(xdg.is_some()){switch(xdg){Some(x)=>{if(x.size()>0u){g_cache_dir=string(x.to_view());g_cache_dir.append_view(&string_view("/chemical/fonts"))}}None()=>{}}}
            if(g_cache_dir.size()==0u){var h=environment::get("HOME");if(h.is_some()){switch(h){Some(x)=>{g_cache_dir=string(x.to_view());g_cache_dir.append_view(&string_view("/.cache/chemical/fonts"))}None()=>{}}}}
        }
        if(g_cache_dir.size()==0u){g_cache_dir=string("/tmp/chemical/font-cache")}
        g_cache_dir_ready=true
    }
}
public func inter_latin_source() : FontSource {
    return FontSource {
        path:string_view(""), url:string_view("https://example.invalid/inter-latin-42k.ttf"),
        sha256:string_view(""), bytes:0u64, license:string_view("OFL-1.1"),
        source_url:string_view("https://example.invalid/inter-latin-42k.ttf"),
        version:string_view("1"), allow_network:true
    }
}
public func cache_dir() : string_view { ensure_cache_dir(); unsafe{return g_cache_dir.to_view()} }

public func open_default_cache() : Result<FontCache,FontError> { return FontCache.open(cache_dir()) }

@thread_local @never_destructed
var g_list_cache : FontCache
@thread_local @never_destructed
var g_list_ready : bool = false
@thread_local @never_destructed
var g_list_entries : vector<FontCacheEntry> = zeroed:unsafe<vector<FontCacheEntry>>()

public func shutdown_cache() {
    unsafe {
        if(g_list_ready) {
            g_list_cache.close()
            g_list_ready = false
        }
        g_list_entries.clear()
    }
}

public func list_cached() : &[FontCacheEntry] {
    unsafe {
        if(!g_list_ready) {
            var op=open_default_cache()
            if(op is Result.Err) { return std::span<FontCacheEntry>(null,0u) }
            var Ok(cc)=op else return std::span<FontCacheEntry>(null,0u)
            g_list_cache=cc
            g_list_ready=true
        }
        g_list_entries.clear()
        var i:u32=0u
        while(i<g_list_cache.count()) {
            var r=cache_record_at(&raw mut g_list_cache,i)
            if(r.is_some()) {
                switch(r) { Some(v)=>{
                    g_list_entries.push(FontCacheEntry {
                        family:v.family, path:v.path, sha256:v.sha256, bytes:v.bytes,
                        license:v.license, source_url:v.source_url, version:v.version
                    })
                } None()=>{ } }
            }
            i=i+1u
        }
        return g_list_entries.as_span()
    }
}

} // namespace ui_fonts
