// P2.5b/P2.1c standalone Windows text/font verification.
// Runs headless (no window/host) against the real Windows font directory,
// registry font list, DirectWrite and the built-in font rasterizer.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

func fail(name : *char) : bool {
    unsafe { printf("ui_windows_text FAIL %s\n", name) }
    return false
}

func need(name : *char, ok : bool) : bool {
    if(!ok) { unsafe { printf("ui_windows_text FAIL %s\n", name) } }
    return ok
}

func body_style() : TextStyle { return Theme.light().text(TextRole.Body) }

func no_wrap() : TextConstraints {
    return TextConstraints { max_width : 0.0f, max_lines : 0u16, wrap : WrapMode.NoWrap,
        overflow : TextOverflow.Clip, tab_size : 4u8, direction : Direction.Ltr }
}

func face_path_of(p : *mut ui_fonts::FontProvider, family : string_view) : string {
    unsafe {
        var h = p.find(family, 400u16, false)
        if(h is Result.Err) { return string() }
        var Ok(hh) = h else return string()
        var fo = p.face_for(hh)
        if(fo is Option.None) { return string() }
        var Some(v) = fo else return string()
        return string(v.path)
    }
}

func regular_font_path(p : *mut ui_fonts::FontProvider, family : string_view) : string {
    return face_path_of(p, family)
}

func same_face(a : ui_fonts::FontFace, b : ui_fonts::FontFace) : bool {
    return a.family.equals(&b.family) && a.style.equals(&b.style) &&
        a.path.equals(&b.path) && a.face_index == b.face_index &&
        a.sha256.equals(&b.sha256)
}

func same_shape_exact(a : &TextShapeResult, b : &TextShapeResult) : bool {
    unsafe {
        if(a.glyphs.size() != b.glyphs.size() || a.lines.size() != b.lines.size()) { return false }
        if(a.metrics.width != b.metrics.width || a.metrics.height != b.metrics.height) { return false }
        if(a.metrics.lines != b.metrics.lines || a.truncated != b.truncated) { return false }
        var i : size_t = 0u
        while(i < a.glyphs.size()) {
            var x = a.glyphs.get_ptr(i)[0]
            var y = b.glyphs.get_ptr(i)[0]
            if(x.glyph_id != y.glyph_id || x.cluster != y.cluster || x.advance_q != y.advance_q ||
               x.x_q != y.x_q || x.y_q != y.y_q || x.kind != y.kind || x.face != y.face || x.hash != y.hash) { return false }
            i = i + 1u
        }
        return true
    }
}

func advance_sum_q(r : &TextShapeResult) : i32 {
    unsafe {
        var s : i32 = 0i32
        var i : size_t = 0u
        while(i < r.glyphs.size()) { s = s + r.glyphs.get_ptr(i)[0].advance_q; i = i + 1u }
        return s
    }
}

func has_nonzero_gid(r : &TextShapeResult) : bool {
    unsafe {
        var i : size_t = 0u
        while(i < r.glyphs.size()) {
            if(r.glyphs.get_ptr(i)[0].glyph_id == 0u16) { return false }
            i = i + 1u
        }
        return r.glyphs.size() > 0u
    }
}

func test_discovery_and_provider() : bool {
    var p = ui_fonts::FontProvider.new(1024u32, 16u32, 1024u32, 67108864u64)
    var n = p.discover()
    var st = p.stats()
    unsafe { printf("ui_windows_text discovery discovered=%u faces=%u scanned=%u\n", n, p.face_count(), st.scanned_files) }
    if(!need("discover-nonzero", n > 0u32 && p.face_count() > 0u32 && st.scanned_files > 0u32)) { p.close(); return false }

    var latin_n : u32 = 0u32; var cjk_n : u32 = 0u32; var emoji_n : u32 = 0u32
    var arabic_n : u32 = 0u32; var hebrew_n : u32 = 0u32; var deva_n : u32 = 0u32
    var upper_ext_n : u32 = 0u32; var ttc_n : u32 = 0u32; var cff_n : u32 = 0u32
    var i : u32 = 0u32
    while(i < p.face_count()) {
        var fo = p.face_at(i)
        if(fo is Option.Some) {
            var Some(v) = fo else return false
            if(v.latin) { latin_n = latin_n + 1u32 }
            if(v.cjk) { cjk_n = cjk_n + 1u32 }
            if(v.emoji) { emoji_n = emoji_n + 1u32 }
            if(v.arabic) { arabic_n = arabic_n + 1u32 }
            if(v.hebrew) { hebrew_n = hebrew_n + 1u32 }
            if(v.devanagari) { deva_n = deva_n + 1u32 }
            if(v.has_cff) { cff_n = cff_n + 1u32 }
            if(v.face_index > 0u32) { ttc_n = ttc_n + 1u32 }
            if(v.path.ends_with(&string_view(".TTF")) || v.path.ends_with(&string_view(".TTC"))) { upper_ext_n = upper_ext_n + 1u32 }
        }
        i = i + 1u32
    }
    unsafe {
        printf("ui_windows_text discovery labels latin=%u cjk=%u emoji=%u arabic=%u hebrew=%u deva=%u cff=%u ttc_nonzero=%u upper_ext=%u\n",
            latin_n, cjk_n, emoji_n, arabic_n, hebrew_n, deva_n, cff_n, ttc_n, upper_ext_n)
    }
    if(!need("latin-coverage", latin_n > 0u32)) { p.close(); return false }

    // Real installed fonts and deterministic English family/style names.
    var seg = face_path_of(&raw mut p, string_view("Segoe UI"))
    var arial = face_path_of(&raw mut p, string_view("Arial"))
    if(!need("segui-path", seg.size() > 0u) || !need("arial-path", arial.size() > 0u)) { p.close(); return false }
    unsafe { printf("ui_windows_text fonts SegoeUI=%s Arial=%s\n", seg.to_view().data(), arial.to_view().data()) }

    // Segoe UI regular: real face load + metrics + glyph.
    var seg_h = p.find(string_view("Segoe UI"), 400u16, false)
    if(!need("segui-find", seg_h is Result.Ok)) { p.close(); return false }
    var Ok(seg_handle) = seg_h else return false
    var seg_f = p.load_font(seg_handle)
    if(!need("segui-load", seg_f is Result.Ok)) { p.close(); return false }
    var Ok(seg_font) = seg_f else return false
    if(!need("segui-family", seg_font.family().size() > 0u && seg_font.em_size() > 0u16)) { p.close(); return false }
    if(!need("segui-glyphA", seg_font.glyph(0x41u32) is Result.Ok)) { p.close(); return false }
    unsafe { printf("ui_windows_text segui family=%s style=%s upem=%u asc=%d desc=%d cap=%d x=%d\n",
        seg_font.family().data(), seg_font.style().data(), seg_font.em_size() as int,
        seg_font.ascender() as int, seg_font.descender() as int, seg_font.cap_height() as int, seg_font.x_height() as int) }

    // Arial bold style selection must resolve English "Bold" (not French "Gras").
    var bold_h = p.find(string_view("Arial"), 700u16, false)
    if(!need("arial-bold", bold_h is Result.Ok)) { p.close(); return false }
    var Ok(bh) = bold_h else return false
    var bf = p.face_for(bh)
    if(!need("arial-bold-face", bf is Option.Some)) { p.close(); return false }
    var Some(bface) = bf else return false
    if(!need("arial-bold-weight", bface.weight >= 600u16)) { p.close(); return false }
    if(!need("arial-bold-name", bface.style.contains(&string_view("Bold")) && !bface.style.contains(&string_view("Gras")))) { p.close(); return false }
    unsafe { printf("ui_windows_text arial_bold style=%s weight=%u path=%s\n", bface.style.data(), bface.weight, bface.path.data()) }
    var italic_h = p.find(string_view("Arial"), 400u16, true)
    if(italic_h is Result.Ok) {
        var Ok(ih) = italic_h else return false
        var iface = p.face_for(ih)
        if(iface is Option.Some) {
            var Some(iv) = iface else return false
            if(!need("arial-italic-name", iv.italic && iv.style.contains(&string_view("Italic")))) { p.close(); return false }
        }
    }

    // Case-insensitive extension: fonts shipped with .TTF must be discovered.
    var upper_probe = path::PathBuf.from("C:/Windows/Fonts/AGENCYR.TTF")
    if(fs::is_file(&upper_probe.as_path())) {
        var ag = p.find_face(string_view("Agency FB"))
        if(!need("uppercase-extension", ag is Option.Some)) { p.close(); return false }
        unsafe { printf("ui_windows_text uppercase_font Agency FB found\n") }
    }

    // Per-script discovery (Arabic/Hebrew/Devanagari/CJK/Emoji).
    var script_ok = true
    var arabic_h = p.find_script(0x41726162u32, 400u16, false)
    if(!need("arabic-script", arabic_h is Result.Ok)) { script_ok = false }
    else {
        var Ok(ah) = arabic_h else return false
        var af = p.load_font(ah)
        if(!need("arabic-load", af is Result.Ok)) { script_ok = false }
        else { var Ok(afv) = af else return false; if(!need("arabic-glyph", afv.glyph(0x0627u32) is Result.Ok)) { script_ok = false } }
    }
    var hebrew_h = p.find_script(0x48656272u32, 400u16, false)
    if(!need("hebrew-script", hebrew_h is Result.Ok)) { script_ok = false }
    else {
        var Ok(hh2) = hebrew_h else return false
        var hf = p.load_font(hh2)
        if(!need("hebrew-load", hf is Result.Ok)) { script_ok = false }
        else { var Ok(hfv) = hf else return false; if(!need("hebrew-glyph", hfv.glyph(0x05D0u32) is Result.Ok)) { script_ok = false } }
    }
    var deva_h = p.find_script(0x44657661u32, 400u16, false)
    if(!need("deva-script", deva_h is Result.Ok)) { script_ok = false }
    else {
        var Ok(dh) = deva_h else return false
        var df = p.load_font(dh)
        if(!need("deva-load", df is Result.Ok)) { script_ok = false }
        else { var Ok(dfv) = df else return false; if(!need("deva-glyph", dfv.glyph(0x0915u32) is Result.Ok)) { script_ok = false } }
    }
    var cjk_h = p.find_script(0x48616E69u32, 400u16, false)
    if(!need("cjk-script", cjk_h is Result.Ok)) { script_ok = false }
    else {
        var Ok(ch) = cjk_h else return false
        var cf = p.load_font(ch)
        if(!need("cjk-load", cf is Result.Ok)) { script_ok = false }
        else { var Ok(cfv) = cf else return false; if(!need("cjk-glyph", cfv.glyph(0x4E2Du32) is Result.Ok)) { script_ok = false } }
    }
    if(emoji_n > 0u32) {
        var emoji_h = p.find_script(0x456D6F6Au32, 400u16, false)
        if(!need("emoji-script", emoji_h is Result.Ok)) { script_ok = false }
        else {
            var Ok(eh) = emoji_h else return false
            var ef = p.load_font(eh)
            if(!need("emoji-load", ef is Result.Ok)) { script_ok = false }
            else { var Ok(efv) = ef else return false; if(!need("emoji-glyph", efv.glyph(0x1F600u32) is Result.Ok)) { script_ok = false } }
        }
    } else { unsafe { printf("ui_windows_text emoji BLOCKED no emoji face discovered\n") } }
    if(script_ok) { unsafe { printf("ui_windows_text script_coverage arabic=1 hebrew=1 deva=1 cjk=1 emoji=%u\n", (emoji_n > 0u32) as u32) } }

    // Deterministic fallback ordering: two independent providers agree.
    var p2 = ui_fonts::FontProvider.new(1024u32, 16u32, 1024u32, 67108864u64)
    var n2 = p2.discover()
    var order_ok = need("second-provider-count", p2.face_count() == p.face_count()) && n2 == n
    var k : u32 = 0u32
    while(order_ok && k < p.face_count() && k < 32u32) {
        var f1 = p.face_at(k); var f2 = p2.face_at(k)
        if(f1 is Option.Some && f2 is Option.Some) {
            var Some(a) = f1 else return false
            var Some(b) = f2 else return false
            if(!same_face(a, b)) { order_ok = false }
        } else { order_ok = false }
        k = k + 1u32
    }
    if(!need("deterministic-order", order_ok)) { p2.close(); p.close(); return false }

    var fb_style = ui_fonts::FontStyleSpec { family : FontFamily.Ui, family_name : string_view(""), weight : 400u16, italic : false }
    var fb_a = unsafe(ui_fonts::fallback_for(&raw mut p, 0x41u32, &fb_style, Option.None<FontHandle>(), false))
    var fb_b = unsafe(ui_fonts::fallback_for(&raw mut p2, 0x41u32, &fb_style, Option.None<FontHandle>(), false))
    var fb_same = false
    switch(fb_a) {
        Covered(v) => {
            switch(fb_b) { Covered(v2) => { fb_same = v.sha256.equals(&v2.sha256) && v.family.equals(&v2.family) && v.glyph_id != 0u16 }
                Missing(m) => { } Unsupported(u) => { } ColorBitmap(cb) => { } Exhausted(e) => { } }
            unsafe { printf("ui_windows_text fallback A family=%s gid=%u\n", v.family.data(), v.glyph_id as int) }
        }
        Missing(m) => { } Unsupported(u) => { } ColorBitmap(c) => { } Exhausted(e) => { }
    }
    if(!need("fallback-deterministic-A", fb_same)) { p2.close(); p.close(); return false }
    var fb_ar = unsafe(ui_fonts::fallback_for(&raw mut p, 0x0627u32, &fb_style, Option.None<FontHandle>(), false))
    var ar_ok = false
    switch(fb_ar) { Covered(v) => { ar_ok = v.glyph_id != 0u16; unsafe { printf("ui_windows_text fallback arabic family=%s gid=%u\n", v.family.data(), v.glyph_id as int) } } Missing(m) => { } Unsupported(u) => { } ColorBitmap(c) => { } Exhausted(e) => { } }
    if(!need("fallback-arabic", ar_ok)) { p2.close(); p.close(); return false }
    var fb_deva = unsafe(ui_fonts::fallback_for(&raw mut p, 0x0915u32, &fb_style, Option.None<FontHandle>(), false))
    var deva_ok = false
    switch(fb_deva) { Covered(v) => { deva_ok = v.glyph_id != 0u16; unsafe { printf("ui_windows_text fallback deva family=%s gid=%u\n", v.family.data(), v.glyph_id as int) } } Missing(m) => { } Unsupported(u) => { } ColorBitmap(c) => { } Exhausted(e) => { } }
    if(!need("fallback-deva", deva_ok)) { p2.close(); p.close(); return false }
    var fb_cjk = unsafe(ui_fonts::fallback_for(&raw mut p, 0x4E2Du32, &fb_style, Option.None<FontHandle>(), false))
    var cjk_ok = false
    switch(fb_cjk) { Covered(v) => { cjk_ok = v.glyph_id != 0u16; unsafe { printf("ui_windows_text fallback cjk family=%s gid=%u\n", v.family.data(), v.glyph_id as int) } } Missing(m) => { } Unsupported(u) => { cjk_ok = true } ColorBitmap(c) => { cjk_ok = true } Exhausted(e) => { } }
    if(!need("fallback-cjk", cjk_ok)) { p2.close(); p.close(); return false }
    var fb_missing = unsafe(ui_fonts::fallback_for(&raw mut p, 0x10FFFFu32, &fb_style, Option.None<FontHandle>(), false))
    var missing_ok = false
    switch(fb_missing) { Exhausted(e) => { missing_ok = e.attempted > 0u32 } Missing(m) => { missing_ok = true } Covered(v) => { } Unsupported(u) => { } ColorBitmap(c) => { } }
    if(!need("fallback-missing", missing_ok)) { p2.close(); p.close(); return false }
    // Cache directory resolution on Windows must use LOCALAPPDATA/TEMP, not /tmp.
    var cdir = ui_fonts::cache_dir()
    if(!need("cache-dir-windows", cdir.size() > 0u && !cdir.starts_with("/tmp"))) { p2.close(); p.close(); return false }
    unsafe { printf("ui_windows_text cache_dir=%s\n", cdir.data()) }
    p2.close()
    p.close()
    ui_fonts::shutdown()
    return true
}

func test_font_cache_windows() : bool {
    var temp_opt = environment::get("TEMP")
    if(temp_opt.is_none()) { temp_opt = environment::get("TMP") }
    var base = string("C:/Windows/Temp")
    if(temp_opt.is_some()) { var Some(tv) = temp_opt else return false; base = string(tv.to_view()) }
    var dir = base.copy()
    dir.append_view(&string_view("/chemical_ui_windows_text_cache"))
    var dp = path::PathBuf.from(dir.to_view())
    var _rm0 = fs::remove_dir_all(&dp.as_path())

    var p = ui_fonts::FontProvider.new(1024u32, 8u32, 1024u32, 67108864u64)
    var _n = p.discover()
    var seg = face_path_of(&raw mut p, string_view("Segoe UI"))
    if(!need("cache-seg-path", seg.size() > 0u)) { p.close(); return false }

    var opened = ui_fonts::FontCache.open(dir.to_view(), 4u32, 33554432u64)
    if(!need("cache-open", opened is Result.Ok)) { p.close(); return false }
    var Ok(cache) = opened else return false
    var spec = ui_fonts::CachePut { family : string_view("Segoe UI"), style : string_view("Regular"),
        variant_name : string_view("normal"), expected_sha : string_view(""), license : string_view("system"),
        source_url : string_view("local"), version : string_view("1"), pinned : false }
    var put = unsafe(ui_fonts::cache_store_file(&raw mut cache, seg.to_view(), &spec))
    if(!need("cache-store", put is Result.Ok)) { cache.close(); p.close(); return false }
    var Ok(handle) = put else return false
    var lf = unsafe(ui_fonts::cache_load_font(&raw mut cache, handle))
    if(!need("cache-load-font", lf is Result.Ok)) { cache.close(); p.close(); return false }
    var Ok(cf) = lf else return false
    if(!need("cache-glyph", cf.glyph(0x41u32) is Result.Ok)) { cache.close(); p.close(); return false }
    var e1 = unsafe(ui_fonts::cache_find_entry(&raw mut cache, string_view("Segoe UI"), string_view("Regular"), string_view("normal")))
    var e2 = unsafe(ui_fonts::cache_find_entry(&raw mut cache, string_view("Segoe UI"), string_view("Regular"), string_view("normal")))
    if(!need("cache-hit", e1 is Result.Ok && e2 is Result.Ok && cache.hits_value() >= 2u32)) { cache.close(); p.close(); return false }
    var count1 = cache.count()
    cache.close()
    var reopened = ui_fonts::FontCache.open(dir.to_view(), 4u32, 33554432u64)
    if(!need("cache-reopen", reopened is Result.Ok)) { p.close(); return false }
    var Ok(cache2) = reopened else return false
    var count2 = cache2.count()
    var e3 = unsafe(ui_fonts::cache_find_entry(&raw mut cache2, string_view("Segoe UI"), string_view("Regular"), string_view("normal")))
    if(!need("cache-manifest-reload", count1 == 1u32 && count2 == 1u32 && e3 is Result.Ok)) { cache2.close(); p.close(); return false }
    var meta = unsafe(ui_fonts::cache_record_at(&raw mut cache2, 0u32))
    if(meta is Option.Some) {
        var Some(mv) = meta else return false
        if(!need("cache-record", mv.bytes > 0u64 && mv.sha256.size() == 64u)) { cache2.close(); p.close(); return false }
        unsafe { printf("ui_windows_text cache entries=%u bytes=%llu path=%s\n", count2, mv.bytes, mv.path.data()) }
    }
    cache2.close()
    var _rm1 = fs::remove_dir_all(&dp.as_path())
    if(!need("cache-cleanup", !fs::exists(&dp.as_path()))) { p.close(); return false }
    p.close()
    ui_fonts::shutdown()
    return true
}

func test_directwrite_shaping() : bool {
  unsafe {
    var p = ui_fonts::FontProvider.new(1024u32, 8u32, 1024u32, 67108864u64)
    var _n = p.discover()
    var seg = regular_font_path(&raw mut p, string_view("Segoe UI"))
    var nirmala = regular_font_path(&raw mut p, string_view("Nirmala UI"))
    var yahei = regular_font_path(&raw mut p, string_view("Microsoft YaHei"))
    var tahoma = regular_font_path(&raw mut p, string_view("Tahoma"))
    var arial = regular_font_path(&raw mut p, string_view("Arial"))
    if(!need("shape-seg", seg.size() > 0u) || !need("shape-arial", arial.size() > 0u)) { p.close(); return false }

    if(!need("dw-layout-ok", directwrite_layout_ok())) { p.close(); return false }
    if(!need("dw-available", directwrite_available() && shaper_backend_available(ShaperKind.DirectWrite))) { p.close(); return false }
    if(!need("dw-reason-empty", shaper_backend_blocked_reason(ShaperKind.DirectWrite).size() == 0u)) { p.close(); return false }
    if(!need("dw-bidi-available", directwrite_bidi_available())) { p.close(); return false }
    var dcaps = shaper_caps(ShaperKind.DirectWrite)
    if(!need("dw-caps", dcaps.kerning && dcaps.ligatures && dcaps.complex_scripts && dcaps.features && dcaps.bidi)) { p.close(); return false }
    if(!need("dw-name", shaper_name(ShaperKind.DirectWrite).equals_with_len("directwrite", 11u))) { p.close(); return false }
    unsafe {
        printf("ui_windows_text directwrite layout_ok=1 available=1 bidi=1 caps k=%d l=%d c=%d f=%d b=%d\n",
            dcaps.kerning as int, dcaps.ligatures as int, dcaps.complex_scripts as int, dcaps.features as int, dcaps.bidi as int)
    }

    var set = ui_internal::text_font_set_new()
    var added_seg = ui_internal::text_font_set_add_path(&raw mut set, seg.to_view())
    var added_nir = false
    if(nirmala.size() > 0u) { added_nir = ui_internal::text_font_set_add_path(&raw mut set, nirmala.to_view()) }
    var added_cjk = false
    if(yahei.size() > 0u) { added_cjk = ui_internal::text_font_set_add_path(&raw mut set, yahei.to_view()) }
    if(tahoma.size() > 0u) { var _ = ui_internal::text_font_set_add_path(&raw mut set, tahoma.to_view()) }
    var added_arial = ui_internal::text_font_set_add_path(&raw mut set, arial.to_view())
    if(!need("set-add-base", added_seg && added_arial)) { set.close(); p.close(); return false }

    var ctx = ui_internal::text_context_from_set(&raw mut set)
    ctx.set_shaper(ShaperKind.DirectWrite)
    var st = body_style(); var c = no_wrap()

    // Latin advances/kerning and glyph identity with our font parser.
    var hello = shaper_shape(&ctx, "Hello", st, c, 0u32)
    if(!need("dw-hello-ok", hello is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(hr) = hello else return false
    if(!need("dw-hello-count", hr.glyphs.size() == 5u && has_nonzero_gid(&hr) && hr.metrics.width > 0.0f)) { hr.close(); set.close(); p.close(); return false }
    if(!need("dw-hello-sum", advance_sum_q(&hr) as float / 64.0f == hr.metrics.width)) { hr.close(); set.close(); p.close(); return false }
    unsafe {
        printf("ui_windows_text directwrite Hello glyphs=%llu width=%.3f gids=", hr.glyphs.size() as u64, hr.metrics.width)
        var gi : size_t = 0u
        while(gi < hr.glyphs.size()) { printf("%u ", hr.glyphs.get_ptr(gi)[0].glyph_id as int); gi = gi + 1u }
        printf("\n")
    }
    // DirectWrite glyph IDs for this face must rasterize through our parser.
    var seg_h = p.find(string_view("Segoe UI"), 400u16, false)
    if(!need("dw-seg-handle", seg_h is Result.Ok)) { hr.close(); set.close(); p.close(); return false }
    var Ok(sh2) = seg_h else return false
    var seg_load = p.load_font(sh2)
    if(!need("dw-seg-load", seg_load is Result.Ok)) { hr.close(); set.close(); p.close(); return false }
    var Ok(seg_font) = seg_load else return false
    var gid_ok = true
    var gi2 : size_t = 0u
    while(gi2 < hr.glyphs.size()) {
        var gid = hr.glyphs.get_ptr(gi2)[0].glyph_id
        var bm = ui_internal::glyph_bitmap(&seg_font, gid, 24.0f, 0u8)
        if(bm is Result.Err) { gid_ok = false }
        else { var Ok(bmv) = bm else return false; if(bmv.width == 0u32 || bmv.height == 0u32) { gid_ok = false } }
        gi2 = gi2 + 1u
    }
    if(!need("dw-gid-parser-identity", gid_ok)) { hr.close(); set.close(); p.close(); return false }
    var plain_gid = seg_font.glyph(0x48u32)
    if(plain_gid is Result.Ok) { var Ok(pg) = plain_gid else return false; if(!need("dw-H-gid-match", pg == hr.glyphs.get_ptr(0)[0].glyph_id)) { hr.close(); set.close(); p.close(); return false } }
    hr.close()

    // Kerning/metrics: AV should not be wider than A + V.
    var ra = shaper_shape(&ctx, "A", st, c, 0u32)
    var rv = shaper_shape(&ctx, "V", st, c, 0u32)
    var rav = shaper_shape(&ctx, "AV", st, c, 0u32)
    if(!need("dw-av-ok", ra is Result.Ok && rv is Result.Ok && rav is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(ra_r) = ra else return false; var Ok(rv_r) = rv else return false; var Ok(rav_r) = rav else return false
    if(!need("dw-av-kerning", rav_r.metrics.width <= ra_r.metrics.width + rv_r.metrics.width + 0.001f)) { ra_r.close(); rv_r.close(); rav_r.close(); set.close(); p.close(); return false }
    if(!need("dw-av-sum", advance_sum_q(&rav_r) as float / 64.0f == rav_r.metrics.width)) { ra_r.close(); rv_r.close(); rav_r.close(); set.close(); p.close(); return false }
    unsafe { printf("ui_windows_text directwrite kerning A=%.3f V=%.3f AV=%.3f\n", ra_r.metrics.width, rv_r.metrics.width, rav_r.metrics.width) }
    ra_r.close(); rv_r.close(); rav_r.close()

    // Arabic (RTL) shaping: joined glyph ids differ from nominal cmap, visual
    // order clusters descending.
    var ar = shaper_shape(&ctx, "مرحبا", st, c, 0u32)
    if(!need("dw-arabic-ok", ar is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(ar_r) = ar else return false
    if(!need("dw-arabic-count", ar_r.glyphs.size() == 5u && has_nonzero_gid(&ar_r) && ar_r.metrics.width > 0.0f)) { ar_r.close(); set.close(); p.close(); return false }
    if(!need("dw-arabic-rtl-order", ar_r.glyphs.get_ptr(0)[0].cluster == 8u32 && ar_r.glyphs.get_ptr(4)[0].cluster == 0u32)) { ar_r.close(); set.close(); p.close(); return false }
    var nominal_alef = seg_font.glyph(0x627u32)
    if(nominal_alef is Result.Ok) {
        var Ok(na) = nominal_alef else return false
        if(!need("dw-arabic-shaped", ar_r.glyphs.get_ptr(0)[0].glyph_id != na)) { ar_r.close(); set.close(); p.close(); return false }
    }
    unsafe {
        printf("ui_windows_text directwrite arabic glyphs=%llu width=%.3f gids=", ar_r.glyphs.size() as u64, ar_r.metrics.width)
        var ai : size_t = 0u
        while(ai < ar_r.glyphs.size()) { printf("%u(cl=%u,adv=%d) ", ar_r.glyphs.get_ptr(ai)[0].glyph_id as int, ar_r.glyphs.get_ptr(ai)[0].cluster, ar_r.glyphs.get_ptr(ai)[0].advance_q); ai = ai + 1u }
        printf("\n")
    }
    ar_r.close()

    // AnalyzeScript hardening: leading neutral punctuation inside an Arabic
    // run, and leading spaces before an Arabic run.
    var punct_res = shaper_shape(&ctx, "،مرحبا", st, c, 0u32)
    if(!need("dw-lead-punct-ok", punct_res is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(punct_r) = punct_res else return false
    var uniq_p = vector<u16>()
    var upi : size_t = 0u
    while(upi < punct_r.glyphs.size() && upi < 5u) {
        var ug = punct_r.glyphs.get_ptr(upi)[0].glyph_id
        var seen = false
        var uj : size_t = 0u
        while(uj < uniq_p.size()) { if(uniq_p.get_ptr(uj)[0] == ug) { seen = true; break }; uj = uj + 1u }
        if(!seen) { uniq_p.push(ug) }
        upi = upi + 1u
    }
    if(!need("dw-lead-punct-shape", punct_r.glyphs.size() == 6u && has_nonzero_gid(&punct_r) && uniq_p.size() >= 4u)) {
        uniq_p.release(); punct_r.close(); set.close(); p.close(); return false
    }
    unsafe {
        printf("ui_windows_text directwrite lead_punct glyphs=%llu gids=", punct_r.glyphs.size() as u64)
        var pg : size_t = 0u
        while(pg < punct_r.glyphs.size()) { printf("%u(cl=%u) ", punct_r.glyphs.get_ptr(pg)[0].glyph_id as int, punct_r.glyphs.get_ptr(pg)[0].cluster); pg = pg + 1u }
        printf("\n")
    }
    uniq_p.release(); punct_r.close()
    var spaced_res = shaper_shape(&ctx, "  مرحبا", st, c, 0u32)
    if(!need("dw-lead-space-ok", spaced_res is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(spaced_r) = spaced_res else return false
    var uniq_s = vector<u16>()
    var usi : size_t = 0u
    while(usi < spaced_r.glyphs.size()) {
        var sgid = spaced_r.glyphs.get_ptr(usi)[0].glyph_id
        var sseen = false
        var usj : size_t = 0u
        while(usj < uniq_s.size()) { if(uniq_s.get_ptr(usj)[0] == sgid) { sseen = true; break }; usj = usj + 1u }
        if(!sseen) { uniq_s.push(sgid) }
        usi = usi + 1u
    }
    if(!need("dw-lead-space-shape", spaced_r.glyphs.size() == 7u && has_nonzero_gid(&spaced_r) && uniq_s.size() >= 5u && spaced_r.metrics.width > 0.0f)) {
        uniq_s.release(); spaced_r.close(); set.close(); p.close(); return false
    }
    unsafe {
        printf("ui_windows_text directwrite lead_space glyphs=%llu width=%.3f gids=", spaced_r.glyphs.size() as u64, spaced_r.metrics.width)
        var sg : size_t = 0u
        while(sg < spaced_r.glyphs.size()) { printf("%u(cl=%u) ", spaced_r.glyphs.get_ptr(sg)[0].glyph_id as int, spaced_r.glyphs.get_ptr(sg)[0].cluster); sg = sg + 1u }
        printf("\n")
    }
    uniq_s.release(); spaced_r.close()

    // Hebrew RTL shaping.
    var he = shaper_shape(&ctx, "שלום", st, c, 0u32)
    if(!need("dw-hebrew-ok", he is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(he_r) = he else return false
    if(!need("dw-hebrew", he_r.glyphs.size() == 4u && has_nonzero_gid(&he_r) && he_r.glyphs.get_ptr(0)[0].cluster > he_r.glyphs.get_ptr(3)[0].cluster && he_r.metrics.width > 0.0f)) { he_r.close(); set.close(); p.close(); return false }
    he_r.close()

    // Devanagari: complex reordering/ligature count and mark placement.
    if(!need("shape-nirmala", added_nir)) { set.close(); p.close(); return false }
    var dv = shaper_shape(&ctx, "नमस्ते", st, c, 0u32)
    if(!need("dw-deva-ok", dv is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(dv_r) = dv else return false
    var deva_nonzero = has_nonzero_gid(&dv_r)
    if(!need("dw-deva-shape", dv_r.glyphs.size() >= 3u && dv_r.glyphs.size() < 6u && deva_nonzero && dv_r.metrics.width > 0.0f)) { dv_r.close(); set.close(); p.close(); return false }
    if(!need("dw-deva-face", dv_r.glyphs.get_ptr(0)[0].face == 1u32)) { dv_r.close(); set.close(); p.close(); return false }
    unsafe {
        printf("ui_windows_text directwrite deva glyphs=%llu width=%.3f gids=", dv_r.glyphs.size() as u64, dv_r.metrics.width)
        var di : size_t = 0u
        while(di < dv_r.glyphs.size()) { printf("%u(cl=%u,adv=%d,x=%d) ", dv_r.glyphs.get_ptr(di)[0].glyph_id as int, dv_r.glyphs.get_ptr(di)[0].cluster, dv_r.glyphs.get_ptr(di)[0].advance_q, dv_r.glyphs.get_ptr(di)[0].x_q); di = di + 1u }
        printf("\n")
    }
    dv_r.close()

    // CJK TTC face (Microsoft YaHei, face type collection).
    if(!need("shape-yahei", added_cjk)) { set.close(); p.close(); return false }
    var cj = shaper_shape(&ctx, "世界", st, c, 0u32)
    if(!need("dw-cjk-ok", cj is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(cj_r) = cj else return false
    if(!need("dw-cjk", cj_r.glyphs.size() == 2u && has_nonzero_gid(&cj_r) && cj_r.glyphs.get_ptr(0)[0].face == 2u32 && cj_r.metrics.width > 0.0f)) { cj_r.close(); set.close(); p.close(); return false }
    unsafe { printf("ui_windows_text directwrite cjk glyphs=%llu width=%.3f gid0=%u face=%u\n", cj_r.glyphs.size() as u64, cj_r.metrics.width, cj_r.glyphs.get_ptr(0)[0].glyph_id as int, cj_r.glyphs.get_ptr(0)[0].face) }
    cj_r.close()

    // Auto mixed runs + fallback faces.
    var actx = ui_internal::text_context_from_set(&raw mut set)
    actx.set_shaper(ShaperKind.Auto)
    var bctx = ui_internal::text_context_from_set(&raw mut set)
    var mixed : string_view = "Hello مرحبا שלום नमस्ते 世界"
    var ma = shaper_shape(&actx, mixed, st, c, 0u32)
    var mb = shaper_shape(&bctx, mixed, st, c, 0u32)
    if(!need("dw-mixed-ok", ma is Result.Ok && mb is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(ma_r) = ma else return false; var Ok(mb_r) = mb else return false
    var saw0 = false; var saw1 = false; var saw2 = false; var mixed_bad = false
    var mi : size_t = 0u
    while(mi < ma_r.glyphs.size()) {
        var g = ma_r.glyphs.get_ptr(mi)[0]
        if(g.face == 0u32) { saw0 = true } else if(g.face == 1u32) { saw1 = true } else if(g.face == 2u32) { saw2 = true }
        if(g.glyph_id == 0u16 || g.cluster >= mixed.size() as u32 || g.kind != 1u8) { mixed_bad = true }
        mi = mi + 1u
    }
    if(!need("dw-mixed-runs", saw0 && saw1 && saw2 && !mixed_bad)) { ma_r.close(); mb_r.close(); set.close(); p.close(); return false }
    if(!need("dw-mixed-short", ma_r.glyphs.size() < mb_r.glyphs.size() && ma_r.glyphs.size() > 15u)) { ma_r.close(); mb_r.close(); set.close(); p.close(); return false }
    if(!need("dw-mixed-width", ma_r.metrics.width > 0.0f && ma_r.lines.size() == 1u)) { ma_r.close(); mb_r.close(); set.close(); p.close(); return false }
    unsafe { printf("ui_windows_text directwrite mixed glyphs=%llu builtin_glyphs=%llu width=%.3f faces=0:%d,1:%d,2:%d\n", ma_r.glyphs.size() as u64, mb_r.glyphs.size() as u64, ma_r.metrics.width, saw0 as int, saw1 as int, saw2 as int) }
    ma_r.close(); mb_r.close()

    // Line wrapping with rebuilt lines.
    var cw = no_wrap()
    cw.wrap = WrapMode.Wrap; cw.max_width = 80.0f
    var wr = shaper_shape(&actx, "The quick brown fox jumps over the lazy dog", st, cw, 0u32)
    if(!need("dw-wrap-ok", wr is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(wr_r) = wr else return false
    if(!need("dw-wrap-lines", wr_r.lines.size() >= 2u && wr_r.metrics.height > 0.0f && wr_r.metrics.width > 0.0f)) { wr_r.close(); set.close(); p.close(); return false }
    unsafe { printf("ui_windows_text directwrite wrap lines=%llu width=%.3f height=%.3f\n", wr_r.lines.size() as u64, wr_r.metrics.width, wr_r.metrics.height) }
    wr_r.close()

    // Feature path: Arial tnum must select a different digit-1 glyph.
    var aset = ui_internal::text_font_set_new()
    var _a = ui_internal::text_font_set_add_path(&raw mut aset, arial.to_view())
    var axctx = ui_internal::text_context_from_set(&raw mut aset)
    axctx.set_shaper(ShaperKind.DirectWrite)
    var ft_style = body_style(); ft_style.features.tabular_numbers = true
    var plain1 = shaper_shape(&axctx, "1", st, c, 0u32)
    var tnum1 = shaper_shape(&axctx, "1", ft_style, c, 0u32)
    if(!need("dw-tnum-ok", plain1 is Result.Ok && tnum1 is Result.Ok)) { aset.close(); set.close(); p.close(); return false }
    var Ok(pl_r) = plain1 else return false; var Ok(tn_r) = tnum1 else return false
    if(!need("dw-tnum-feature", pl_r.glyphs.get_ptr(0)[0].glyph_id != tn_r.glyphs.get_ptr(0)[0].glyph_id)) { pl_r.close(); tn_r.close(); aset.close(); set.close(); p.close(); return false }
    unsafe { printf("ui_windows_text directwrite feature tnum Arial gid_plain=%u gid_tnum=%u\n", pl_r.glyphs.get_ptr(0)[0].glyph_id as int, tn_r.glyphs.get_ptr(0)[0].glyph_id as int) }
    pl_r.close(); tn_r.close()
    aset.close()

    // Headless rasterization: glyph_bitmap + atlas blit into a ColorBuffer.
    var gid_a = seg_font.glyph(0x41u32)
    if(gid_a is Result.Ok) {
        var Ok(ga) = gid_a else return false
        var bmp = ui_internal::glyph_bitmap(&seg_font, ga, 32.0f, 0u8)
        if(!need("raster-bitmap-ok", bmp is Result.Ok)) { set.close(); p.close(); return false }
        var Ok(bm) = bmp else return false
        var nonzero = false
        var pi : size_t = 0u
        while(pi < bm.pixels.size()) { if(bm.pixels.get_ptr(pi)[0] != 0u8) { nonzero = true; break }; pi = pi + 1u }
        if(!need("raster-bitmap-ink", bm.width >= 4u32 && bm.height >= 4u32 && bm.pixels.size() == (bm.width as size_t) * (bm.height as size_t) && nonzero && !bm.placeholder && bm.outline_kind == 1u8 && bm.advance > 0.0f)) {
            set.close(); p.close(); return false
        }
        var atlas = ui_internal::GlyphAtlas.new(2u32, 512u32)
        var cb = ui_internal::ColorBuffer.new(64u32, 64u32)
        ui_internal::raster_fill(&raw mut cb, Color { r : 255u8, g : 255u8, b : 255u8, a : 255u8 })
        var en = ui_internal::glyph_atlas_get(&raw mut atlas, &seg_font, 0x51u64, ga, 32.0f, 0u8)
        if(!need("raster-atlas-get", en is Result.Ok)) { atlas.close(); set.close(); p.close(); return false }
        var Ok(en_v) = en else return false
        ui_internal::glyph_atlas_blit(&raw mut atlas, &en_v, &raw mut cb, 8.0f, 48.0f, Color { r : 20u8, g : 30u8, b : 50u8, a : 255u8 }, 1.0f)
        var blitted = false
        var ci : size_t = 0u
        while(ci < cb.pixels.size()) { if(cb.pixels.get_ptr(ci)[0] != 255u8) { blitted = true; break }; ci = ci + 1u }
        var ast = atlas.stats()
        if(!need("raster-atlas-blit", blitted && ast.entries >= 1u32 && ast.rasterized >= 1u32 && en_v.width >= 4u32 && en_v.height >= 4u32)) {
            atlas.close(); set.close(); p.close(); return false
        }
        unsafe { printf("ui_windows_text headless_raster gid=%u bitmap=%ux%u atlas_entries=%u rasterized=%u blitted=%d\n", ga as int, bm.width as int, bm.height as int, ast.entries, ast.rasterized, blitted as int) }
        atlas.close()
    } else { unsafe { printf("ui_windows_text raster BLOCKED Segoe UI A missing\n") } }

    // Missing/forced failure: builtin fallback keeps working.
    directwrite_test_force_unavailable(true)
    if(!need("force-unavailable", !directwrite_available() && !shaper_backend_available(ShaperKind.DirectWrite))) { set.close(); p.close(); return false }
    if(!need("force-reason", shaper_backend_blocked_reason(ShaperKind.DirectWrite).size() > 0u)) { set.close(); p.close(); return false }
    var fcaps = shaper_caps(ShaperKind.DirectWrite)
    if(!need("force-caps", !fcaps.kerning && !fcaps.ligatures && !fcaps.complex_scripts && !fcaps.features && !fcaps.bidi)) { set.close(); p.close(); return false }
    var force_bidi = bidi_reorder("abc", false)
    var force_bidi_ok = false
    if(fribidi_available()) { force_bidi_ok = force_bidi.available } else { force_bidi_ok = !force_bidi.available }
    if(!need("force-bidi-fallback", force_bidi_ok)) { set.close(); p.close(); return false }
    unsafe { printf("ui_windows_text bidi forced_unavailable available=%d fribidi=%d\n", force_bidi.available as int, fribidi_available() as int) }
    force_bidi.codepoints.release()
    force_bidi.visual.release()
    force_bidi.logical_to_visual.release()
    force_bidi.visual_to_logical.release()
    force_bidi.levels.release()
    var fctx = ui_internal::text_context_from_set(&raw mut set)
    fctx.set_shaper(ShaperKind.DirectWrite)
    var explicit_forbidden = shaper_shape(&fctx, "Hello", st, c, 0u32)
    if(!need("force-explicit-err", explicit_forbidden is Result.Err)) { set.close(); p.close(); return false }
    var factx = ui_internal::text_context_from_set(&raw mut set)
    factx.set_shaper(ShaperKind.Auto)
    var auto_fallback = shaper_shape(&factx, "Hello", st, c, 0u32)
    var builtin_r = shaper_shape(&bctx, "Hello", st, c, 0u32)
    if(!need("force-auto-ok", auto_fallback is Result.Ok && builtin_r is Result.Ok)) { set.close(); p.close(); return false }
    var Ok(fo_r) = auto_fallback else return false; var Ok(bi_r) = builtin_r else return false
    if(!harfbuzz_available()) {
        if(!need("force-auto-builtin", same_shape_exact(&fo_r, &bi_r))) { fo_r.close(); bi_r.close(); set.close(); p.close(); return false }
    }
    unsafe { printf("ui_windows_text directwrite forced_unavailable auto_glyphs=%llu builtin_glyphs=%llu hb=%d\n", fo_r.glyphs.size() as u64, bi_r.glyphs.size() as u64, harfbuzz_available() as int) }
    fo_r.close(); bi_r.close()
    directwrite_test_force_unavailable(false)
    if(!need("force-restored", directwrite_available() && shaper_backend_available(ShaperKind.DirectWrite))) { set.close(); p.close(); return false }
    var again = shaper_shape(&ctx, "Hello", st, c, 0u32)
    if(!need("force-restored-shape", again is Result.Ok)) { set.close(); p.close(); return false }
    if(again is Result.Ok) { var Ok(ag_r) = again else return false; ag_r.close() }

    set.close()
    p.close()
    ui_fonts::shutdown()
    return true
  }
}

func bidi_release(b : &mut BidiResult) {
    b.codepoints.release()
    b.visual.release()
    b.logical_to_visual.release()
    b.visual_to_logical.release()
    b.levels.release()
}

func bidi_inverse_ok(b : &BidiResult) : bool {
    unsafe {
        var n = b.codepoints.size()
        if(b.visual.size() != n || b.logical_to_visual.size() != n ||
           b.visual_to_logical.size() != n || b.levels.size() != n) { return false }
        var i : size_t = 0u
        while(i < n) {
            var v = b.logical_to_visual.get_ptr(i)[0]
            if(v < 0i32 || v as size_t >= n) { return false }
            if(b.visual_to_logical.get_ptr(v as size_t)[0] != i as i32) { return false }
            if(b.visual.get_ptr(v as size_t)[0] != b.codepoints.get_ptr(i)[0]) { return false }
            i = i + 1u
        }
        return true
    }
}

func test_directwrite_bidi() : bool {
    unsafe {
        if(!need("bidi-layout-ok", directwrite_layout_ok())) { return false }
        if(!need("bidi-available", directwrite_bidi_available())) { return false }

        // Latin + Arabic, LTR base. Logical: a b c م ر ح ب ا
        var ar = bidi_reorder("abcمرحبا", false)
        if(!need("bidi-ar-available", ar.available && ar.codepoints.size() == 8u && bidi_inverse_ok(&ar))) {
            bidi_release(&mut ar); return false
        }
        var exp_ar : [8]u32 = [0x61u32, 0x62u32, 0x63u32, 0x627u32, 0x628u32, 0x62Du32, 0x631u32, 0x645u32]
        var ar_order_ok = true
        var ar_level_ok = true
        var ai : size_t = 0u
        while(ai < 8u) {
            if(ar.visual.get_ptr(ai)[0] != exp_ar[ai]) { ar_order_ok = false }
            if(ai < 3u) { if(ar.levels.get_ptr(ai)[0] != 0u8) { ar_level_ok = false } }
            else { if((ar.levels.get_ptr(ai)[0] & 1u8) != 1u8) { ar_level_ok = false } }
            ai = ai + 1u
        }
        if(!need("bidi-ar-order", ar_order_ok && ar.logical_to_visual.get_ptr(3)[0] == 7i32 &&
            ar.logical_to_visual.get_ptr(7)[0] == 3i32 && ar.visual_to_logical.get_ptr(7)[0] == 3i32 &&
            ar.visual_to_logical.get_ptr(3)[0] == 7i32)) { bidi_release(&mut ar); return false }
        if(!need("bidi-ar-levels", ar_level_ok)) { bidi_release(&mut ar); return false }
        if(!need("bidi-ar-caret", bidi_visual_for_logical(&ar, 3) == 7i32 &&
            bidi_logical_for_visual(&ar, 7) == 3i32 &&
            bidi_caret_visual("abcمرحبا", 0u32, false) == 0i32 &&
            bidi_caret_visual("abcمرحبا", 3u32, false) == 7i32 &&
            bidi_caret_visual("abcمرحبا", 11u32, false) == 3i32)) { bidi_release(&mut ar); return false }
        printf("ui_windows_text bidi arabic_ltr visual=")
        ai = 0u
        while(ai < 8u) { printf("%x ", ar.visual.get_ptr(ai)[0]); ai = ai + 1u }
        printf("levels=")
        ai = 0u
        while(ai < 8u) { printf("%u", ar.levels.get_ptr(ai)[0] as int); ai = ai + 1u }
        printf(" l2v3=%d l2v7=%d caret3=%d caret11=%d\n", ar.logical_to_visual.get_ptr(3)[0], ar.logical_to_visual.get_ptr(7)[0],
            bidi_caret_visual("abcمرحبا", 3u32, false), bidi_caret_visual("abcمرحبا", 11u32, false))
        bidi_release(&mut ar)

        // Latin + Hebrew, LTR base. Logical: a b c ש ל ו ם
        var he = bidi_reorder("abcשלום", false)
        if(!need("bidi-he-available", he.available && he.codepoints.size() == 7u && bidi_inverse_ok(&he))) {
            bidi_release(&mut he); return false
        }
        var exp_he : [7]u32 = [0x61u32, 0x62u32, 0x63u32, 0x5DDu32, 0x5D5u32, 0x5DCu32, 0x5E9u32]
        var he_order_ok = true
        var hi : size_t = 0u
        while(hi < 7u) { if(he.visual.get_ptr(hi)[0] != exp_he[hi]) { he_order_ok = false }; hi = hi + 1u }
        if(!need("bidi-he-order", he_order_ok && bidi_visual_for_logical(&he, 3) == 6i32 &&
            bidi_logical_for_visual(&he, 6) == 3i32)) { bidi_release(&mut he); return false }
        printf("ui_windows_text bidi hebrew_ltr visual=")
        hi = 0u
        while(hi < 7u) { printf("%x ", he.visual.get_ptr(hi)[0]); hi = hi + 1u }
        printf("levels=")
        hi = 0u
        while(hi < 7u) { printf("%u", he.levels.get_ptr(hi)[0] as int); hi = hi + 1u }
        printf("\n")
        bidi_release(&mut he)

        // RTL base paragraph: Latin run must land at the visual end.
        var rtl = bidi_reorder("abcمرحبا", true)
        if(!need("bidi-rtl-available", rtl.available && rtl.codepoints.size() == 8u && bidi_inverse_ok(&rtl))) {
            bidi_release(&mut rtl); return false
        }
        var exp_rtl : [8]u32 = [0x627u32, 0x628u32, 0x62Du32, 0x631u32, 0x645u32, 0x61u32, 0x62u32, 0x63u32]
        var rtl_order_ok = true
        var ri : size_t = 0u
        while(ri < 8u) { if(rtl.visual.get_ptr(ri)[0] != exp_rtl[ri]) { rtl_order_ok = false }; ri = ri + 1u }
        if(!need("bidi-rtl-order", rtl_order_ok && rtl.levels.get_ptr(0)[0] == 2u8 && rtl.levels.get_ptr(5)[0] == 1u8)) {
            printf("ui_windows_text bidi rtl debug visual=")
            ri = 0u
            while(ri < 8u) { printf("%x ", rtl.visual.get_ptr(ri)[0]); ri = ri + 1u }
            printf("levels=")
            ri = 0u
            while(ri < 8u) { printf("%u", rtl.levels.get_ptr(ri)[0] as int); ri = ri + 1u }
            printf("\n")
            bidi_release(&mut rtl); return false
        }
        printf("ui_windows_text bidi arabic_rtl_base visual=")
        ri = 0u
        while(ri < 8u) { printf("%x ", rtl.visual.get_ptr(ri)[0]); ri = ri + 1u }
        printf("levels=")
        ri = 0u
        while(ri < 8u) { printf("%u", rtl.levels.get_ptr(ri)[0] as int); ri = ri + 1u }
        printf("\n")
        bidi_release(&mut rtl)

        // Mixed Latin + Arabic + Hebrew paragraph: maps stay a permutation.
        var mixed = bidi_reorder("Hello مرحبا שלום", false)
        if(!need("bidi-mixed", mixed.available && mixed.codepoints.size() == 16u &&
            bidi_inverse_ok(&mixed) && mixed.levels.get_ptr(0)[0] == 0u8 &&
            mixed.levels.get_ptr(8)[0] == 1u8 && mixed.logical_to_visual.get_ptr(8)[0] != 8i32)) {
            bidi_release(&mut mixed); return false
        }
        printf("ui_windows_text bidi mixed_ok codepoints=%llu l2v8=%d v2l8=%d\n", mixed.codepoints.size() as u64,
            mixed.logical_to_visual.get_ptr(8)[0], mixed.visual_to_logical.get_ptr(8)[0])
        bidi_release(&mut mixed)
        return true
    }
}

public func main(argc : int, argv : **char) : int {
    var ok = true
    if(!test_discovery_and_provider()) { ok = false }
    if(!test_font_cache_windows()) { ok = false }
    if(!test_directwrite_shaping()) { ok = false }
    if(!test_directwrite_bidi()) { ok = false }
    if(ok) {
        unsafe { printf("UI WINDOWS TEXT PASS\n") }
        return 0
    }
    unsafe { printf("UI WINDOWS TEXT FAIL\n") }
    return 1
}
