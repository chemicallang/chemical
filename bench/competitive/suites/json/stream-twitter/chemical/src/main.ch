// JSON stream workload — safe-tier Chemical streaming parser (0 unsafe tokens).
// Pure-Chemical recursive-descent SAX-style scan over a std::string_view; no DOM
// tree is built. The deterministic event transcript framing and FNV-1a digest
// match scripts/oracle.py and the independent C reference driver.
using std::string;
using std::string_view;

comptime const FNV_OFFSET : u64 = 1469598103934665603u64
comptime const FNV_PRIME : u64 = 1099511628211u64

func append_u64(out : &mut string, value : u64) {
    if(value == 0u64) {
        out.append('0')
        return
    }
    var digits : [32]char
    var n : int = 0
    var x = value
    while(x > 0u64) {
        var d = (x % 10u64) as int
        digits[n] = (48 + d) as char
        n = n + 1
        x = x / 10u64
    }
    while(n > 0) {
        n = n - 1
        out.append(digits[n])
    }
}

func append_hex16(out : &mut string, value : u64) {
    var shift : int = 60
    while(shift >= 0) {
        var nib = ((value >> shift) & 15u64) as int
        var c : char
        if(nib < 10) {
            c = (48 + nib) as char
        } else {
            c = (97 + nib - 10) as char
        }
        out.append(c)
        shift = shift - 4
    }
}

func byte_of(c : char) : u8 {
    return ((c as u64) & 255u64) as u8
}

func is_ws(c : char) : bool {
    return c == ' ' || c == '\n' || c == '\r' || c == '\t'
}

func is_digit(c : char) : bool {
    return c >= '0' && c <= '9'
}

func is_hex(c : char) : bool {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

func hex_val(c : char) : u32 {
    if(c >= '0' && c <= '9') {
        return (c as u32) - 48u32
    }
    if(c >= 'a' && c <= 'f') {
        return (c as u32) - 87u32
    }
    return (c as u32) - 55u32
}

func append_utf8(out : &mut string, cp : u32) {
    if(cp <= 0x7Fu32) {
        out.append(cp as char)
    } else if(cp <= 0x7FFu32) {
        out.append((0xC0u32 | (cp >> 6u32)) as char)
        out.append((0x80u32 | (cp & 0x3Fu32)) as char)
    } else if(cp <= 0xFFFFu32) {
        out.append((0xE0u32 | (cp >> 12u32)) as char)
        out.append((0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as char)
        out.append((0x80u32 | (cp & 0x3Fu32)) as char)
    } else {
        out.append((0xF0u32 | (cp >> 18u32)) as char)
        out.append((0x80u32 | ((cp >> 12u32) & 0x3Fu32)) as char)
        out.append((0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as char)
        out.append((0x80u32 | (cp & 0x3Fu32)) as char)
    }
}

struct StreamParser {
    var pos : size_t
    var h : u64
    var nbytes : u64
    var events : u64
    var ok : bool

    func feed(&mut self, b : u8) {
        self.h = (self.h ^ (b as u64)) * FNV_PRIME
        self.nbytes = self.nbytes + 1u64
    }

    func feed_u64le(&mut self, v : u64) {
        var shift : int = 0
        while(shift < 64) {
            var b = ((v >> shift) & 255u64) as u8
            self.feed(b)
            shift = shift + 8
        }
    }

    func tag(&mut self, t : u8) {
        self.events = self.events + 1u64
        self.feed(t)
    }

    func payload_string(&mut self, t : u8, s : &string) {
        self.events = self.events + 1u64
        self.feed(t)
        self.feed_u64le(s.size() as u64)
        var i : size_t = 0
        while(i < s.size()) {
            self.feed(byte_of(s.at(i)))
            i = i + 1
        }
    }

    func payload_slice(&mut self, t : u8, text : &string_view, start : size_t, len : size_t) {
        self.events = self.events + 1u64
        self.feed(t)
        self.feed_u64le(len as u64)
        var i : size_t = 0
        while(i < len) {
            self.feed(byte_of(text.at(start + i)))
            i = i + 1
        }
    }

    func skip_ws(&mut self, text : &string_view) {
        while(self.pos < text.size() && is_ws(text.at(self.pos))) {
            self.pos = self.pos + 1
        }
    }

    func at_end(&self, text : &string_view) : bool {
        return self.pos >= text.size()
    }

    func parse_string(&mut self, text : &string_view) : bool {
        if(self.at_end(text) || text.at(self.pos) != '"') {
            self.ok = false
            return false
        }
        self.pos = self.pos + 1
        var out = string()
        while(!self.at_end(text)) {
            var c = text.at(self.pos)
            if(c == '"') {
                self.pos = self.pos + 1
                self.payload_string(('S' as u8), &out)
                return true
            }
            if(byte_of(c) < 0x20u8) {
                self.ok = false
                return false
            }
            if(c == '\\') {
                self.pos = self.pos + 1
                if(self.at_end(text)) {
                    self.ok = false
                    return false
                }
                var e = text.at(self.pos)
                self.pos = self.pos + 1
                if(e == '"') { out.append('"') }
                else if(e == '\\') { out.append('\\') }
                else if(e == '/') { out.append('/') }
                else if(e == 'b') { out.append('\b') }
                else if(e == 'f') { out.append('\f') }
                else if(e == 'n') { out.append('\n') }
                else if(e == 'r') { out.append('\r') }
                else if(e == 't') { out.append('\t') }
                else if(e == 'u') {
                    if(self.pos + 4 > text.size()) {
                        self.ok = false
                        return false
                    }
                    var code : u32 = 0u32
                    var k = 0
                    while(k < 4) {
                        var hc = text.at(self.pos + (k as size_t))
                        if(!is_hex(hc)) {
                            self.ok = false
                            return false
                        }
                        code = (code << 4u32) | hex_val(hc)
                        k = k + 1
                    }
                    self.pos = self.pos + 4
                    if(code >= 0xD800u32 && code <= 0xDBFFu32) {
                        if(self.pos + 6 > text.size() || text.at(self.pos) != '\\' || text.at(self.pos + 1) != 'u') {
                            self.ok = false
                            return false
                        }
                        self.pos = self.pos + 2
                        var lo : u32 = 0u32
                        k = 0
                        while(k < 4) {
                            var hc2 = text.at(self.pos + (k as size_t))
                            if(!is_hex(hc2)) {
                                self.ok = false
                                return false
                            }
                            lo = (lo << 4u32) | hex_val(hc2)
                            k = k + 1
                        }
                        self.pos = self.pos + 4
                        if(lo < 0xDC00u32 || lo > 0xDFFFu32) {
                            self.ok = false
                            return false
                        }
                        var full = 0x10000u32 + (((code - 0xD800u32) << 10u32) | (lo - 0xDC00u32))
                        append_utf8(&mut out, full)
                    } else {
                        append_utf8(&mut out, code)
                    }
                } else {
                    self.ok = false
                    return false
                }
            } else {
                out.append(c)
                self.pos = self.pos + 1
            }
        }
        self.ok = false
        return false
    }

    func parse_number(&mut self, text : &string_view) : bool {
        var start = self.pos
        if(!self.at_end(text) && text.at(self.pos) == '-') {
            self.pos = self.pos + 1
        }
        if(self.at_end(text)) {
            self.ok = false
            return false
        }
        if(text.at(self.pos) == '0') {
            self.pos = self.pos + 1
            if(!self.at_end(text) && is_digit(text.at(self.pos))) {
                self.ok = false
                return false
            }
        } else {
            if(!is_digit(text.at(self.pos))) {
                self.ok = false
                return false
            }
            while(!self.at_end(text) && is_digit(text.at(self.pos))) {
                self.pos = self.pos + 1
            }
        }
        if(!self.at_end(text) && text.at(self.pos) == '.') {
            self.pos = self.pos + 1
            if(self.at_end(text) || !is_digit(text.at(self.pos))) {
                self.ok = false
                return false
            }
            while(!self.at_end(text) && is_digit(text.at(self.pos))) {
                self.pos = self.pos + 1
            }
        }
        if(!self.at_end(text) && (text.at(self.pos) == 'e' || text.at(self.pos) == 'E')) {
            self.pos = self.pos + 1
            if(!self.at_end(text) && (text.at(self.pos) == '+' || text.at(self.pos) == '-')) {
                self.pos = self.pos + 1
            }
            if(self.at_end(text) || !is_digit(text.at(self.pos))) {
                self.ok = false
                return false
            }
            while(!self.at_end(text) && is_digit(text.at(self.pos))) {
                self.pos = self.pos + 1
            }
        }
        var nlen = self.pos - start
        self.payload_slice(('D' as u8), text, start, nlen)
        return true
    }

    func expect_literal(&mut self, text : &string_view, word : string_view, tag_byte : u8) : bool {
        if(self.pos + word.size() > text.size()) {
            self.ok = false
            return false
        }
        var i : size_t = 0
        while(i < word.size()) {
            if(text.at(self.pos + i) != word.at(i)) {
                self.ok = false
                return false
            }
            i = i + 1
        }
        self.pos = self.pos + word.size()
        self.tag(tag_byte)
        return true
    }

    func parse_value(&mut self, text : &string_view, depth : int) : bool {
        if(depth > 256) {
            self.ok = false
            return false
        }
        self.skip_ws(text)
        if(self.at_end(text)) {
            self.ok = false
            return false
        }
        var c = text.at(self.pos)
        if(c == '{') { return self.parse_object(text, depth) }
        if(c == '[') { return self.parse_array(text, depth) }
        if(c == '"') { return self.parse_string(text) }
        if(c == 't') { return self.expect_literal(text, string_view("true"), ('T' as u8)) }
        if(c == 'f') { return self.expect_literal(text, string_view("false"), ('F' as u8)) }
        if(c == 'n') { return self.expect_literal(text, string_view("null"), ('N' as u8)) }
        if(c == '-' || is_digit(c)) { return self.parse_number(text) }
        self.ok = false
        return false
    }

    func parse_object(&mut self, text : &string_view, depth : int) : bool {
        self.pos = self.pos + 1
        self.tag(('{' as u8))
        self.skip_ws(text)
        if(!self.at_end(text) && text.at(self.pos) == '}') {
            self.pos = self.pos + 1
            self.tag(('}' as u8))
            return true
        }
        while(true) {
            self.skip_ws(text)
            if(self.at_end(text) || text.at(self.pos) != '"') {
                self.ok = false
                return false
            }
            if(!self.parse_string_key(text)) { return false }
            self.skip_ws(text)
            if(self.at_end(text) || text.at(self.pos) != ':') {
                self.ok = false
                return false
            }
            self.pos = self.pos + 1
            if(!self.parse_value(text, depth + 1)) { return false }
            self.skip_ws(text)
            if(self.at_end(text)) {
                self.ok = false
                return false
            }
            if(text.at(self.pos) == ',') {
                self.pos = self.pos + 1
                continue
            }
            if(text.at(self.pos) == '}') {
                self.pos = self.pos + 1
                self.tag(('}' as u8))
                return true
            }
            self.ok = false
            return false
        }
        return false
    }

    func parse_string_key(&mut self, text : &string_view) : bool {
        if(self.at_end(text) || text.at(self.pos) != '"') {
            self.ok = false
            return false
        }
        self.pos = self.pos + 1
        var out = string()
        while(!self.at_end(text)) {
            var c = text.at(self.pos)
            if(c == '"') {
                self.pos = self.pos + 1
                self.payload_string(('K' as u8), &out)
                return true
            }
            if(byte_of(c) < 0x20u8) {
                self.ok = false
                return false
            }
            if(c == '\\') {
                self.pos = self.pos + 1
                if(self.at_end(text)) {
                    self.ok = false
                    return false
                }
                var e = text.at(self.pos)
                self.pos = self.pos + 1
                if(e == '"') { out.append('"') }
                else if(e == '\\') { out.append('\\') }
                else if(e == '/') { out.append('/') }
                else if(e == 'b') { out.append('\b') }
                else if(e == 'f') { out.append('\f') }
                else if(e == 'n') { out.append('\n') }
                else if(e == 'r') { out.append('\r') }
                else if(e == 't') { out.append('\t') }
                else if(e == 'u') {
                    if(self.pos + 4 > text.size()) {
                        self.ok = false
                        return false
                    }
                    var code : u32 = 0u32
                    var k = 0
                    while(k < 4) {
                        var hc = text.at(self.pos + (k as size_t))
                        if(!is_hex(hc)) {
                            self.ok = false
                            return false
                        }
                        code = (code << 4u32) | hex_val(hc)
                        k = k + 1
                    }
                    self.pos = self.pos + 4
                    if(code >= 0xD800u32 && code <= 0xDBFFu32) {
                        if(self.pos + 6 > text.size() || text.at(self.pos) != '\\' || text.at(self.pos + 1) != 'u') {
                            self.ok = false
                            return false
                        }
                        self.pos = self.pos + 2
                        var lo : u32 = 0u32
                        k = 0
                        while(k < 4) {
                            var hc2 = text.at(self.pos + (k as size_t))
                            if(!is_hex(hc2)) {
                                self.ok = false
                                return false
                            }
                            lo = (lo << 4u32) | hex_val(hc2)
                            k = k + 1
                        }
                        self.pos = self.pos + 4
                        if(lo < 0xDC00u32 || lo > 0xDFFFu32) {
                            self.ok = false
                            return false
                        }
                        var full = 0x10000u32 + (((code - 0xD800u32) << 10u32) | (lo - 0xDC00u32))
                        append_utf8(&mut out, full)
                    } else {
                        append_utf8(&mut out, code)
                    }
                } else {
                    self.ok = false
                    return false
                }
            } else {
                out.append(c)
                self.pos = self.pos + 1
            }
        }
        self.ok = false
        return false
    }

    func parse_array(&mut self, text : &string_view, depth : int) : bool {
        self.pos = self.pos + 1
        self.tag(('[' as u8))
        self.skip_ws(text)
        if(!self.at_end(text) && text.at(self.pos) == ']') {
            self.pos = self.pos + 1
            self.tag((']' as u8))
            return true
        }
        while(true) {
            if(!self.parse_value(text, depth + 1)) { return false }
            self.skip_ws(text)
            if(self.at_end(text)) {
                self.ok = false
                return false
            }
            if(text.at(self.pos) == ',') {
                self.pos = self.pos + 1
                continue
            }
            if(text.at(self.pos) == ']') {
                self.pos = self.pos + 1
                self.tag((']' as u8))
                return true
            }
            self.ok = false
            return false
        }
        return false
    }
}

public func main() : int {
    var text = string(intrinsics::embed_file("fixture.json"))
    var view = text.to_view()
    var parser = StreamParser {
        pos : 0u,
        h : FNV_OFFSET,
        nbytes : 0u64,
        events : 0u64,
        ok : true,
    }
    var ok = parser.parse_value(&view, 0)
    if(ok) {
        parser.skip_ws(&view)
        if(parser.pos != view.size()) { ok = false }
    }
    if(!ok || !parser.ok) {
        return 1
    }
    var out = string()
    out.append_view("stream events=")
    append_u64(&mut out, parser.events)
    out.append_view(" bytes=")
    append_u64(&mut out, parser.nbytes)
    out.append_view(" fnv=")
    append_hex16(&mut out, parser.h)
    out.append('\n')
    var w = write_stdout(&out)
    if(w is std::Result.Err) {
        return 2
    }
    return 0
}
