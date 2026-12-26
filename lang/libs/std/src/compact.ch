// Copyright (c) Chemical Language Foundation 2026.

public namespace std {

// ---------------------------------------------------------------------------
// A1.8 opt-in compact library types.
//
// `CompactVec<T>` and `VarString` are new, distinct owning types. They do not
// alias, wrap or change `std::vector<T>`, `std::string`, `std::str`,
// `std::string_view`, `std::span` or any enum/variant layout. All public
// methods are safe; raw allocation/copy/move internals live in audited
// `unsafe` blocks inside this file.
//
// Documented limits:
//  - CompactVec header is `{ *mut T data_ptr, u32 len, u32 cap }`
//    (16 bytes / align 8 on x86-64 LP64, vs vector's 24 bytes).
//    At most 0xFFFFFFFF elements can be stored (cap/len are u32).
//    Allocation uses malloc/realloc, so alignof(T) must not exceed the
//    allocator's max_align_t (same limitation as std::vector; over-aligned
//    element types are not supported). No per-element drop is skipped:
//    push/pop/set/remove/insert/clear/release/destructor drop exactly once.
//  - VarString header is `{ *mut char data_ptr, u32 len, u32 cap }`
//    (16 bytes / align 8 on x86-64 LP64, vs string's 32 bytes with 16 B SSO).
//    Capacity/byte length are capped at 0xFFFFFFFE so the trailing NUL
//    (allocated at data[cap]) and `+1` size arithmetic cannot overflow u32.
//    Bytes are always valid UTF-8; `try_*` forms reject invalid UTF-8 and
//    return false/Err without mutating the string, while panicking forms
//    abort deterministically. Embedded NUL bytes are preserved and length is
//    tracked explicitly (the trailing NUL is only a C-interop convenience).
// ---------------------------------------------------------------------------

// Bounds helpers keep panics in one audited place; they never construct
// pointers and are only called after integer index/size checks.
@retained
public func __compact_vec_bounds_check(index : size_t, size : size_t) {
    if(index >= size) {
        unsafe(panic("CompactVec index out of bounds"))
    }
}

@retained
public func __compact_vec_nonempty_check(size : size_t) {
    if(size == 0u) {
        unsafe(panic("CompactVec is empty"))
    }
}

// UTF-8 validator for VarString input. Rejects overlong encodings, UTF-16
// surrogates and code points above U+10FFFF. Reads at most `len` bytes and
// never dereferences a null pointer for a non-empty range.
internal func __compact_utf8_valid(data : *char, len : size_t) : bool {
    if(len == 0u) {
        return true
    }
    if(data == null) {
        return false
    }
    unsafe {
        var i : size_t = 0u
        while(i < len) {
            var c = data[i] as u8
            if(c <= 0x7Fu8) {
                i += 1u
                continue
            }
            var need : size_t = 0u
            var min_second : u8 = 0x80u8
            var max_second : u8 = 0xBFu8
            if(c >= 0xC2u8 && c <= 0xDFu8) {
                need = 1u
            } else if(c == 0xE0u8) {
                need = 2u
                min_second = 0xA0u8
            } else if(c == 0xEDu8) {
                need = 2u
                max_second = 0x9Fu8
            } else if(c >= 0xE1u8 && c <= 0xEEu8) {
                need = 2u
            } else if(c == 0xEFu8) {
                need = 2u
            } else if(c == 0xF0u8) {
                need = 3u
                min_second = 0x90u8
            } else if(c >= 0xF1u8 && c <= 0xF3u8) {
                need = 3u
            } else if(c == 0xF4u8) {
                need = 3u
                max_second = 0x8Fu8
            } else {
                return false
            }
            if(need >= len - i) {
                return false
            }
            var first = data[i + 1u] as u8
            if(first < min_second || first > max_second) {
                return false
            }
            var j : size_t = 2u
            while(j <= need) {
                var b = data[i + j] as u8
                if(b < 0x80u8 || b > 0xBFu8) {
                    return false
                }
                j += 1u
            }
            i += need + 1u
        }
        return true
    }
}

// ---------------------------------------------------------------------------
// CompactVec<T>: 16-byte growable vector header (pointer + u32 len/cap).
// ---------------------------------------------------------------------------

@direct_init
public struct CompactVec<T> {

    // Internal storage invariant: elements [0, data_size) are initialized and
    // owned by this vector; slots [data_size, data_cap) are raw storage.
    // data_ptr is non-null when data_cap > 0 or sizeof(T) == 0.
    internal var data_ptr : *mut T
    internal var data_size : u32
    internal var data_cap : u32

    @constructor
    func make() {
        var ptr : *mut T = null
        if(sizeof(T) == 0) {
            // Zero-sized elements still need a non-null aligned sentinel so
            // pointer arithmetic and the empty-element destructor are valid.
            ptr = unsafe(malloc(1)) as *mut T
            if(ptr == null) {
                unsafe(panic("CompactVec allocation failed"))
            }
        }
        return CompactVec<T> {
            data_ptr : ptr,
            data_size : 0u32,
            data_cap : 0u32
        }
    }

    public func new() : CompactVec<T> {
        return CompactVec<T>()
    }

    public func with_capacity(init_cap : size_t) : CompactVec<T> {
        return CompactVec<T>(init_cap)
    }

    public func try_with_capacity(init_cap : size_t) : std::Result<CompactVec<T>, std::alloc::AllocError> {
        var out = CompactVec<T>()
        if(!out.try_reserve(init_cap)) {
            return std::Result.Err<CompactVec<T>, std::alloc::AllocError>(std::alloc::AllocError.OutOfMemory())
        }
        return std::Result.Ok<CompactVec<T>, std::alloc::AllocError>(out)
    }

    @constructor
    func make_with_capacity(init_cap : size_t) {
        const max_u32 : size_t = 0xFFFFFFFFu32 as size_t
        if(init_cap > max_u32) {
            unsafe(panic("CompactVec capacity overflow"))
        }
        const elem_size = sizeof(T)
        if(elem_size == 0) {
            var zptr = unsafe(malloc(1)) as *mut T
            if(zptr == null) {
                unsafe(panic("CompactVec allocation failed"))
            }
            return CompactVec<T> {
                data_ptr : zptr,
                data_size : 0u32,
                data_cap : init_cap as u32
            }
        }
        if(init_cap > (((0 as size_t) - 1u) / elem_size)) {
            unsafe(panic("CompactVec capacity overflow"))
        }
        var ptr = unsafe(malloc(elem_size * init_cap)) as *mut T
        if(ptr == null && init_cap != 0u) {
            unsafe(panic("CompactVec allocation failed"))
        }
        return CompactVec<T> {
            data_ptr : ptr,
            data_size : 0u32,
            data_cap : init_cap as u32
        }
    }

    // Fallible capacity reservation. Leaves the vector unchanged on overflow
    // (over u32::MAX elements, or size arithmetic overflow) or allocation
    // failure.
    func try_reserve(&mut self, new_cap : size_t) : bool {
        if(new_cap <= (self.data_cap as size_t)) {
            return true
        }
        const max_u32 : size_t = 0xFFFFFFFFu32 as size_t
        if(new_cap > max_u32) {
            return false
        }
        const elem_size = sizeof(T)
        if(elem_size == 0) {
            if(self.data_ptr == null) {
                self.data_ptr = unsafe(malloc(1)) as *mut T
                if(self.data_ptr == null) {
                    return false
                }
            }
            self.data_cap = new_cap as u32
            return true
        }
        const max_elems = (((0 as size_t) - 1u) / elem_size)
        if(new_cap > max_elems) {
            return false
        }
        var new_data = unsafe(realloc(self.data_ptr as *mut void, elem_size * new_cap)) as *mut T
        if(new_data == null) {
            return false
        }
        self.data_ptr = new_data
        self.data_cap = new_cap as u32
        return true
    }

    public func reserve(&mut self, new_cap : size_t) {
        if(!self.try_reserve(new_cap)) {
            unsafe(panic("CompactVec reserve failed: capacity overflow or out of memory"))
        }
    }

    func try_ensure_capacity_for_one_more(&mut self) : bool {
        const max_u32 : size_t = 0xFFFFFFFFu32 as size_t
        const s = self.data_size as size_t
        if(s >= max_u32) {
            return false
        }
        if(self.data_cap == 0u32) {
            return self.try_reserve(2u)
        }
        if(s < (self.data_cap as size_t)) {
            return true
        }
        // Grow geometrically, clamping to u32::MAX without overflowing
        // size_t on 32-bit targets.
        var next : size_t = max_u32
        const cap = self.data_cap as size_t
        if(cap <= max_u32 / 2u) {
            next = cap * 2u
        }
        const needed = s + 1u
        if(next < needed) {
            next = needed
        }
        return self.try_reserve(next)
    }

    // Fallible append: on false the element has been dropped normally and the
    // vector is unchanged.
    public func try_push(&mut self, value : T) : bool {
        const s = self.data_size as size_t
        if(s >= (0xFFFFFFFFu32 as size_t)) {
            return false
        }
        if(s >= (self.data_cap as size_t)) {
            if(!self.try_ensure_capacity_for_one_more()) {
                return false
            }
        }
        unsafe {
            memcpy(&raw mut self.data_ptr[s], &raw value, sizeof(T))
        }
        intrinsics::forget(value)
        self.data_size = (s + 1u) as u32
        return true
    }

    public func push(&mut self, value : T) {
        if(!self.try_push(value)) {
            unsafe(panic("CompactVec push failed: capacity overflow or out of memory"))
        }
    }

    public func push_back(&mut self, value : T) {
        self.push(value)
    }

    public func pop(&mut self) : Option<T> {
        if(self.data_size == 0u32) {
            return Option.None<T>()
        }
        var out : T = unsafe(zeroed:unsafe<T>())
        unsafe {
            var idx = (self.data_size - 1u32) as size_t
            memcpy(&raw mut out, &raw mut self.data_ptr[idx], sizeof(T))
        }
        self.data_size = self.data_size - 1u32
        return Option.Some<T>(out)
    }

    public func pop_unchecked(&mut self) : T {
        __compact_vec_nonempty_check(self.data_size as size_t)
        var out : T = unsafe(zeroed:unsafe<T>())
        unsafe {
            var idx = (self.data_size - 1u32) as size_t
            memcpy(&raw mut out, &raw mut self.data_ptr[idx], sizeof(T))
        }
        self.data_size = self.data_size - 1u32
        return out
    }

    public func get(&self, index : size_t) : Option<&T> {
        if(index >= (self.data_size as size_t)) {
            return Option.None<&T>()
        }
        return Option.Some<&T>(unsafe(&self.data_ptr[index]))
    }

    public func get_copy(&self, index : size_t) : Option<T> where T : Copy {
        if(index >= (self.data_size as size_t)) {
            return Option.None<T>()
        }
        return Option.Some<T>(unsafe(self.data_ptr[index]))
    }

    // Direct-reference mutable accessor. `Option<&mut T>` from an imported
    // generic std method loses its mutable payload marker in current Chemical
    // (see A1.6/A1.7 notes); `compact_mut` keeps the receiver loan and mutability.
    public func get_mut(&mut self, index : size_t) : compact_mut<'self, T> {
        if(index >= (self.data_size as size_t)) {
            return compact_mut.Absent<'self, T>()
        }
        return compact_mut.Present<'self, T>(unsafe(&mut self.data_ptr[index]))
    }

    public func at(&self, index : size_t) : T where T : Copy {
        __compact_vec_bounds_check(index, self.data_size as size_t)
        return unsafe(self.data_ptr[index])
    }

    public func at_ref(&self, index : size_t) : &T {
        __compact_vec_bounds_check(index, self.data_size as size_t)
        return unsafe(&self.data_ptr[index])
    }

    public func at_mut(&mut self, index : size_t) : &mut T {
        __compact_vec_bounds_check(index, self.data_size as size_t)
        return unsafe(&mut self.data_ptr[index])
    }

    public func set(&mut self, index : size_t, value : T) {
        __compact_vec_bounds_check(index, self.data_size as size_t)
        unsafe {
            // Replace, don't overwrite: the old element owns its resources.
            destruct &raw mut self.data_ptr[index]
            self.data_ptr[index] = value
        }
    }

    public func try_set(&mut self, index : size_t, value : T) : bool {
        if(index >= (self.data_size as size_t)) {
            return false
        }
        self.set(index, value)
        return true
    }

    // Insert `value` before `index`; `index == size()` appends. Shifts owned
    // elements with memmove so each element keeps exactly one owner.
    public func insert(&mut self, index : size_t, value : T) {
        const s = self.data_size as size_t
        if(index > s) {
            unsafe(panic("CompactVec insert index out of bounds"))
        }
        if(s >= (0xFFFFFFFFu32 as size_t)) {
            unsafe(panic("CompactVec length overflow"))
        }
        if(s >= (self.data_cap as size_t)) {
            if(!self.try_ensure_capacity_for_one_more()) {
                unsafe(panic("CompactVec insert capacity overflow or out of memory"))
            }
        }
        unsafe {
            if(index < s) {
                memmove(
                    &raw mut self.data_ptr[index + 1u],
                    &raw mut self.data_ptr[index],
                    sizeof(T) * (s - index)
                )
            }
            memcpy(&raw mut self.data_ptr[index], &raw value, sizeof(T))
        }
        intrinsics::forget(value)
        self.data_size = (s + 1u) as u32
    }

    public func remove(&mut self, index : size_t) {
        const s = self.data_size as size_t
        __compact_vec_bounds_check(index, s)
        const last = s - 1u
        unsafe {
            destruct &raw mut self.data_ptr[index]
        }
        if(index == last) {
            self.data_size = last as u32
        } else {
            unsafe {
                memmove(
                    &raw mut self.data_ptr[index],
                    &raw mut self.data_ptr[index + 1u],
                    sizeof(T) * (last - index)
                )
            }
            self.data_size = last as u32
        }
    }

    public func erase(&mut self, index : size_t) {
        self.remove(index)
    }

    public func remove_last(&mut self) {
        __compact_vec_nonempty_check(self.data_size as size_t)
        const last = (self.data_size - 1u32) as size_t
        unsafe {
            destruct &raw mut self.data_ptr[last]
        }
        self.data_size = last as u32
    }

    public func pop_back(&mut self) {
        self.remove_last()
    }

    public func size(&self) : size_t {
        return self.data_size as size_t
    }

    public func len(&self) : size_t {
        return self.data_size as size_t
    }

    public func capacity(&self) : size_t {
        return self.data_cap as size_t
    }

    public func empty(&self) : bool {
        return self.data_size == 0u32
    }

    public func is_empty(&self) : bool {
        return self.data_size == 0u32
    }

    public func clear(&mut self) {
        unsafe {
            destruct[self.data_size as size_t] self.data_ptr
        }
        self.data_size = 0u32
    }

    // Free backing storage after dropping live elements; the vector returns
    // to a valid empty state and can be reused.
    public func release(&mut self) {
        if(self.data_ptr != null) {
            unsafe {
                destruct[self.data_size as size_t] self.data_ptr
                free(self.data_ptr as *mut void)
            }
            self.data_ptr = null
        }
        self.data_size = 0u32
        self.data_cap = 0u32
    }

    @delete
    func delete(&mut self) {
        self.release()
    }

    public func try_shrink_to_fit(&mut self) : bool {
        const s = self.data_size as size_t
        if((self.data_cap as size_t) <= s) {
            return true
        }
        const elem_size = sizeof(T)
        if(elem_size == 0) {
            self.data_cap = self.data_size
            return true
        }
        if(s == 0u) {
            if(self.data_ptr != null) {
                unsafe { free(self.data_ptr as *mut void) }
                self.data_ptr = null
            }
            self.data_cap = 0u32
            return true
        }
        var shrunk = unsafe(realloc(self.data_ptr as *mut void, elem_size * s)) as *mut T
        if(shrunk == null) {
            return false
        }
        self.data_ptr = shrunk
        self.data_cap = self.data_size
        return true
    }

    public func shrink_to_fit(&mut self) {
        if(!self.try_shrink_to_fit()) {
            unsafe(panic("CompactVec shrink_to_fit failed"))
        }
    }

    public func as_span(&self) : span<'self, T> {
        return unsafe(span<T>(self.data_ptr, self.data_size as size_t))
    }

    public func as_mut_span(&mut self) : mut_span<'self, T> {
        return unsafe(mut_span<T>(self.data_ptr, self.data_size as size_t))
    }

    public func to_view(&self) : span<'self, T> {
        return self.as_span()
    }

}

public variant compact_mut<'a, T> {
    Present(value : &'a mut T)
    Absent()

    public func is_present(&self) : bool [no_panic] {
        return self is compact_mut.Present
    }

    public func is_absent(&self) : bool [no_panic] {
        return self is compact_mut.Absent
    }
}

func <T : core::ops::Clone> __compact_vec_clone_value(value : *T) : T {
    var elem = zeroed:unsafe<T>()
    unsafe {
        memcpy(&raw mut elem, value as *void, sizeof(T))
    }
    var out = elem.clone()
    intrinsics::forget(elem)
    return out
}

impl<T : core::ops::Clone> core::ops::Clone for CompactVec<T> {
    public func clone(&self) : CompactVec<T> {
        var out = CompactVec<T>()
        out.reserve(self.data_size as size_t)
        for(var i : size_t = 0u; i < (self.data_size as size_t); i++) {
            var ptr = unsafe(&raw self.data_ptr[i]) as *T
            out.push(__compact_vec_clone_value(ptr))
        }
        return out
    }
}

unsafe impl<T> Send for CompactVec<T> where T: Send { }
unsafe impl<T> Sync for CompactVec<T> where T: Sync { }

// ---------------------------------------------------------------------------
// VarString: 16-byte UTF-8 string header (pointer + u32 len/cap).
// ---------------------------------------------------------------------------

public struct VarString {

    // Invariant: data_len bytes at data_ptr are valid UTF-8.
    // data_cap is the allocation's character capacity (data_cap + 1 bytes are
    // allocated when data_ptr != null, with data_ptr[data_len] == '\0').
    // data_ptr is null exactly when data_cap == 0 and data_len == 0.
    internal var data_ptr : *mut char
    internal var data_len : u32
    internal var data_cap : u32

    @constructor
    func make() {
        return VarString {
            data_ptr : null,
            data_len : 0u32,
            data_cap : 0u32
        }
    }

    public func new() : VarString {
        return VarString()
    }

    // Grow storage to at least min_cap characters (excluding the trailing NUL)
    // without changing data_len. Allocation failure/overflow leaves the old
    // buffer untouched.
    func try_ensure_capacity(&mut self, min_cap : size_t) : bool {
        if(min_cap <= (self.data_cap as size_t)) {
            return true
        }
        const max_cap : size_t = 0xFFFFFFFEu64 as size_t
        if(min_cap > max_cap) {
            return false
        }
        var new_cap = min_cap
        const old_cap = self.data_cap as size_t
        if(old_cap == 0u) {
            if(new_cap < 8u) {
                new_cap = 8u
            }
        } else {
            var doubled : size_t = max_cap
            if(old_cap <= max_cap / 2u) {
                doubled = old_cap * 2u
            }
            if(doubled > new_cap) {
                new_cap = doubled
            }
        }
        if(new_cap > max_cap) {
            new_cap = max_cap
        }
        // +1 for the trailing NUL; max_cap + 1 fits u32/size_t.
        const alloc_size = new_cap + 1u
        var grown : *mut char = null
        if(self.data_ptr == null) {
            grown = unsafe(malloc(alloc_size)) as *mut char
        } else {
            grown = unsafe(realloc(self.data_ptr as *mut void, alloc_size)) as *mut char
        }
        if(grown == null) {
            return false
        }
        self.data_ptr = grown
        self.data_cap = new_cap as u32
        unsafe {
            self.data_ptr[self.data_len as size_t] = '\0'
        }
        return true
    }

    // Validate and append raw bytes. On false the string is unchanged. Handles
    // a source view into this string's own storage by rebasing after growth.
    func try_append_checked(&mut self, source : *char, len : size_t) : bool {
        if(len == 0u) {
            return true
        }
        if(source == null) {
            return false
        }
        if(!__compact_utf8_valid(source, len)) {
            return false
        }
        const max_cap : size_t = 0xFFFFFFFEu64 as size_t
        const offset = self.data_len as size_t
        if(offset > max_cap || len > max_cap - offset) {
            return false
        }
        const new_len = offset + len
        const old_begin = self.data_ptr as ubigint
        const old_end = old_begin + (self.data_cap as ubigint) + 1u64
        const src_addr = source as ubigint
        var self_source = false
        var src_offset : size_t = 0u
        if(self.data_ptr != null && src_addr >= old_begin && src_addr < old_end) {
            self_source = true
            src_offset = (src_addr - old_begin) as size_t
        }
        if(!self.try_ensure_capacity(new_len)) {
            return false
        }
        var src = source
        if(self_source) {
            src = unsafe(self.data_ptr + src_offset)
        }
        unsafe {
            memmove(self.data_ptr + offset, src, len)
            self.data_ptr[new_len] = '\0'
        }
        self.data_len = new_len as u32
        return true
    }

    public func try_reserve(&mut self, new_cap : size_t) : bool {
        return self.try_ensure_capacity(new_cap)
    }

    public func reserve(&mut self, new_cap : size_t) {
        if(!self.try_reserve(new_cap)) {
            unsafe(panic("VarString reserve failed: capacity overflow or out of memory"))
        }
    }

    public func from_view(value : std::string_view) : VarString {
        if(!__compact_utf8_valid(value.data(), value.size())) {
            unsafe(panic("VarString invalid UTF-8"))
        }
        var out = VarString()
        if(!out.try_append_checked(value.data(), value.size())) {
            unsafe(panic("VarString allocation failed"))
        }
        return out
    }

    public func try_from_view(value : std::string_view) : std::Result<VarString, std::string_view> {
        if(!__compact_utf8_valid(value.data(), value.size())) {
            return std::Result.Err<VarString, std::string_view>(value)
        }
        var out = VarString()
        if(!out.try_append_checked(value.data(), value.size())) {
            return std::Result.Err<VarString, std::string_view>(std::string_view("VarString allocation failed"))
        }
        return std::Result.Ok<VarString, std::string_view>(out)
    }

    public func from_str(value : &std::str) : VarString {
        var out = VarString()
        if(!out.try_append_checked(value.data(), value.size())) {
            unsafe(panic("VarString allocation failed"))
        }
        return out
    }

    public func from_string(value : &std::string) : VarString {
        var out = VarString()
        if(!out.try_append_checked(value.data(), value.size())) {
            unsafe(panic("VarString invalid UTF-8 or allocation failed"))
        }
        return out
    }

    public func try_push_view(&mut self, value : std::string_view) : bool {
        return self.try_append_checked(value.data(), value.size())
    }

    public func push_view(&mut self, value : std::string_view) {
        if(!self.try_push_view(value)) {
            unsafe(panic("VarString append failed: invalid UTF-8, capacity overflow, or out of memory"))
        }
    }

    public func push_str(&mut self, value : std::string_view) {
        self.push_view(value)
    }

    public func append(&mut self, value : std::string_view) {
        self.push_view(value)
    }

    public func try_append(&mut self, value : std::string_view) : bool {
        return self.try_push_view(value)
    }

    // Append one byte only if it is valid standalone UTF-8 (ASCII 0x00..0x7F).
    // Multi-byte code points must use push_codepoint or a complete view.
    public func try_push_char(&mut self, value : char) : bool {
        var one : [1]char
        one[0] = value
        return self.try_append_checked(&raw mut one[0], 1u)
    }

    public func push_char(&mut self, value : char) {
        if(!self.try_push_char(value)) {
            unsafe(panic("VarString push_char requires an ASCII byte; use push_codepoint for non-ASCII"))
        }
    }

    public func append_char(&mut self, value : char) {
        self.push_char(value)
    }

    // Encode one Unicode scalar value as 1-4 UTF-8 bytes. Rejects surrogates
    // and values above U+10FFFF without mutating the string; returns false on
    // invalid scalar or allocation failure.
    public func try_push_codepoint(&mut self, cp : u32) : bool {
        if(cp > 0x10FFFFu32) {
            return false
        }
        if(cp >= 0xD800u32 && cp <= 0xDFFFu32) {
            return false
        }
        var bytes : [4]char
        var count : size_t = 0u
        if(cp <= 0x7Fu32) {
            bytes[0] = cp as char
            count = 1u
        } else if(cp <= 0x7FFu32) {
            bytes[0] = (0xC0u32 | (cp >> 6u32)) as char
            bytes[1] = (0x80u32 | (cp & 0x3Fu32)) as char
            count = 2u
        } else if(cp <= 0xFFFFu32) {
            bytes[0] = (0xE0u32 | (cp >> 12u32)) as char
            bytes[1] = (0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as char
            bytes[2] = (0x80u32 | (cp & 0x3Fu32)) as char
            count = 3u
        } else {
            bytes[0] = (0xF0u32 | (cp >> 18u32)) as char
            bytes[1] = (0x80u32 | ((cp >> 12u32) & 0x3Fu32)) as char
            bytes[2] = (0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as char
            bytes[3] = (0x80u32 | (cp & 0x3Fu32)) as char
            count = 4u
        }
        return self.try_append_checked(&raw mut bytes[0], count)
    }

    public func push_codepoint(&mut self, cp : u32) {
        if(!self.try_push_codepoint(cp)) {
            unsafe(panic("VarString push_codepoint invalid Unicode scalar or allocation failed"))
        }
    }

    public func append_codepoint(&mut self, cp : u32) {
        self.push_codepoint(cp)
    }

    public func size(&self) : size_t {
        return self.data_len as size_t
    }

    public func len(&self) : size_t {
        return self.data_len as size_t
    }

    public func byte_len(&self) : size_t {
        return self.data_len as size_t
    }

    public func capacity(&self) : size_t {
        return self.data_cap as size_t
    }

    public func empty(&self) : bool {
        return self.data_len == 0u32
    }

    public func is_empty(&self) : bool {
        return self.data_len == 0u32
    }

    public func data(&self) : *char {
        if(self.data_ptr == null) {
            return ""
        }
        return self.data_ptr
    }

    public func to_view(&self) : 'self std::string_view {
        return unsafe(std::string_view(self.data(), self.size()))
    }

    public func as_view(&self) : 'self std::string_view {
        return self.to_view()
    }

    public func as_bytes(&self) : span<'self, u8> {
        return self.to_view().as_bytes()
    }

    public func as_str(&self) : 'self std::str {
        return std::str.make_view(self.to_view())
    }

    public func get(&self, index : size_t) : std::Option<char> {
        if(index >= (self.data_len as size_t)) {
            return std::Option.None<char>()
        }
        return std::Option.Some<char>(unsafe(self.data_ptr[index]))
    }

    public func at(&self, index : size_t) : char {
        if(index >= (self.data_len as size_t)) {
            unsafe(panic("VarString index out of bounds"))
        }
        return unsafe(self.data_ptr[index])
    }

    public func equals(&self, other : &VarString) : bool {
        if(self.data_len != other.data_len) {
            return false
        }
        if(self.data_len == 0u32) {
            return true
        }
        return unsafe(memcmp(self.data(), other.data(), self.size())) == 0
    }

    public func equals_view(&self, other : &std::string_view) : bool {
        if(self.size() != other.size()) {
            return false
        }
        if(self.data_len == 0u32) {
            return true
        }
        return unsafe(memcmp(self.data(), other.data(), self.size())) == 0
    }

    public func starts_with(&self, prefix : &std::string_view) : bool {
        if(prefix.size() > self.size()) {
            return false
        }
        if(prefix.size() == 0u) {
            return true
        }
        return unsafe(memcmp(self.data(), prefix.data(), prefix.size())) == 0
    }

    public func to_string(&self) : std::string {
        return std::string(self.to_view())
    }

    public func clear(&mut self) {
        self.data_len = 0u32
        if(self.data_ptr != null) {
            unsafe {
                self.data_ptr[0] = '\0'
            }
        }
    }

    public func try_shrink_to_fit(&mut self) : bool {
        const s = self.data_len as size_t
        if((self.data_cap as size_t) <= s) {
            return true
        }
        if(s == 0u) {
            if(self.data_ptr != null) {
                unsafe { free(self.data_ptr as *mut void) }
                self.data_ptr = null
            }
            self.data_cap = 0u32
            return true
        }
        var shrunk = unsafe(realloc(self.data_ptr as *mut void, s + 1u)) as *mut char
        if(shrunk == null) {
            return false
        }
        self.data_ptr = shrunk
        self.data_cap = self.data_len
        return true
    }

    public func shrink_to_fit(&mut self) {
        if(!self.try_shrink_to_fit()) {
            unsafe(panic("VarString shrink_to_fit failed"))
        }
    }

    @delete
    func delete(&mut self) {
        if(self.data_ptr != null) {
            unsafe {
                free(self.data_ptr as *mut void)
            }
            self.data_ptr = null
        }
        self.data_len = 0u32
        self.data_cap = 0u32
    }

}

impl core::ops::Clone for VarString {
    public func clone(&self) : VarString {
        var out = VarString()
        if(!out.try_append_checked(self.data(), self.size())) {
            unsafe(panic("VarString clone allocation failed"))
        }
        return out
    }
}

// Owned byte storage: moving is safe and &self methods never mutate shared
// storage.
unsafe impl Send for VarString { }
unsafe impl Sync for VarString { }

} // namespace std
