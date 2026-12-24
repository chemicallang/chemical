public namespace font {

using std::Result;
using std::string;
using std::string_view;
using std::vector;
using fs::File;
using fs::OpenOptions;

// ---------------------------------------------------------------------------
// TTF/OTF font parser
// ---------------------------------------------------------------------------
// Parses TrueType font tables and extracts glyph data.
// Does NOT perform hinting, ligatures, or complex shaping.

func read_u16_be(data : *u8, offset : size_t) : u16 {
        unsafe {
        return ((data[offset] as u16) << 8) | (data[offset + 1] as u16)

        }
    }

func read_u32_be(data : *u8, offset : size_t) : u32 {
        unsafe {
        return ((data[offset] as u32) << 24) | ((data[offset + 1] as u32) << 16) |
               ((data[offset + 2] as u32) << 8) | (data[offset + 3] as u32)

        }
    }

func read_i16_be(data : *u8, offset : size_t) : i16 {
    var val = read_u16_be(data, offset)
    return val as i16
}

func read_i32_be(data : *u8, offset : size_t) : i32 {
    var val = read_u32_be(data, offset)
    return val as i32
}

@direct_init
public struct Font {
    // Parsed state is owned by the Font. Callers use the read-only accessors
    // below; exposing the backing vector/table offsets would let safe code
    // forge a Font and drive unchecked reads in the glyph parser.
    internal var data : vector<u8>
    internal var tables : vector<FontTable>
    internal var units_per_em : u16
    internal var ascent : i16
    internal var descent : i16
    internal var line_gap_units : i16
    internal var cap_height_units : i16
    internal var x_height_units : i16
    internal var num_glyphs : u16
    internal var loaded : bool
    internal var face_offset : size_t
    internal var face_index : u16
    internal var is_collection : bool
    internal var outline_kind : u8
    internal var weight_class : u16
    internal var italic : bool
    internal var family_value : string
    internal var style_value : string
    internal var kern_pairs : vector<KernPair>

    @make
    func make() : Font {
        return Font {
            data : vector<u8>(),
            tables : vector<FontTable>(),
            units_per_em : 0,
            ascent : 0,
            descent : 0,
            line_gap_units : 0,
            cap_height_units : 0,
            x_height_units : 0,
            num_glyphs : 0,
            loaded : false,
            face_offset : 0u,
            face_index : 0u16,
            is_collection : false,
            outline_kind : 0u8,
            weight_class : 400u16,
            italic : false,
            family_value : string(),
            style_value : string(),
            kern_pairs : vector<KernPair>()
        }
    }

    // ── safe construction ────────────────────────────────────────────────

    // Parse a TrueType/OpenType font from memory.
    func load(data : &[u8]) : std::Result<Font, FontError> {
        return decode_font(data.data(), data.size())
    }

    // Read and parse a font from a filesystem path.
    func from_path(path : &path::Path) : std::Result<Font, FontError> {
        return load_from_path(path)
    }

    // ── safe metrics ─────────────────────────────────────────────────────

    public func is_loaded(&self) : bool { return self.loaded }
    public func em_size(&self) : u16 { return self.units_per_em }
    public func ascender(&self) : i16 { return self.ascent }
    public func descender(&self) : i16 { return self.descent }
    public func line_gap(&self) : i16 { return self.line_gap_units }
    public func cap_height(&self) : i16 { return self.cap_height_units }
    public func x_height(&self) : i16 { return self.x_height_units }
    public func glyph_count(&self) : u16 { return self.num_glyphs }
    public func data_size(&self) : size_t { return self.data.size() }
    public func data_view(&self) : &[u8] { return self.data.as_span() }
    public func table_count(&self) : size_t { return self.tables.size() }
    public func face_index_value(&self) : u16 { return self.face_index }
    public func is_ttc(&self) : bool { return self.is_collection }
    public func has_glyf(&self) : bool { return self.outline_kind == 1u8 }
    public func has_cff(&self) : bool { return self.outline_kind == 2u8 || self.outline_kind == 3u8 }
    public func weight(&self) : u16 { return self.weight_class }
    public func is_italic(&self) : bool { return self.italic }
    public func family(&self) : string_view { return self.family_value.to_view() }
    public func style(&self) : string_view { return self.style_value.to_view() }
    public func kern(&self, left : u16, right : u16) : i16 {
        unsafe {
            var i : size_t = 0u
            while(i < self.kern_pairs.size()) {
                var p = self.kern_pairs.get_ptr(i)
                if(p.left == left && p.right == right) { return p.value }
                i = i + 1u
            }
            return 0i16
        }
    }
    public func load_face(data : &[u8], face_index : u16) : std::Result<Font, FontError> {
        return decode_font_face(data.data(), data.size(), face_index)
    }
    public func from_path_face(path : &path::Path, face_index : u16) : std::Result<Font, FontError> {
        return load_from_path_face(path, face_index)
    }

    /// Verify that the parsed table directory is internally consistent.
    public func validate(&self) : std::Result<std::Unit, FontError> {
        if(!self.loaded || self.data.size() < 12) {
            return std::Result.Err< std::Unit, FontError >(FontError.InvalidFormat(string("font is not loaded")))
        }
        if(self.units_per_em == 0) {
            return std::Result.Err< std::Unit, FontError >(FontError.InvalidFormat(string("units_per_em is zero")))
        }
        var i : size_t = 0
        while(i < self.tables.size()) {
            var t = self.tables.at(i)
            var off = t.offset as size_t
            var len = t.length as size_t
            if(off > self.data.size()) {
                return std::Result.Err< std::Unit, FontError >(FontError.InvalidFormat(string("font table offset is out of range")))
            }
            if(len > self.data.size() - off) {
                return std::Result.Err< std::Unit, FontError >(FontError.InvalidFormat(string("font table length is out of range")))
            }
            i += 1
        }
        return std::Result.Ok< std::Unit, FontError >(std::Unit{})
    }

    func metrics(&self, font_size : float) : FontMetrics {
        return metrics_scaled(self, font_size)
    }

    func line_height(&self) : i32 {
        return impl_font_line_height(unsafe(self as *mut Font))
    }

    // Measure a UTF-8 text run at `font_size` pixels.
    func measure_text(&self, text : &str, font_size : float) : TextMetrics {
        return impl_font_measure_text(unsafe(self as *mut Font), text.data(), text.size(), font_size)
    }

    // ── safe glyph lookup ────────────────────────────────────────────────

    func glyph(&self, codepoint : u32) : std::Result<u16, FontError> {
        var check = self.validate()
        switch(check) {
            Err(e) => { return std::Result.Err<u16, FontError>(e) }
            Ok(_) => { }
        }
        return impl_font_get_glyph(unsafe(self as *mut Font), codepoint)
    }

    func glyph_metrics(&self, glyph_id : u16) : std::Result<GlyphMetrics, FontError> {
        var check = self.validate()
        switch(check) {
            Err(e) => { return std::Result.Err<GlyphMetrics, FontError>(e) }
            Ok(_) => { }
        }
        return impl_font_get_glyph_metrics(unsafe(self as *mut Font), glyph_id)
    }

    func glyph_outline(&self, glyph_id : u16) : std::Result<GlyphOutline, FontError> {
        var check = self.validate()
        switch(check) {
            Err(e) => { return std::Result.Err<GlyphOutline, FontError>(e) }
            Ok(_) => { }
        }
        return impl_font_get_glyph_outline(unsafe(self as *mut Font), glyph_id)
    }
}

@direct_init
public struct KernPair {
    var left : u16
    var right : u16
    var value : i16
}

public struct FontTable {
    var tag : u32
    var offset : u32
    var length : u32
}

impl Copy for FontTable {}

func impl_font_load(path : *char) : std::Result<Font, FontError> {
        unsafe {
        var read_result = fs::raw::read_entire_file(path)
        if(read_result is Result.Err) {
            return std.Result.Err(FontError.FileNotFound())
        }

        var font = Font.make()
        var Ok(data) = read_result else unsafe { unreachable }
        unsafe { memcpy(&raw mut font.data, &raw data, sizeof(vector<u8>)) }
        new(&raw data) vector<u8>()

        var parse_result = parse_font_header(&raw mut font)
        if(parse_result is Result.Err) {
            return std.Result.Err(FontError.InvalidFormat(string("failed to parse font header")))
        }

        font.loaded = true
        return std.Result.Ok(font)

        }
    }

func parse_font_header(font : *mut Font) : std::Result<std::Unit, FontError> {
        unsafe {
        if(font.data.size() < 12) {
            return std.Result.Err(FontError.InvalidFormat(string("font file too small")))
        }

        var sfnt_version = read_u32_be(font.data.data(), font.face_offset)

        // TrueType = 0x00010000, OpenType with CFF = 'OTTO', OpenType with TrueType = 0x00010000
        if(sfnt_version != 0x00010000u32 && sfnt_version != 0x4F54544Fu32) {
            return std.Result.Err(FontError.InvalidFormat(string("not a TrueType or OpenType font")))
        }

        var num_tables = read_u16_be(font.data.data(), font.face_offset + 4u)

        // Parse table directory
        var i : u16 = 0
        while(i < num_tables) {
            var entry_offset = font.face_offset + 12u + (i as size_t) * 16
            if(entry_offset + 16 > font.data.size()) { break }

            var tag = read_u32_be(font.data.data(), entry_offset)
            var checksum = read_u32_be(font.data.data(), entry_offset + 4)
            var table_offset = read_u32_be(font.data.data(), entry_offset + 8)
            var table_length = read_u32_be(font.data.data(), entry_offset + 12)

            var table : FontTable
            table.tag = tag
            table.offset = table_offset
            table.length = table_length
            font.tables.push(table)

            i += 1
        }

        // Read head table for units_per_em
        var head_result = find_table(font, 0x68656164u32) // 'head'
        if(head_result is Result.Ok) {
            var Ok(head) = head_result else unsafe { unreachable }
            if((head.offset as size_t) + 54 <= font.data.size()) {
                font.units_per_em = read_u16_be(font.data.data(), (head.offset as size_t) + 18)
            }
        }
        if(font.units_per_em == 0) {
            return std.Result.Err(FontError.InvalidFormat(string("units_per_em is zero")))
        }

        // Read hhea table for ascent/descent
        var hhea_result = find_table(font, 0x68686561u32) // 'hhea'
        if(hhea_result is Result.Ok) {
            var Ok(hhea) = hhea_result else unsafe { unreachable }
            if((hhea.offset as size_t) + 36 <= font.data.size()) {
                font.ascent = read_i16_be(font.data.data(), (hhea.offset as size_t) + 4)
                font.descent = read_i16_be(font.data.data(), (hhea.offset as size_t) + 6)
                font.line_gap_units = read_i16_be(font.data.data(), (hhea.offset as size_t) + 8)
            }
        }

        // OS/2 supplies typo/win metrics, x-height and cap-height. Missing or
        // older tables are tolerated; hhea remains the fallback.
        var os2_result = find_table(font, 0x4F532F32u32) // 'OS/2'
        if(os2_result is Result.Ok) {
            var Ok(os2) = os2_result else unsafe { unreachable }
            var os2_base = os2.offset as size_t
            if(os2_base + 78 <= font.data.size()) {
                var typo_asc = read_i16_be(font.data.data(), os2_base + 68) as i32
                var typo_desc = read_i16_be(font.data.data(), os2_base + 70) as i32
                var typo_gap = read_i16_be(font.data.data(), os2_base + 72) as i32
                var win_asc = read_u16_be(font.data.data(), os2_base + 74) as i32
                var win_desc = read_u16_be(font.data.data(), os2_base + 76) as i32
                var asc = font.ascent as i32
                var desc = -(font.descent as i32)
                var gap = font.line_gap_units as i32
                if(typo_asc > asc) { asc = typo_asc }
                if(win_asc > asc) { asc = win_asc }
                if(typo_desc < 0) { typo_desc = -typo_desc }
                if(typo_desc > desc) { desc = typo_desc }
                if(win_desc > desc) { desc = win_desc }
                if(typo_gap > gap) { gap = typo_gap }
                font.ascent = asc as i16
                font.descent = (0 - desc) as i16
                font.line_gap_units = gap as i16
                if(os2_base + 90 <= font.data.size()) {
                    font.x_height_units = read_i16_be(font.data.data(), os2_base + 86)
                    font.cap_height_units = read_i16_be(font.data.data(), os2_base + 88)
                }
            }
        }

        // Read maxp table for num_glyphs
        var maxp_result = find_table(font, 0x6D617870u32) // 'maxp'
        if(maxp_result is Result.Ok) {
            var Ok(maxp) = maxp_result else unsafe { unreachable }
            if((maxp.offset as size_t) + 32 <= font.data.size()) {
                font.num_glyphs = read_u16_be(font.data.data(), (maxp.offset as size_t) + 4)
            }
        }

        // Outline kind: glyf/loca (TrueType), CFF, CFF2. A CFF face still
        // loads for metrics/cmap/name; outline lookup reports Unsupported.
        if(find_table(font, 0x676C7966u32) is Result.Ok) { font.outline_kind = 1u8 }
        else if(find_table(font, 0x43464620u32) is Result.Ok) { font.outline_kind = 2u8 }
        else if(find_table(font, 0x43464632u32) is Result.Ok) { font.outline_kind = 3u8 }

        if(os2_result is Result.Ok) {
            var Ok(os2b) = os2_result else unsafe { unreachable }
            var ob = os2b.offset as size_t
            if(ob + 6u <= font.data.size()) { font.weight_class = read_u16_be(font.data.data(), ob + 4u) }
            if(ob + 64u <= font.data.size()) {
                var fs = read_u16_be(font.data.data(), ob + 62u)
                if((fs & 1u16) != 0u16) { font.italic = true }
            }
        }
        if(find_table(font, 0x68656164u32) is Result.Ok) {
            var head2 = find_table(font, 0x68656164u32)
            if(head2 is Result.Ok) {
                var Ok(head3) = head2 else unsafe { unreachable }
                var hb = head3.offset as size_t
                if(hb + 46u <= font.data.size()) {
                    var mac = read_u16_be(font.data.data(), hb + 44u)
                    if((mac & 2u16) != 0u16) { font.italic = true }
                }
            }
        }
        parse_font_names(font)
        return std.Result.Ok(std::Unit{})

        }
    }

func find_table(font : *mut Font, tag : u32) : std::Result<FontTable, FontError> {
        unsafe {
        var i : size_t = 0
        while(i < font.tables.size()) {
            var t = font.tables.get_ptr(i)
            if(t.tag == tag) {
                return std.Result.Ok(font.tables.at(i))
            }
            i += 1
        }
        return std.Result.Err(FontError.InvalidFormat(string("required table not found")))

        }
    }

func append_name_char(out : *mut string, cp : u32) {
    unsafe {
        if(cp == 0u32 || cp > 0x10FFFFu32) { return }
        if(cp < 0x80u32) { out.append(cp as char); return }
        if(cp < 0x800u32) {
            var b : [3]u8 = [0u8,0u8,0u8]
            b[0] = (0xC0u32 | (cp >> 6u32)) as u8
            b[1] = (0x80u32 | (cp & 0x3Fu32)) as u8
            out.append_with_len(&raw mut b[0] as *char, 2u)
            return
        }
        if(cp < 0x10000u32) {
            var b : [4]u8 = [0u8,0u8,0u8,0u8]
            b[0] = (0xE0u32 | (cp >> 12u32)) as u8
            b[1] = (0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as u8
            b[2] = (0x80u32 | (cp & 0x3Fu32)) as u8
            out.append_with_len(&raw mut b[0] as *char, 3u)
            return
        }
        var b : [4]u8 = [0u8,0u8,0u8,0u8]
        b[0] = (0xF0u32 | (cp >> 18u32)) as u8
        b[1] = (0x80u32 | ((cp >> 12u32) & 0x3Fu32)) as u8
        b[2] = (0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as u8
        b[3] = (0x80u32 | (cp & 0x3Fu32)) as u8
        out.append_with_len(&raw mut b[0] as *char, 4u)
    }
}

func parse_font_names(font : *mut Font) {
    unsafe {
        var nt = find_table(font, 0x6E616D65u32) // 'name'
        if(nt is Result.Err) { return }
        var Ok(name_table) = nt else return
        var base = name_table.offset as size_t
        if(base + 6u > font.data.size()) { return }
        var count = read_u16_be(font.data.data(), base + 2u)
        var storage = read_u16_be(font.data.data(), base + 4u)
        // Deterministic name selection: prefer Windows English (platform 3,
        // langID 0x0409), then other Windows records, Unicode platform 0, and
        // finally Mac Roman platform 1. Legacy IDs 1/2 are preferred for the
        // family/style name (matching existing Linux font naming); typographic
        // IDs 16/17 are only used when the legacy record is absent.
        var fam_legacy = string()
        var fam_legacy_score : i32 = -1
        var fam_typo = string()
        var fam_typo_score : i32 = -1
        var sty_legacy = string()
        var sty_legacy_score : i32 = -1
        var sty_typo = string()
        var sty_typo_score : i32 = -1
        var i : u16 = 0
        while(i < count) {
            var rec = base + 6u + (i as size_t) * 12u
            if(rec + 12u > font.data.size()) { break }
            var platform = read_u16_be(font.data.data(), rec)
            var lang_id = read_u16_be(font.data.data(), rec + 4u)
            var name_id = read_u16_be(font.data.data(), rec + 6u)
            var length = read_u16_be(font.data.data(), rec + 8u)
            var off = read_u16_be(font.data.data(), rec + 10u)
            var wanted = name_id == 1u16 || name_id == 2u16 || name_id == 16u16 || name_id == 17u16
            if(wanted && (platform == 3u16 || platform == 0u16 || platform == 1u16)) {
                var score : i32 = 0
                if(platform == 3u16) {
                    score = 40
                    if(lang_id == 0x0409u16) { score = score + 30 }
                    else if(lang_id == 0x0000u16) { score = score + 20 }
                } else if(platform == 0u16) {
                    score = 30
                } else {
                    score = 20
                    if(lang_id == 0x0000u16) { score = score + 10 }
                }
                var at = base + storage + off as size_t
                if(at + length as size_t > font.data.size()) { i = i + 1u16; continue }
                var out = string()
                if(platform == 3u16) {
                    var j : size_t = 0u
                    while(j + 1u < length as size_t) {
                        append_name_char(&raw mut out, read_u16_be(font.data.data(), at + j) as u32)
                        j = j + 2u
                    }
                } else if(platform == 1u16) {
                    var j : size_t = 0u
                    while(j < length as size_t) {
                        var ch = font.data.data()[at + j] as u32
                        if(ch < 0x80u32) { append_name_char(&raw mut out, ch) }
                        j = j + 1u
                    }
                } else {
                    var j : size_t = 0u
                    while(j + 1u < length as size_t) {
                        append_name_char(&raw mut out, read_u16_be(font.data.data(), at + j) as u32)
                        j = j + 2u
                    }
                }
                if(out.size() > 0u) {
                    if(name_id == 16u16) {
                        if(score > fam_typo_score) { var old = std::replace<string>(&mut fam_typo, out); fam_typo_score = score }
                    } else if(name_id == 1u16) {
                        if(score > fam_legacy_score) { var old = std::replace<string>(&mut fam_legacy, out); fam_legacy_score = score }
                    } else if(name_id == 17u16) {
                        if(score > sty_typo_score) { var old = std::replace<string>(&mut sty_typo, out); sty_typo_score = score }
                    } else {
                        if(score > sty_legacy_score) { var old = std::replace<string>(&mut sty_legacy, out); sty_legacy_score = score }
                    }
                }
            }
            i = i + 1u16
        }
        if(fam_legacy.size() > 0u) {
            var old_family = std::replace<string>(&mut font.family_value, fam_legacy)
        } else if(fam_typo.size() > 0u) {
            var old_family = std::replace<string>(&mut font.family_value, fam_typo)
        }
        if(sty_legacy.size() > 0u) {
            var old_style = std::replace<string>(&mut font.style_value, sty_legacy)
        } else if(sty_typo.size() > 0u) {
            var old_style = std::replace<string>(&mut font.style_value, sty_typo)
        }
    }
}

func impl_font_units_per_em(font : *mut Font) : u16 {
        unsafe {
        return font.units_per_em

        }
    }

func impl_font_ascent(font : *mut Font) : i16 {
        unsafe {
        return font.ascent

        }
    }

func impl_font_descent(font : *mut Font) : i16 {
        unsafe {
        return font.descent

        }
    }

func impl_font_num_glyphs(font : *mut Font) : u16 {
        unsafe {
        return font.num_glyphs

        }
    }

func impl_font_line_height(font : *mut Font) : i32 {
        unsafe {
        return (font.ascent as i32) - (font.descent as i32)

        }
    }

// ---------------------------------------------------------------------------
// cmap: character to glyph index mapping
// ---------------------------------------------------------------------------

func cmap_lookup(font : *mut Font, codepoint : u32) : u16 {
        unsafe {
        var cmap_result = find_table(font, 0x636D6170u32) // 'cmap'
        if(cmap_result is Result.Err) { return 0 }
        var Ok(cmap) = cmap_result else unsafe { unreachable }
        var base = cmap.offset as size_t

        if(base + 4 > font.data.size()) { return 0 }
        var version = read_u16_be(font.data.data(), base)
        var num_subtables = read_u16_be(font.data.data(), base + 2)

        // Prefer a Unicode full-repertoire subtable (format 12), then Windows
        // Unicode BMP (format 4), then a platform-0 fallback. A format-12 table
        // can add non-BMP glyphs alongside a BMP format-4 table.
        var best_score : int = 0
        var best_offset : u32 = 0
        var i : u16 = 0
        while(i < num_subtables) {
            var sub_offset = base + 4 + (i as size_t) * 8
            if(sub_offset + 8 > font.data.size()) { break }
            var platform = read_u16_be(font.data.data(), sub_offset)
            var encoding = read_u16_be(font.data.data(), sub_offset + 2)
            var subtable_offset = read_u32_be(font.data.data(), sub_offset + 4)
            var candidate = base + (subtable_offset as size_t)
            if(candidate + 2u > font.data.size()) { i = i + 1u16; continue }
            var fmt = read_u16_be(font.data.data(), candidate)
            var score : int = 0
            if(platform == 3u16 && encoding == 10u16) { score = 60 }
            else if(platform == 0u16 && (encoding == 4u16 || encoding == 6u16)) { score = 50 }
            else if(platform == 3u16 && encoding == 1u16) { score = 40 }
            else if(platform == 0u16) { score = 30 }
            if(fmt == 12u16) { score = score + 5 }
            if(score > best_score) { best_score = score; best_offset = subtable_offset }
            i += 1u16
        }

        if(best_offset == 0) { return 0 }

        var st_base = base + (best_offset as size_t)
        if(st_base + 2 > font.data.size()) { return 0 }
        var format = read_u16_be(font.data.data(), st_base)

        if(format == 0) {
            // Byte encoding table
            if(st_base + 256 + 2 > font.data.size()) { return 0 }
            if(codepoint < 256) {
                return read_u16_be(font.data.data(), st_base + 6 + codepoint as size_t)
            }
            return 0
        } else if(format == 4) {
            // Segment mapping to delta values
            return cmap_format4_lookup(font, st_base, codepoint)
        } else if(format == 12) {
            return cmap_format12_lookup(font, st_base, codepoint)
        } else if(format == 6) {
            // Trimmed table mapping
            if(st_base + 6 > font.data.size()) { return 0 }
            var length = read_u16_be(font.data.data(), st_base + 2)
            var first_code = read_u16_be(font.data.data(), st_base + 6)
            var entry_count = read_u16_be(font.data.data(), st_base + 8)
            if(codepoint < first_code || codepoint >= first_code + entry_count) { return 0 }
            return read_u16_be(font.data.data(), st_base + 10 + ((codepoint - first_code as u32) as size_t) * 2)
        }

        return 0

        }
    }

func cmap_format12_lookup(font : *mut Font, base : size_t, codepoint : u32) : u16 {
    unsafe {
        if(base + 16u > font.data.size()) { return 0 }
        var n_groups = read_u32_be(font.data.data(), base + 12u)
        if(n_groups > 0x10000u32) { return 0 }
        var groups = base + 16u
        var lo : u32 = 0u32
        var hi : u32 = n_groups
        while(lo < hi) {
            var mid = lo + (hi - lo) / 2u32
            var rec = groups + (mid as size_t) * 12u
            if(rec + 12u > font.data.size()) { return 0 }
            var start = read_u32_be(font.data.data(), rec)
            var end = read_u32_be(font.data.data(), rec + 4u)
            if(codepoint < start) { hi = mid }
            else if(codepoint > end) { lo = mid + 1u32 }
            else {
                var glyph_base = read_u32_be(font.data.data(), rec + 8u)
                var gid = glyph_base + (codepoint - start)
                if(gid > 0xFFFFu32) { return 0 }
                return gid as u16
            }
        }
        return 0
    }
}

func cmap_format4_lookup(font : *mut Font, base : size_t, codepoint : u32) : u16 {
        unsafe {
        if(base + 8 > font.data.size()) { return 0 }
        var length = read_u16_be(font.data.data(), base + 2)
        var seg_count = read_u16_be(font.data.data(), base + 6) / 2

        var seg = seg_count as size_t
        var end_base = base + 14
        var start_base = base + 16 + seg * 2
        var delta_base = base + 16 + seg * 4
        var range_base = base + 16 + seg * 6
        var i : u16 = 0
        while(i < seg_count) {
            var end_offset = end_base + (i as size_t) * 2
            var start_offset = start_base + (i as size_t) * 2
            var id_delta_offset = delta_base + (i as size_t) * 2
            var id_range_offset = range_base + (i as size_t) * 2

            if(end_offset + 2 > font.data.size() || start_offset + 2 > font.data.size() ||
               id_delta_offset + 2 > font.data.size() || id_range_offset + 2 > font.data.size()) { break }

            var end_code = read_u16_be(font.data.data(), end_offset)
            var start_code = read_u16_be(font.data.data(), start_offset)
            var id_delta = read_i16_be(font.data.data(), id_delta_offset)
            var id_range_off = read_u16_be(font.data.data(), id_range_offset)

            if(codepoint >= start_code as u32 && codepoint <= end_code as u32) {
                if(id_range_off == 0) {
                    return ((codepoint as i32) + (id_delta as i32)) as u16
                } else {
                    var glyph_offset = id_range_offset + (id_range_off as size_t) + ((codepoint - start_code as u32) as size_t) * 2
                    if(glyph_offset + 2 > font.data.size()) { return 0 }
                    var glyph_id = read_u16_be(font.data.data(), glyph_offset)
                    if(glyph_id != 0) {
                        return ((glyph_id as i32 + id_delta) & 0xFFFF) as u16
                    }
                    return 0
                }
            }
            i += 1
        }
        return 0

        }
    }

// ---------------------------------------------------------------------------
// Glyph metrics from 'hmtx' table
// ---------------------------------------------------------------------------

func impl_font_get_glyph_metrics(font : *mut Font, glyph_id : u16) : std::Result<GlyphMetrics, FontError> {
        unsafe {
        var hmtx_result = find_table(font, 0x686D7478u32) // 'hmtx'
        if(hmtx_result is Result.Err) {
            return std.Result.Err(FontError.InvalidFormat(string("hmtx table not found")))
        }
        var Ok(hmtx) = hmtx_result else unsafe { unreachable }
        var base = hmtx.offset as size_t

        var num_lsb : u16 = 0
        var hhea_result = find_table(font, 0x68686561u32)
        if(hhea_result is Result.Ok) {
            var Ok(hhea) = hhea_result else unsafe { unreachable }
            if((hhea.offset as size_t) + 34 <= font.data.size()) {
                num_lsb = read_u16_be(font.data.data(), (hhea.offset as size_t) + 34)
            }
        }

        var metrics = GlyphMetrics{advance_width: 0, left_side_bearing: 0, xmin: 0, ymin: 0, xmax: 0, ymax: 0, width: 0, height: 0}

        if((glyph_id as u32) < num_lsb as u32) {
            // Long metrics entry
            var entry_offset = base + (glyph_id as size_t) * 4
            if(entry_offset + 4 <= font.data.size()) {
                metrics.advance_width = read_u16_be(font.data.data(), entry_offset) as i32
                metrics.left_side_bearing = read_i16_be(font.data.data(), entry_offset + 2)
            }
        } else if(num_lsb > 0) {
            // Use last long metric entry
            var last_offset = base + ((num_lsb as size_t) - 1) * 4
            if(last_offset + 4 <= font.data.size()) {
                metrics.advance_width = read_u16_be(font.data.data(), last_offset) as i32
            }
            // Short metrics entry (lsb only)
            var short_offset = base + (num_lsb as size_t) * 4 + ((glyph_id as size_t) - (num_lsb as size_t)) * 2
            if(short_offset + 2 <= font.data.size()) {
                metrics.left_side_bearing = read_i16_be(font.data.data(), short_offset)
            }
        }

        return std.Result.Ok(metrics)

        }
    }

// ---------------------------------------------------------------------------
// Glyph outline from 'glyf' table
// ---------------------------------------------------------------------------

func impl_font_parse_kern(font : *mut Font) {
    unsafe {
        var kr=find_table(font,0x6B65726Eu32)
        if(kr is Result.Err) { return }
        var Ok(table)=kr else return
        var base=table.offset as size_t
        if(base + 4u > font.data.size()) { return }
        var version=read_u16_be(font.data.data(),base)
        if(version != 0u16) { return }
        var nt=read_u16_be(font.data.data(),base+2u)
        var pos=base+4u
        var t:u16=0u16
        while(t<nt) {
            if(pos + 6u > font.data.size()) { return }
            var sub_version=read_u16_be(font.data.data(),pos)
            var length=read_u16_be(font.data.data(),pos+2u)
            var coverage=read_u16_be(font.data.data(),pos+4u)
            if(sub_version != 0u16) { return }
            if(length < 6u) { return }
            var next=pos + length as size_t
            if(next > font.data.size()) { return }
            if((coverage & 1u16) != 0u16 && ((coverage >> 8u16) & 0xFFu16) == 0u16) {
                if(pos + 14u > font.data.size()) { return }
                var n_pairs=read_u16_be(font.data.data(),pos+6u)
                var pp=pos+14u
                var i:u16=0u16
                while(i<n_pairs) {
                    if(pp + 6u > font.data.size()) { return }
                    var left=read_u16_be(font.data.data(),pp)
                    var right=read_u16_be(font.data.data(),pp+2u)
                    var value=read_i16_be(font.data.data(),pp+4u)
                    font.kern_pairs.push(KernPair { left:left, right:right, value:value })
                    pp=pp+6u; i=i+1u16
                }
            }
            pos=next; t=t+1u16
        }
    }
}

func glyph_outline_depth(font : *mut Font, glyph_id : u16, depth : u8) : std::Result<GlyphOutline, FontError> {
        unsafe {
        if(depth > 8u8) { return std.Result.Err<GlyphOutline,FontError>(FontError.UnsupportedFeature(string("composite depth exceeds 8"))) }
        var glyf_result = find_table(font, 0x676C7966u32)
        if(glyf_result is Result.Err) { return std.Result.Err<GlyphOutline,FontError>(FontError.UnsupportedFeature(string("glyf table not found"))) }
        var Ok(glyf) = glyf_result else return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("glyf table")))
        var base = glyf.offset as size_t
        var loca_result = find_table(font, 0x6C6F6361u32)
        if(loca_result is Result.Err) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("loca table not found"))) }
        var Ok(loca) = loca_result else return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("loca table")))
        var loca_base = loca.offset as size_t
        var is_short = true
        var head_result = find_table(font, 0x68656164u32)
        if(head_result is Result.Ok) {
            var Ok(head) = head_result else return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("head table")))
            if((head.offset as size_t) + 50u <= font.data.size()) {
                is_short = (read_i32_be(font.data.data(), (head.offset as size_t) + 50u) == 0)
            }
        }
        var glyph_offset : u32 = 0
        var glyph_end : u32 = 0
        if(is_short) {
            var loc = loca_base + (glyph_id as size_t) * 2u
            if(loc + 4u <= font.data.size()) {
                glyph_offset = (read_u16_be(font.data.data(), loc) as u32) * 2u
                glyph_end = (read_u16_be(font.data.data(), loc + 2u) as u32) * 2u
            }
        } else {
            var loc = loca_base + (glyph_id as size_t) * 4u
            if(loc + 8u <= font.data.size()) {
                glyph_offset = read_u32_be(font.data.data(), loc)
                glyph_end = read_u32_be(font.data.data(), loc + 4u)
            }
        }
        if(glyph_end <= glyph_offset) { return std.Result.Ok<GlyphOutline,FontError>(GlyphOutline.make()) }
        var glyf_offset = base + (glyph_offset as size_t)
        if(glyph_end > (font.data.size() - base) as u32) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("glyph end out of range"))) }
        if(glyf_offset + 10u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.GlyphNotFound(glyph_id as u32)) }
        var num_contours = read_i16_be(font.data.data(), glyf_offset)
        var outline = GlyphOutline.make()
        if(num_contours == 0) { return std.Result.Ok<GlyphOutline,FontError>(outline) }
        if(num_contours > 0) {
            var remaining = font.data.size() - (glyf_offset + 10u)
            if((num_contours as size_t) > remaining / 2u) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("contour table out of range"))) }
            var contour_end_offset = glyf_offset + 10u + (num_contours as size_t) * 2u
            if(contour_end_offset + 2u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("instructions offset out of range"))) }
            var instructions_offset = contour_end_offset + 2u
            var num_instructions = read_u16_be(font.data.data(), contour_end_offset)
            var points_offset = instructions_offset + (num_instructions as size_t)
            if(points_offset > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("instructions out of range"))) }
            var num_points : u16 = 0u16
            var ci : i16 = 0i16
            while(ci < num_contours) {
                var end = read_u16_be(font.data.data(), glyf_offset + 10u + (ci as size_t) * 2u)
                if(end >= num_points) { num_points = end + 1u16 }
                outline.contour_ends.push(end)
                ci += 1i16
            }
            var raw_flags = vector<u8>()
            var pos = points_offset
            while(raw_flags.size() < num_points as size_t && pos < font.data.size()) {
                var flag = font.data.data()[pos]; pos += 1u
                raw_flags.push(flag)
                if((flag & 0x08u8) != 0u8) {
                    if(pos >= font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("repeat flag out of range"))) }
                    var repeat = font.data.data()[pos] as size_t; pos += 1u
                    var r:size_t=0u
                    while(r<repeat && raw_flags.size()<num_points as size_t) { raw_flags.push(flag); r+=1u }
                }
            }
            if(raw_flags.size() != num_points as size_t) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("flag count mismatch"))) }
            var xs=vector<i32>(); var ys=vector<i32>()
            var x:i32=0i32
            var pi:size_t=0u
            while(pi<raw_flags.size()) {
                var flag=raw_flags.get_ptr(pi)[0]
                outline.flags.push(flag)
                if((flag & 0x02u8) != 0u8) {
                    if(pos >= font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("x short out of range"))) }
                    var dx=font.data.data()[pos] as i32; pos+=1u
                    if((flag & 0x10u8) == 0u8) { dx = 0i32 - dx }
                    x = x + dx
                } else if((flag & 0x10u8) == 0u8) {
                    if(pos + 2u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("x long out of range"))) }
                    x = x + read_i16_be(font.data.data(),pos) as i32; pos+=2u
                }
                xs.push(x)
                pi+=1u
            }
            var y:i32=0i32
            pi=0u
            while(pi<raw_flags.size()) {
                var flag=raw_flags.get_ptr(pi)[0]
                if((flag & 0x04u8) != 0u8) {
                    if(pos >= font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("y short out of range"))) }
                    var dy=font.data.data()[pos] as i32; pos+=1u
                    if((flag & 0x20u8) == 0u8) { dy = 0i32 - dy }
                    y = y + dy
                } else if((flag & 0x20u8) == 0u8) {
                    if(pos + 2u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("y long out of range"))) }
                    y = y + read_i16_be(font.data.data(),pos) as i32; pos+=2u
                }
                ys.push(y)
                outline.points.push(xs.get_ptr(pi)[0]); outline.points.push(ys.get_ptr(pi)[0])
                pi+=1u
            }
            return std.Result.Ok<GlyphOutline,FontError>(outline)
        }
        // Composite glyph.
        var pos = glyf_offset + 10u
        var more = true
        while(more) {
            if(pos + 4u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite header out of range"))) }
            var flags = read_u16_be(font.data.data(), pos); pos += 2u
            var comp_gid = read_u16_be(font.data.data(), pos); pos += 2u
            var arg1:i32=0i32; var arg2:i32=0i32
            if((flags & 1u16) != 0u16) {
                if(pos + 4u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite args out of range"))) }
                arg1=read_i16_be(font.data.data(),pos) as i32; arg2=read_i16_be(font.data.data(),pos+2u) as i32; pos+=4u
            } else {
                if(pos + 2u > font.data.size()) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite args out of range"))) }
                arg1=font.data.data()[pos] as i32; arg2=font.data.data()[pos+1u] as i32; pos+=2u
            }
            if((flags & 2u16) == 0u16) { return std.Result.Err<GlyphOutline,FontError>(FontError.UnsupportedFeature(string("composite point matching unsupported"))) }
            var dx:float=arg1 as float; var dy:float=arg2 as float
            var a:float=1.0f; var b:float=0.0f; var c:float=0.0f; var d:float=1.0f
            if((flags & 8u16) != 0u16) {
                if(pos+2u>font.data.size()){return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite scale out of range")))}
                a=(read_i16_be(font.data.data(),pos) as float)/16384.0f; d=a; pos+=2u
            } else if((flags & 0x40u16) != 0u16) {
                if(pos+4u>font.data.size()){return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite xy scale out of range")))}
                a=(read_i16_be(font.data.data(),pos) as float)/16384.0f
                d=(read_i16_be(font.data.data(),pos+2u) as float)/16384.0f; pos+=4u
            } else if((flags & 0x80u16) != 0u16) {
                if(pos+8u>font.data.size()){return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite 2x2 out of range")))}
                a=(read_i16_be(font.data.data(),pos) as float)/16384.0f
                b=(read_i16_be(font.data.data(),pos+2u) as float)/16384.0f
                c=(read_i16_be(font.data.data(),pos+4u) as float)/16384.0f
                d=(read_i16_be(font.data.data(),pos+6u) as float)/16384.0f; pos+=8u
            }
            var child=glyph_outline_depth(font,comp_gid,depth+1u8)
            if(child is Result.Err) { var Err(ce)=child else return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite child corrupt"))); return std.Result.Err<GlyphOutline,FontError>(ce) }
            var Ok(co)=child else return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite child")))
            if((outline.points.size()/2u) + (co.points.size()/2u) > 65535u) { return std.Result.Err<GlyphOutline,FontError>(FontError.InvalidFormat(string("composite point count overflow"))) }
            var offset=(outline.points.size()/2u) as u16
            var k:size_t=0u
            while(k<co.points.size()/2u) {
                var ox=co.points.get_ptr(k*2u)[0]; var oy=co.points.get_ptr(k*2u+1u)[0]
                var nx=(a*(ox as float)+c*(oy as float)+dx) as i32
                var ny=(b*(ox as float)+d*(oy as float)+dy) as i32
                outline.points.push(nx); outline.points.push(ny)
                if(k<co.flags.size()){outline.flags.push(co.flags.get_ptr(k)[0])}
                k=k+1u
            }
            var cei:size_t=0u
            while(cei<co.contour_ends.size()) { outline.contour_ends.push(co.contour_ends.get_ptr(cei)[0]+offset); cei+=1u }
            more = (flags & 0x20u16) != 0u16
        }
        return std.Result.Ok<GlyphOutline,FontError>(outline)
        }
}

func impl_font_get_glyph_outline(font : *mut Font, glyph_id : u16) : std::Result<GlyphOutline, FontError> {
    return glyph_outline_depth(font,glyph_id,0u8)
}

func impl_font_get_glyph(font : *mut Font, codepoint : u32) : std::Result<u16, FontError> {
    var glyph_id = cmap_lookup(font, codepoint)
    if(glyph_id == 0 && codepoint != 0) {
        return std.Result.Err(FontError.GlyphNotFound(codepoint))
    }
    return std.Result.Ok(glyph_id)
}

// ---------------------------------------------------------------------------
// Text measurement (simple, no shaping)
// ---------------------------------------------------------------------------

public struct TextMetrics {
    var width : i32
    var height : i32
    var ascent : i32
    var descent : i32
}

// Number of bytes in the UTF-8 sequence starting at `pos` (1..4). Invalid or
// truncated leads advance by one byte so measurement always makes progress.
func font_utf8_advance(data : *char, len : size_t, pos : size_t) : size_t {
        unsafe {
        var b0 = data[pos] as u8
        if(b0 < 0x80u8) { return 1 }
        if(b0 >= 0xC2u8 && b0 <= 0xDFu8) {
            if(pos + 1 < len) { return 2 }
            return 1
        }
        if(b0 >= 0xE0u8 && b0 <= 0xEFu8) {
            if(pos + 2 < len) { return 3 }
            return 1
        }
        if(b0 >= 0xF0u8 && b0 <= 0xF4u8) {
            if(pos + 3 < len) { return 4 }
            return 1
        }
        return 1

        }
    }

// Decode one UTF-8 code point at `pos`. Malformed, overlong, surrogate, and
// out-of-range sequences decode to U+FFFD while `font_utf8_advance` still
// consumes at least one byte.
func font_utf8_codepoint(data : *char, len : size_t, pos : size_t) : u32 {
        unsafe {
        var b0 = (data[pos] as u8) as u32
        if(b0 < 0x80u32) { return b0 }
        if(b0 < 0xC2u32 || b0 > 0xF4u32) { return 0xFFFDu32 }

        var need : size_t = 0
        var cp : u32 = 0
        if(b0 <= 0xDFu32) {
            need = 1
            cp = b0 & 0x1Fu32
        } else if(b0 <= 0xEFu32) {
            need = 2
            cp = b0 & 0x0Fu32
        } else {
            need = 3
            cp = b0 & 0x07u32
        }
        if(pos + need >= len) { return 0xFFFDu32 }

        var i : size_t = 1
        while(i <= need) {
            var b = (data[pos + i] as u8) as u32
            if(b < 0x80u32 || b > 0xBFu32) { return 0xFFFDu32 }
            cp = (cp << 6) | (b & 0x3Fu32)
            i += 1
        }

        // Reject overlong forms, UTF-16 surrogates, and values beyond U+10FFFF.
        if(need == 2 && cp < 0x800u32) { return 0xFFFDu32 }
        if(need == 3 && cp < 0x10000u32) { return 0xFFFDu32 }
        if(cp >= 0xD800u32 && cp <= 0xDFFFu32) { return 0xFFFDu32 }
        if(cp > 0x10FFFFu32) { return 0xFFFDu32 }
        return cp

        }
    }

func impl_font_measure_text(font : *mut Font, text : *char, text_len : size_t, font_size : float) : TextMetrics {
        unsafe {
        var scale = font_size / (font.units_per_em as float)
        var total_width : i32 = 0
        var max_height : i32 = 0

        var i : size_t = 0
        while(i < text_len) {
            // Decode a full UTF-8 code point; advancing by bytes here would
            // measure each continuation byte as a separate glyph.
            var cp = font_utf8_codepoint(text, text_len, i)
            var step = font_utf8_advance(text, text_len, i)
            var glyph_result = impl_font_get_glyph(font, cp)
            if(glyph_result is Result.Ok) {
                var Ok(glyph_id) = glyph_result else unsafe { unreachable }
                var metrics_result = impl_font_get_glyph_metrics(font, glyph_id)
                if(metrics_result is Result.Ok) {
                    var Ok(metrics) = metrics_result else unsafe { unreachable }
                    total_width += (metrics.advance_width as float * scale) as i32
                    var glyph_height = (metrics.ymax - metrics.ymin)
                    if(glyph_height > max_height) { max_height = glyph_height }
                }
            }
            i += step
        }

        return TextMetrics {
            width : total_width,
            height : (max_height as float * scale) as i32,
            ascent : (font.ascent as float * scale) as i32,
            descent : (-font.descent as float * scale) as i32
        }

        }
    }

// Raw byte/pointer entry points. Safe code uses `Font.from_path`/`Font.load`
// and the `Font` accessors; these take C strings and `*mut Font` handles.
public namespace raw {
public unsafe func font_load(path : *char) : std::Result<Font, FontError> {
    return impl_font_load(path)
}

public unsafe func font_units_per_em(font : *mut Font) : u16 {
    return impl_font_units_per_em(font)
}

public unsafe func font_ascent(font : *mut Font) : i16 {
    return impl_font_ascent(font)
}

public unsafe func font_descent(font : *mut Font) : i16 {
    return impl_font_descent(font)
}

public unsafe func font_num_glyphs(font : *mut Font) : u16 {
    return impl_font_num_glyphs(font)
}

public unsafe func font_line_height(font : *mut Font) : i32 {
    return impl_font_line_height(font)
}

public unsafe func font_get_glyph_metrics(font : *mut Font, glyph_id : u16) : std::Result<GlyphMetrics, FontError> {
    return impl_font_get_glyph_metrics(font, glyph_id)
}

public unsafe func font_get_glyph_outline(font : *mut Font, glyph_id : u16) : std::Result<GlyphOutline, FontError> {
    return impl_font_get_glyph_outline(font, glyph_id)
}

public unsafe func font_get_glyph(font : *mut Font, codepoint : u32) : std::Result<u16, FontError> {
    return impl_font_get_glyph(font, codepoint)
}

public unsafe func font_measure_text(font : *mut Font, text : *char, text_len : size_t, font_size : float) : TextMetrics {
    return impl_font_measure_text(font, text, text_len, font_size)
}
} // end namespace raw

} // end namespace font
