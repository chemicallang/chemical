// A1.17 additive parallel-loop helper API (safe, no threads/runtime).
//
// `chunk(i, W)` and `chunk_count(W)` partition a mutable or read-only linear
// view into strictly disjoint fixed-width chunks. They are ordinary safe
// methods over existing `subview`/`size` APIs; the par/simd checker recognizes
// the `i < a.chunk_count(W)` / `a.chunk(i, W)` pattern and proves chunk
// disjointness statically. No existing std file is modified.

public namespace std {

func <T> (v : &vector<T>) chunk_count(width : size_t) : size_t {
    var n = v.size()
    if(width == 0 || n == 0) {
        return 0
    }
    return (n + width - 1) / width
}

func <'a, T> (v : &'a mut vector<T>) chunk(i : size_t, width : size_t) : mut_span<'a, T> {
    if(width == 0) {
        unsafe(panic("chunk width must be non-zero"))
    }
    var n = v.size()
    var start = i * width
    var end = start + width
    if(end > n) { end = n }
    if(start > n) { start = n; end = n }
    return v.subview(start, end)
}

func <T> (s : &mut_span<T>) chunk_count(width : size_t) : size_t {
    var n = s.size()
    if(width == 0 || n == 0) {
        return 0
    }
    return (n + width - 1) / width
}

func <'a, 'b, T> (s : &'a mut mut_span<'b, T>) chunk(i : size_t, width : size_t) : mut_span<'a, T> {
    if(width == 0) {
        unsafe(panic("chunk width must be non-zero"))
    }
    var n = s.size()
    var start = i * width
    var end = start + width
    if(end > n) { end = n }
    if(start > n) { start = n; end = n }
    return s.subview(start, end)
}

}
