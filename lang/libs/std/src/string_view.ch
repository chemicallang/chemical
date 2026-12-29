public namespace std {

    // TODO: remove retained, once we have runtime magic value support
    @retained
    public struct string_view {

        // The pointer/length pair is the string_view invariant.
        internal var _data : *char
        internal var _size : size_t
        // Zero-sized origin witness: keeps string_view borrow-carrying under origin-only syntax.
        internal var _borrow_marker : std::OriginBorrowMarker

        @implicit
        @constructor
        comptime func make(value : %literal_string) {
            return unsafe(constructor(value, intrinsics::size(value)))
        }

        @constructor
        func empty_make() {
            return string_view {
                _data : "",
                _size : 0,
                _borrow_marker : std::OriginBorrowMarker{}
            }
        }

        @constructor
        unsafe func constructor(value : *char, length : size_t) {
            return string_view {
                _data : value,
                _size : length,
                _borrow_marker : std::OriginBorrowMarker{}
            }
        }

        @constructor
        unsafe func ref_make(value : &char, length : size_t) {
            return string_view {
                _data : &raw value,
                _size : length,
                _borrow_marker : std::OriginBorrowMarker{}
            }
        }

        @constructor
        func make_view(str : &std::string) {
            return string_view {
                _data : str.data(),
                _size : str.size(),
                _borrow_marker : std::OriginBorrowMarker{}
            }
        }

        @constructor
        unsafe func make_no_len(value : *char) {
            return string_view {
                _data : value,
                _size : unsafe(strlen(value)),
                _borrow_marker : std::OriginBorrowMarker{}
            }
        }

        func data(&self) : *char {
            return _data;
        }

        func size(&self) : size_t {
            return _size;
        }

        /// A byte view of the same storage (`&[u8]`). `string_view` is not
        /// UTF-8 validated, so this is the canonical bridge to a byte API
        /// without an `unsafe` block.
        func as_bytes(&self) : span<u8> {
            return unsafe(span<u8>(_data as *u8, _size))
        }

        func empty(&self) : bool {
            return _size == 0;
        }

        func get(&self, index : size_t) : std::Option<char> { unsafe {
            if(index >= size()) {
                return std::Option.None<char>()
            }
            return std::Option.Some<char>(*(_data + index))
         }}

        func at(&self, index : size_t) : char { unsafe {
            if(index >= size()) {
                panic("string_view index out of bounds")
            }
            return *(_data + index)
         }}

        func subview(&self, start : size_t, end : size_t) : std::string_view {
            if(start > end || end > _size) {
                unsafe(panic("string_view subview out of bounds"))
            }
            return unsafe(std::string_view(_data + start, end - start))
        }

        func skip(&self, count : size_t) : std::string_view {
            if(count > _size) {
                unsafe(panic("string_view skip out of bounds"))
            }
            return unsafe(std::string_view(_data + count, _size - count))
        }

        func find_or_npos(&self, needle : &std::string_view) : size_t {
            return internal_view_find(self, needle)
        }

        func find_last_or_npos(&self, needle : &std::string_view) : size_t {
            return internal_view_find_last(self, needle)
        }

        func find(&self, needle : &std::string_view) : std::Option<size_t> {
            var pos = internal_view_find(self, needle)
            if(pos == NPOS) { return std::Option.None<size_t>() }
            return std::Option.Some<size_t>(pos)
        }

        func find_last(&self, needle : &std::string_view) : std::Option<size_t> {
            var pos = internal_view_find_last(self, needle)
            if(pos == NPOS) { return std::Option.None<size_t>() }
            return std::Option.Some<size_t>(pos)
        }

        func contains(&self, needle : &std::string_view) : bool {
            return find(needle) is std::Option.Some
        }

        func ends_with(&self, other : &std::string_view) : bool {
            // If other_data is longer than data, data cannot end with other_data.
            if (other.size() > size()) return false;
            return unsafe(memcmp(data() + size() - other.size(), other.data(), other.size())) == 0;
        }

        func starts_with(&self, other : &std::string_view) : bool {
            if (other.size() > size()) return false;
            return unsafe(memcmp(data(), other.data(), other.size())) == 0;
        }

        func trim(&self) : std::string_view {
            var s = 0u;
            while (s < _size && (at(s) == ' ' || at(s) == '\t' || at(s) == '\n' || at(s) == '\r')) s++;
            if (s == _size) return unsafe(std::string_view("", 0));
            var e = _size - 1;
            while (e > s && (at(e) == ' ' || at(e) == '\t' || at(e) == '\n' || at(e) == '\r')) e--;
            return subview(s, e + 1);
        }

        func to_i8(&self) : std::Result<i8, std::string_view> {
            switch(to_i64()) {
                Ok(v) => {
                    if(v < -128i64 || v > 127i64) return std::Result.Err(std::string_view("out of range"))
                    return std::Result.Ok(v as i8)
                }
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_i16(&self) : std::Result<i16, std::string_view> {
            switch(to_i64()) {
                Ok(v) => {
                    if(v < -32768i64 || v > 32767i64) return std::Result.Err(std::string_view("out of range"))
                    return std::Result.Ok(v as i16)
                }
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_i32(&self) : std::Result<i32, std::string_view> {
            switch(to_i64()) {
                Ok(v) => {
                    if(v < -2147483648i64 || v > 2147483647i64) return std::Result.Err(std::string_view("out of range"))
                    return std::Result.Ok(v as i32)
                }
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_i64(&self) : std::Result<i64, std::string_view> {
        unsafe {
                var i : size_t = 0
                while (i < _size && unsafe(isspace(_data[i]))) i++
                if (i == _size) return std::Result.Err(std::string_view("empty string"))
                var negative = false
                if (_data[i] == '-') {
                    negative = true
                    i++
                } else if (_data[i] == '+') {
                    i++
                }
                if (i == _size || !(unsafe(isdigit(_data[i])))) return std::Result.Err(std::string_view("invalid format"))
                var mag : u64 = 0
                var limit : u64 = 9223372036854775807u64
                if(negative) limit = 9223372036854775808u64
                while (i < _size && unsafe(isdigit(_data[i]))) {
                    var digit = (_data[i] - '0') as u64
                    if(mag > (limit - digit) / 10u64) {
                        return std::Result.Err(std::string_view("integer overflow"))
                    }
                    mag = mag * 10u64 + digit
                    i++
                }
                while (i < _size && unsafe(isspace(_data[i]))) i++
                if (i < _size) return std::Result.Err(std::string_view("trailing characters"))
                if(!negative) return std::Result.Ok(mag as i64)
                if(mag == 9223372036854775808u64) {
                    return std::Result.Ok(-9223372036854775807i64 - 1i64)
                }
                return std::Result.Ok(0i64 - (mag as i64))

        }
    }

        func to_u8(&self) : std::Result<u8, std::string_view> {
            switch(to_u64()) {
                Ok(v) => {
                    if(v > 255u64) return std::Result.Err(std::string_view("out of range"))
                    return std::Result.Ok(v as u8)
                }
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_u16(&self) : std::Result<u16, std::string_view> {
            switch(to_u64()) {
                Ok(v) => {
                    if(v > 65535u64) return std::Result.Err(std::string_view("out of range"))
                    return std::Result.Ok(v as u16)
                }
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_u32(&self) : std::Result<u32, std::string_view> {
            switch(to_u64()) {
                Ok(v) => {
                    if(v > 4294967295u64) return std::Result.Err(std::string_view("out of range"))
                    return std::Result.Ok(v as u32)
                }
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_u64(&self) : std::Result<u64, std::string_view> {
        unsafe {
                var i : size_t = 0
                while (i < _size && unsafe(isspace(_data[i]))) i++
                if (i == _size) return std::Result.Err(std::string_view("empty string"))
                if (_data[i] == '+') i++
                if (i == _size || !(unsafe(isdigit(_data[i])))) return std::Result.Err(std::string_view("invalid format"))
                var res : u64 = 0
                var limit : u64 = 18446744073709551615u64
                while (i < _size && unsafe(isdigit(_data[i]))) {
                    var digit = (_data[i] - '0') as u64
                    if(res > (limit - digit) / 10u64) {
                        return std::Result.Err(std::string_view("integer overflow"))
                    }
                    res = res * 10u64 + digit
                    i++
                }
                while (i < _size && unsafe(isspace(_data[i]))) i++
                if (i < _size) return std::Result.Err(std::string_view("trailing characters"))
                return std::Result.Ok(res)

        }
    }

        func to_int(&self) : std::Result<int, std::string_view> {
            switch(to_i32()) {
                Ok(v) => return std::Result.Ok(v as int)
                Err(e) => return std::Result.Err(e)
            }
        }
        func to_uint(&self) : std::Result<uint, std::string_view> {
            switch(to_u32()) {
                Ok(v) => return std::Result.Ok(v as uint)
                Err(e) => return std::Result.Err(e)
            }
        }

        func to_float(&self) : std::Result<float, std::string_view> {
            if (_size == 0) return std::Result.Err(std::string_view("empty string"))
            if (_size < 128) {
                var buf : [128]char
                unsafe {
                    memcpy(&raw mut buf[0], _data, _size)
                    buf[_size] = '\0'
                    var end : *mut char = null
                    var res = strtod(&mut buf[0] as *mut char, &raw mut end) as float
                    if (end == &raw buf[0] as *mut char) return std::Result.Err(std::string_view("invalid format"))
                    while (end != null && *end != '\0' && isspace(*end as int)) end++
                    if (end != null && *end != '\0') return std::Result.Err(std::string_view("trailing characters"))
                    return std::Result.Ok(res)
                }
            }
            var s = std::string(self)
            return s.to_float()
        }

        func to_double(&self) : std::Result<double, std::string_view> {
            if (_size == 0) return std::Result.Err(std::string_view("empty string"))
            if (_size < 128) {
                var buf : [128]char
                unsafe {
                    memcpy(&raw mut buf[0], _data, _size)
                    buf[_size] = '\0'
                    var end : *mut char = null
                    var res = strtod(&raw mut buf[0] as *mut char, &raw mut end)
                    if (end == &raw buf[0] as *mut char) return std::Result.Err(std::string_view("invalid format"))
                    while (end != null && *end != '\0' && isspace(*end as int)) end++
                    if (end != null && *end != '\0') return std::Result.Err(std::string_view("trailing characters"))
                    return std::Result.Ok(res)
                }
            }
            var s = std::string(self)
            return s.to_double()
        }

        // Returning views from a container hides the source loan: the vector
        // type has no lifetime that the borrow checker can tie to `self`.
        // Safe callers get owned copies; use `split_views` (unsafe) when the
        // caller can prove the source outlives every returned view.
        func split(&self, delim : char) : std::vector<std::string> {
            var res = std::vector<std::string>();
            var start = 0u;
            for (var i = 0u; i < _size; i++) {
                if (at(i) == delim) {
                    res.push(subview(start, i).to_string());
                    start = i + 1;
                }
            }
            if (start <= _size) {
                res.push(subview(start, _size).to_string());
            }
            return res;
        }

        unsafe func split_views(&self, delim : char) : std::vector<std::string_view> {
            var res = std::vector<std::string_view>();
            var start = 0u;
            for (var i = 0u; i < _size; i++) {
                if (at(i) == delim) {
                    res.push(subview(start, i));
                    start = i + 1;
                }
            }
            if (start <= _size) {
                res.push(subview(start, _size));
            }
            return res;
        }

        func to_string(&self) : std::string {
            return std::string::view_make(self);
        }

        // TODO: unstable, no interface involved, signature not stable
        // TODO: no verification of signature
        // TODO: hardcoded type StringStream, generic function support required
        func stream(&self, s : &mut StringStream, spec : u64) {
            unsafe { s.writeStr(_data, _size, spec) }
        }

    }

    impl Hashable for string_view {
        func hash(&self) : uint {
            return fnv1_hash_view(self) as uint
        }
    }

    impl Eq for string_view {
        // Compatibility alias used by owned-string call sites.
        func equals_view(&self, other : &std::string_view) : bool {
            return self.equals(other)
        }

        func equals_with_len(&self, data : *char, len : size_t) : bool {
            var other = unsafe(std::string_view(data, len))
            return self.equals(&other)
        }

        func equals(&self, other : &std::string_view) : bool {
            const self_size = _size;
            return self_size == other.size() && unsafe(strncmp(data(), other.data(), self_size)) == 0;
        }
    }


impl Copy for string_view {}
}