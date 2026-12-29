// P2.1b cache, pinning, atomic writes and injected transport (no network).
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

@extern public unsafe func symlink(target : *char, linkpath : *char) : int

public namespace font_cache_tests {

@thread_local @never_destructed
var g_fake_mode : int = 0
@thread_local @never_destructed
var g_fake_calls : u32 = 0

func fail(name : *char) : bool { unsafe { printf("font_cache FAIL %s\n", name) }; return false }
func asset_path() : string_view { return string_view("lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf") }
func asset_sha() : string_view { return string_view("075e71be4c58beda172ecb574a799308f04c3d054c6a5b7434954d3b0f1b28d8") }
func second_path() : string_view { return string_view("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf") }
func third_path() : string_view { return string_view("/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf") }
func temp_dir() : string { return string("/tmp/chemical-ui-p21b-cache") }

func digest(v : &[u8]) : string {
    var d=crypto::sha256(v)
    var out=string(); var hex="0123456789abcdef" as *char; var i:size_t=0u
    while(i<32u) { var b=d[i]; out.append(unsafe(hex[(b >> 4u8) as size_t])); out.append(unsafe(hex[(b & 15u8) as size_t])); i=i+1u }
    return out
}
func read_bytes(p : string_view) : Result<vector<u8>,fs::FsError> {
    var pb=path::PathBuf.from(p); return fs::read(&pb.as_path())
}
func fake_fetch(url : string_view, max_bytes : u64) : Result<vector<u8>,FontError> {
    unsafe {
        g_fake_calls = g_fake_calls + 1u32
        if(g_fake_mode == 2) { return Result.Err<vector<u8>,FontError>(FontError.DownloadFailed()) }
        if(g_fake_mode == 5) { return Result.Err<vector<u8>,FontError>(FontError.DownloadFailed()) }
        if(g_fake_mode == 6) { return Result.Err<vector<u8>,FontError>(FontError.DownloadFailed()) }
        var rb=read_bytes(asset_path())
        if(rb is Result.Err) { return Result.Err<vector<u8>,FontError>(FontError.DownloadFailed()) }
        var Ok(file_bytes)=rb else return Result.Err<vector<u8>,FontError>(FontError.DownloadFailed())
        var out=vector<u8>()
        var limit=file_bytes.size()
        if(g_fake_mode == 3) { limit=limit/2u }
        var i:size_t=0u
        while(i<limit) { out.push(unsafe(file_bytes.get_ptr(i)[0])); i=i+1u }
        return Result.Ok<vector<u8>,FontError>(out)
    }
}

func spec(family : string_view, sha : string_view, pinned : bool) : ui_fonts::CachePut {
    return ui_fonts::CachePut { family:family, style:string_view("Regular"), variant_name:string_view("normal"),
        expected_sha:sha, license:string_view("OFL-1.1"), source_url:string_view("test://local"),
        version:string_view("1"), pinned:pinned }
}
func open_cache(entries : u32, max_bytes : u64) : Result<ui_fonts::FontCache,FontError> {
    var d=temp_dir()
    return ui_fonts::FontCache.open(d.to_view(), entries, max_bytes)
}
func no_temp_files() : bool {
    var td=temp_dir(); var d=path::PathBuf.from(td.to_view())
    var rd=fs::read_dir(&d.as_path())
    if(rd is Result.Err){return true}
    var Ok(entries)=rd else return true
    var i:size_t=0u
    while(i<entries.size()) {
        var e=unsafe(entries.get_ptr(i))
        var n=unsafe(e.file_name())
        if(n.to_view().contains(&string_view(".tmp"))){return false}
        i=i+1u
    }
    return true
}
func clean_dir() {
    var td=temp_dir()
    var d=path::PathBuf.from(td.to_view())
    var _rm=fs::remove_dir_all(&d.as_path())
}
func load_asset() : bool {
    var rd=read_bytes(asset_path())
    if(rd is Result.Err){return false}
    var Ok(b)=rd else return false
    return true
}
func setup() : bool {
    clean_dir()
    if(!load_asset()){return fail("asset")}
    ui_fonts::set_fetch_transport(fake_fetch)
    unsafe { g_fake_calls=0u32 }
    return true
}
func teardown() {
    ui_fonts::clear_fetch_transport()
    ui_fonts::shutdown_cache()
    clean_dir()
}
func cache_basic() : bool {
    clean_dir()
    var op=open_cache(4u32,4u64*1024u64*1024u64)
    if(op is Result.Err){return fail("open")}
    var Ok(c)=op else return false
    var h=c.store_file(asset_path(), &spec(string_view("Liberation Sans"), asset_sha(), false))
    if(h is Result.Err){return fail("put")}
    var Ok(handle)=h else return false
    var rf=c.load_font(handle)
    if(rf is Result.Err){return fail("load-font")}
    var Ok(f)=rf else return false
    if(f.glyph(0x41u32) is Result.Err){return fail("glyph")}
    var e1=c.find_entry(string_view("Liberation Sans"), string_view("Regular"), string_view("normal"))
    if(e1 is Result.Err){return fail("hit")}
    var e2=c.find_entry(string_view("Liberation Sans"), string_view("Regular"), string_view("normal"))
    if(e2 is Result.Err){return fail("hit-2")}
    if(c.hits_value() < 2u32){return fail("hit-counter")}
    var miss=c.find_entry(string_view("Missing"), string_view("Regular"), string_view("normal"))
    if(miss is Result.Ok){return fail("miss")}
    var meta=c.record_at(0u32)
    if(meta.is_none()){return fail("meta")}
    var Some(m)=meta else return false
    if(m.bytes==0u64 || m.pinned){return fail("meta-shape")}
    var st_bytes=c.bytes_used()
    unsafe { printf("font_cache basic entries=%u bytes=%llu hits=%u misses=%u\n", c.count(), st_bytes, c.hits_value(), c.misses_value()) }
    c.close()
    return true
}
func cache_lru_and_pin() : bool {
    clean_dir()
    var op=open_cache(2u32,16u64*1024u64*1024u64)
    if(op is Result.Err){return fail("lru-open")}
    var Ok(c)=op else return false
    var h1=unsafe(ui_fonts::cache_store_file(&raw mut c, asset_path(), &spec(string_view("A"), asset_sha(), false)))
    if(h1 is Result.Err){return fail("lru-a")}
    var r2=read_bytes(second_path())
    if(r2 is Result.Err){unsafe{printf("font_cache BLOCKED no second font\n")}; c.close(); return true}
    var Ok(b2)=r2 else return false
    var sh2=digest(b2.as_span())
    var sh2v=sh2.to_view()
    var h2=unsafe(ui_fonts::cache_store_bytes(&raw mut c,b2.as_span(),&spec(string_view("B"),sh2v,false)))
    if(h2 is Result.Err){return fail("lru-b")}
    var _hit=unsafe(ui_fonts::cache_find_entry(&raw mut c,string_view("A"),string_view("Regular"),string_view("normal")))
    var r3=read_bytes(third_path())
    if(r3 is Result.Err){unsafe{printf("font_cache BLOCKED no third font\n")}; c.close(); return true}
    var Ok(b3)=r3 else return false
    var sh3=digest(b3.as_span())
    var sh3v=sh3.to_view()
    var h3=unsafe(ui_fonts::cache_store_bytes(&raw mut c,b3.as_span(),&spec(string_view("C"),sh3v,false)))
    if(h3 is Result.Err){return fail("lru-c")}
    var b=unsafe(ui_fonts::cache_find_entry(&raw mut c,string_view("B"),string_view("Regular"),string_view("normal")))
    if(b is Result.Ok){return fail("lru-evict")}
    var a=unsafe(ui_fonts::cache_find_entry(&raw mut c,string_view("A"),string_view("Regular"),string_view("normal")))
    if(a is Result.Err){return fail("lru-lru")}
    if(unsafe(ui_fonts::cache_pin_family(&raw mut c,string_view("Missing"))) is Result.Ok){return fail("pin-missing")}
    if(unsafe(ui_fonts::cache_pin_family(&raw mut c,string_view("A"))) is Result.Err){return fail("pin")}
    var sh4=digest(b2.as_span())
    var sh4v=sh4.to_view()
    var h4=unsafe(ui_fonts::cache_store_bytes(&raw mut c,b2.as_span(),&spec(string_view("D"),sh4v,false)))
    if(h4 is Result.Err){return fail("pin-add")}
    if(unsafe(ui_fonts::cache_find_entry(&raw mut c,string_view("A"),string_view("Regular"),string_view("normal"))) is Result.Err){return fail("pin-keep")}
    if(unsafe(ui_fonts::cache_unpin_family(&raw mut c,string_view("A"))) is Result.Err){return fail("unpin")}
    var _store=unsafe(ui_fonts::cache_store_bytes(&raw mut c,b3.as_span(),&spec(string_view("E"),sh3v,false)))
    unsafe { printf("font_cache lru entries=%u evictions=%u a_retained=%u\n", c.count(), c.evictions_value(), (ui_fonts::cache_find_entry(&raw mut c,string_view("A"),string_view("Regular"),string_view("normal")) is Result.Ok) as int) }
    c.close()
    return true
}
func corrupt_and_reopen() : bool {
    clean_dir()
    var op=open_cache(4u32,16u64*1024u64*1024u64)
    if(op is Result.Err){return fail("corrupt-open")}
    var Ok(c)=op else return false
    var h=c.store_file(asset_path(), &spec(string_view("Liberation Sans"), asset_sha(), false))
    if(h is Result.Err){return fail("corrupt-put")}
    var m=c.record_at(0u32)
    if(m.is_none()){return fail("corrupt-meta")}
    var Some(meta)=m else return false
    var pp=path::PathBuf.from(meta.path)
    var bad : [3]u8 = [1u8,2u8,3u8]
    var bspan=unsafe(std::span<u8>(&raw mut bad[0],3u))
    var wr=fs::write(&pp.as_path(), bspan)
    if(wr is Result.Err){return fail("corrupt-write")}
    var hit=unsafe(ui_fonts::cache_find_entry(&raw mut c,string_view("Liberation Sans"),string_view("Regular"),string_view("normal")))
    if(hit is Result.Ok){return fail("corrupt-accepted")}
    if(c.count() != 0u32){return fail("corrupt-not-removed")}
    c.close()
    var op2=open_cache(4u32,16u64*1024u64*1024u64)
    if(op2 is Result.Err){return fail("reopen")}
    var Ok(c2)=op2 else return false
    var h2=unsafe(ui_fonts::cache_store_file(&raw mut c2, asset_path(), &spec(string_view("Liberation Sans"), asset_sha(), false)))
    if(h2 is Result.Err){return fail("reopen-put")}
    c2.close()
    var op3=open_cache(4u32,16u64*1024u64*1024u64)
    if(op3 is Result.Err){return fail("reopen2")}
    var Ok(c3)=op3 else return false
    if(c3.count()!=1u32){return fail("reopen-count")}
    var e=unsafe(ui_fonts::cache_find_entry(&raw mut c3,string_view("Liberation Sans"),string_view("Regular"),string_view("normal")))
    if(e is Result.Err){return fail("reopen-meta")}
    c3.close()
    return true
}
func limits_and_handles() : bool {
    clean_dir()
    var op=open_cache(2u32,1024u64)
    if(op is Result.Err){return fail("limit-open")}
    var Ok(c)=op else return false
    var over=unsafe(ui_fonts::cache_store_file(&raw mut c,asset_path(),&spec(string_view("TooBig"),asset_sha(),false)))
    if(over is Result.Ok){return fail("oversize")}
    var trav=unsafe(ui_fonts::cache_store_file(&raw mut c,string_view("../../etc/passwd"),&spec(string_view("Bad"),asset_sha(),false)))
    if(trav is Result.Ok){return fail("traversal")}
    var dev=unsafe(ui_fonts::cache_store_file(&raw mut c,string_view("/dev/zero"),&spec(string_view("Device"),asset_sha(),false)))
    if(dev is Result.Ok){return fail("device")}
    comptime if(def.windows) {
        unsafe { printf("font_cache symlink BLOCKED Windows test symlink creation not available\n") }
    } else {
        var target=path::PathBuf.from(asset_path())
        var link=path::PathBuf.from("/tmp/chemical-ui-p21b-cache/link.ttf")
        var _rmlink=fs::remove_file(&link.as_path())
        var ts=target.as_string(); var ls=link.as_string()
        unsafe { var _sl=symlink(ts.c_str(), ls.c_str()) }
        var sym=unsafe(ui_fonts::cache_store_file(&raw mut c,link.as_view(),&spec(string_view("Symlink"),asset_sha(),false)))
        var _rmlink2=fs::remove_file(&link.as_path())
        if(sym is Result.Ok){return fail("symlink")}
    }
    var op2=open_cache(2u32,16u64*1024u64*1024u64)
    if(op2 is Result.Err){return fail("handle-open")}
    var Ok(c2)=op2 else return false
    var h=unsafe(ui_fonts::cache_store_file(&raw mut c2,asset_path(),&spec(string_view("Liberation Sans"),asset_sha(),false)))
    if(h is Result.Err){return fail("handle-put")}
    var Ok(handle)=h else return false
    c2.close()
    var stale=unsafe(ui_fonts::cache_load_font(&raw mut c2,handle))
    if(stale is Result.Ok){return fail("stale-handle")}
    c2.close()
    return true
}
func network_off_and_fake() : bool {
    clean_dir()
    var op=open_cache(4u32,16u64*1024u64*1024u64)
    if(op is Result.Err){return fail("net-open")}
    var Ok(c)=op else return false
    var off=ui_fonts::FontSource { path:string_view(""), url:string_view("https://example.invalid/font"), sha256:asset_sha(), bytes:0u64, license:string_view("OFL-1.1"), source_url:string_view("test"), version:string_view("1"), allow_network:false }
    var r=unsafe(ui_fonts::cache_add_source(&raw mut c,&off,&spec(string_view("Remote"),asset_sha(),false)))
    if(r is Result.Ok){return fail("network-default")}
    if(c.count()!=0u32){return fail("network-written")}
    unsafe { g_fake_mode=2 }
    var on=ui_fonts::FontSource { path:string_view(""), url:string_view("https://example.invalid/font"), sha256:asset_sha(), bytes:0u64, license:string_view("OFL-1.1"), source_url:string_view("test"), version:string_view("1"), allow_network:true }
    var r2=unsafe(ui_fonts::cache_add_source(&raw mut c,&on,&spec(string_view("Remote"),asset_sha(),false)))
    if(r2 is Result.Ok){return fail("fake-404")}
    unsafe { g_fake_mode=1 }
    unsafe { g_fake_mode=3 }
    var short=unsafe(ui_fonts::cache_add_source(&raw mut c,&on,&spec(string_view("Short"),asset_sha(),false)))
    if(short is Result.Ok){return fail("fake-short")}
    if(c.count()!=0u32){return fail("short-written")}
    unsafe { g_fake_mode=4 }
    var wrong=unsafe(ui_fonts::cache_add_source(&raw mut c,&on,&spec(string_view("Wrong"),string_view("0000000000000000000000000000000000000000000000000000000000000000"),false)))
    if(wrong is Result.Ok){return fail("fake-wrong-hash")}
    unsafe { g_fake_mode=5 }
    var timeout=unsafe(ui_fonts::cache_add_source(&raw mut c,&on,&spec(string_view("Timeout"),asset_sha(),false)))
    if(timeout is Result.Ok){return fail("fake-timeout")}
    unsafe { g_fake_mode=6 }
    var abort=unsafe(ui_fonts::cache_add_source(&raw mut c,&on,&spec(string_view("Abort"),asset_sha(),false)))
    if(abort is Result.Ok){return fail("fake-abort")}
    unsafe { g_fake_mode=1 }
    var sized=ui_fonts::FontSource { path:string_view(""), url:string_view("https://example.invalid/font"), sha256:asset_sha(), bytes:999999999u64, license:string_view("OFL-1.1"), source_url:string_view("test"), version:string_view("1"), allow_network:true }
    var wrongsize=unsafe(ui_fonts::cache_add_source(&raw mut c,&sized,&spec(string_view("Size"),asset_sha(),false)))
    if(wrongsize is Result.Ok){return fail("fake-size")}
    var r3=unsafe(ui_fonts::cache_add_source(&raw mut c,&on,&spec(string_view("RemoteOK"),asset_sha(),false)))
    if(r3 is Result.Err){return fail("fake-ok")}
    if(c.count()!=1u32){return fail("fake-count")}
    if(unsafe(g_fake_calls) < 2u32){return fail("fake-calls")}
    if(!no_temp_files()){return fail("temp-files")}
    unsafe { printf("font_cache network calls=%u entries=%u\n", g_fake_calls, c.count()) }
    c.close()
    return true
}
func no_default_inter() : bool {
    var r=ui_fonts::use_inter_latin()
    if(r is Result.Ok){return fail("inter-present")}
    var src=ui_fonts::inter_latin_source()
    if(src.url.size()==0u || src.license.size()==0u){return fail("inter-metadata")}
    return true
}
func file_url_source() : bool {
    clean_dir()
    var op=open_cache(2u32,16u64*1024u64*1024u64)
    if(op is Result.Err){return fail("fileurl-open")}
    var Ok(c)=op else return false
    var src=ui_fonts::FontSource { path:string_view(""), url:string_view("file://lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"), sha256:asset_sha(), bytes:0u64, license:string_view("OFL-1.1"), source_url:string_view("file"), version:string_view("1"), allow_network:false }
    var h=unsafe(ui_fonts::cache_add_source(&raw mut c,&src,&spec(string_view("FileURL"),asset_sha(),false)))
    if(h is Result.Err){return fail("fileurl")}
    if(c.count()!=1u32){return fail("fileurl-count")}
    c.close()
    return true
}
public func run_font_cache() : bool {
    if(!setup()){return false}
    var ok=true
    if(!cache_basic()){ok=false}
    if(!cache_lru_and_pin()){ok=false}
    if(!corrupt_and_reopen()){ok=false}
    if(!limits_and_handles()){ok=false}
    if(!network_off_and_fake()){ok=false}
    if(!no_default_inter()){ok=false}
    if(!file_url_source()){ok=false}
    teardown()
    return ok
}
}
