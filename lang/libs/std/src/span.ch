public namespace std {

@direct_init
public struct slice_pair<T> {
    public var first : span<T>
    public var second : span<T>
}

@direct_init
public struct mut_slice_pair<T> {
    public var first : mut_span<T>
    public var second : mut_span<T>
}

// Result of requesting two exclusive element references. This is a variant
// with direct reference payloads (rather than Option<pair<...>>) so the borrow
// checker maps both returned references back to the receiver loan; a nested
// generic payload loses that mapping and would let callers mutate the
// container while the references are still live.
public variant mut_pair<'a, T> {
    Present(first : &'a mut T, second : &'a mut T)
    Absent()

    func is_present(&self) : bool [no_panic] {
        return self is mut_pair.Present
    }

    func is_absent(&self) : bool [no_panic] {
        return self is mut_pair.Absent
    }
}

@direct_init
public struct span_windows<T> {
    internal var _source : span<T>
    internal var _width : size_t

    func size(&self) : size_t {
        if(_width == 0 || _width > _source.size()) return 0
        return _source.size() - _width + 1
    }

    func empty(&self) : bool {
        return size() == 0
    }

    func get(&self, index : size_t) : span<T> {
        if(index >= size()) unsafe(panic("span window index out of bounds"))
        return _source.subview(index, index + _width)
    }
}

@direct_init
public struct span_chunks<T> {
    internal var _source : span<T>
    internal var _width : size_t

    func size(&self) : size_t {
        if(_width == 0 || _source.size() == 0) return 0
        return (_source.size() + _width - 1) / _width
    }

    func empty(&self) : bool {
        return size() == 0
    }

    func get(&self, index : size_t) : span<T> {
        if(index >= size()) unsafe(panic("span chunk index out of bounds"))
        var start = index * _width
        var end = start + _width
        if(end > _source.size()) end = _source.size()
        return _source.subview(start, end)
    }
}

@direct_init
public struct span_split<T> {
    internal var _source : span<T>
    internal var _predicate : (value:&T)=>bool
    internal var _count : size_t

    func size(&self) : size_t {
        return _count
    }

    func empty(&self) : bool {
        return _count == 0
    }

    func get(&self, index : size_t) : span<T> where T: Copy {
        if(index >= _count) unsafe(panic("span split index out of bounds"))
        var start : size_t = 0
        var segment : size_t = 0
        var i : size_t = 0
        while(i < _source.size()) {
            // `as *T` pins the element type when this cursor is itself
            // instantiated from another generic (nested instantiation).
            var value = unsafe(*(_source.at(i) as *T))
            if(_predicate(&value)) {
                if(segment == index) {
                    return _source.subview(start, i)
                }
                segment += 1
                start = i + 1
            }
            i += 1
        }
        return _source.subview(start, _source.size())
    }
}

@direct_init
public struct span_delim_split<T> {
    internal var _source : span<T>
    internal var _delim : T
    internal var _count : size_t

    func size(&self) : size_t {
        return _count
    }

    func empty(&self) : bool {
        return _count == 0
    }

    func get(&self, index : size_t) : span<T> where T: Copy + core::ops::PartialEq {
        if(index >= _count) unsafe(panic("span split index out of bounds"))
        var start : size_t = 0
        var segment : size_t = 0
        var i : size_t = 0
        while(i < _source.size()) {
            var value = unsafe(*(_source.at(i) as *T))
            if(value == _delim) {
                if(segment == index) {
                    return _source.subview(start, i)
                }
                segment += 1
                start = i + 1
            }
            i += 1
        }
        return _source.subview(start, _source.size())
    }
}

public struct span<'a, T> {

    // The pointer/length pair is the span invariant; user code uses get/size.
    internal var _data : *T
    internal var _size : size_t

    @implicit
    @constructor
    @retained
    @expand
    comptime func make2(vec : %maybe_runtime<&'a vector<T>>) : span<'a, T> {
        return unsafe(constructor<T>(vec.data(), vec.size()))
    }

    @implicit
    @constructor
    @expand
    comptime func make2(array : []%maybe_runtime<T>) : span<'a, T> {
        return unsafe(constructor<T>(array, intrinsics::size(array)))
    }

    @constructor
    unsafe func constructor(array_ptr : *T, array_size : size_t) : span<'a, T> {
        return span<'a, T> {
            _data : array_ptr,
            _size : array_size
        }
    }

    @constructor
    func empty_make() : span<'a, T> {
        return span<'a, T> {
            _data : null,
            _size : 0
        }
    }

    func data(&self) : *T {
        return self._data;
    }

    func get(&self, loc : size_t) : Option<&T> {
        if(loc >= _size) { return Option.None<&T>() }
        return Option.Some<&T>(unsafe(&*(_data + loc)))
    }

    func at(&self, loc : size_t) : *T {
        if(loc >= _size) {
            unsafe(panic("span index out of bounds"))
        }
        return unsafe(_data + loc);
    }

    func at_ref(&self, loc : size_t) : &T {
        return unsafe(&*self.at(loc))
    }

    func size(&self) : size_t {
        return self._size;
    }

    func empty(&self) : bool {
        return _size == 0;
    }

    func subview(&self, start : size_t, end : size_t) : span<'self, T> {
        if(start > end || end > _size) {
            unsafe(panic("span subview out of bounds"))
        }
        var ptr : *T = null
        if(start < _size) {
            ptr = unsafe(_data + start)
        }
        return unsafe(span<T>(ptr, end - start))
    }

    func split_at(&self, at : size_t) : slice_pair<T> {
        if(at > _size) {
            unsafe(panic("span split_at out of bounds"))
        }
        var left_ptr : *T = null
        if(at != 0) {
            left_ptr = _data
        }
        var right_ptr : *T = null
        if(at < _size) {
            right_ptr = unsafe(_data + at)
        }
        return slice_pair<T> {
            first : unsafe(span<T>(left_ptr, at)),
            second : unsafe(span<T>(right_ptr, _size - at))
        }
    }

    func windows(&self, width : size_t) : span_windows<T> {
        return span_windows<T> {
            _source : unsafe(span<T>(_data, _size)),
            _width : width
        }
    }

    func chunks(&self, width : size_t) : span_chunks<T> {
        if(width == 0) unsafe(panic("span chunks width must be non-zero"))
        return span_chunks<T> {
            _source : unsafe(span<T>(_data, _size)),
            _width : width
        }
    }

    func split_by(&self, predicate : (value:&T)=>bool) : span_split<T> where T: Copy {
        var count : size_t = 1
        var i : size_t = 0
        while(i < _size) {
            var value = unsafe(*(at(i) as *T))
            if(predicate(&value)) count += 1
            i += 1
        }
        return span_split<T> {
            _source : unsafe(span<T>(_data, _size)),
            _predicate : predicate,
            _count : count
        }
    }

    func split(&self, delim : T) : span_delim_split<T> where T: Copy + core::ops::PartialEq {
        var count : size_t = 1
        var i : size_t = 0
        while(i < _size) {
            var value = unsafe(*(at(i) as *T))
            if(value == delim) count += 1
            i += 1
        }
        return span_delim_split<T> {
            _source : unsafe(span<T>(_data, _size)),
            _delim : delim,
            _count : count
        }
    }

    unsafe impl core::iterable::Linear<T> for span<T> {
        func data(&self) : *T {
            return _data;
        }
        func size(&self) : size_t {
            return _size
        }
    }

}

@direct_init
public struct mut_span_chunks<'a, 'b, T> {
    internal var _span : &'a mut mut_span<'b, T>
    internal var _width : size_t
    internal var _offset : size_t

    func size(&self) : size_t {
        const total = _span.size()
        if(_width == 0 || total == 0) return 0
        return (total - 1) / _width + 1
    }

    func empty(&self) : bool {
        return size() == 0
    }

    func has_next(&self) : bool {
        return _offset < _span.size()
    }

    func next(&mut self) : Option<mut_span<'self, T>> {
        const total = _span.size()
        if(_offset >= total) return Option.None<mut_span<'self, T>>()
        const start = _offset
        var end : size_t = total
        if(_width < total - start) {
            end = start + _width
        }
        _offset = end
        return Option.Some<mut_span<'self, T>>(_span.subview(start, end))
    }
}

impl<'a, T> Copy for span<'a, T> {}

impl<'a, T> core::ops::Index<size_t, T> for span<'a, T> {
    func index(&self, loc : size_t) : &T {
        return self.at_ref(loc)
    }
}

@direct_init
public struct mut_span<'a, T> {

    internal var _data : *mut T
    internal var _size : size_t

    @implicit
    @constructor
    @expand
    comptime func make2(vec : %maybe_runtime<&'a mut vector<T>>) : mut_span<'a, T> {
        return unsafe(constructor<T>(vec.mutable_data(), vec.size()))
    }

    @implicit
    @constructor
    @expand
    comptime func make2(array : &'a mut []%maybe_runtime<T>) : mut_span<'a, T> {
        return unsafe(constructor<T>(array as *mut T, intrinsics::size(array)))
    }

    @constructor
    unsafe func constructor(array_ptr : *mut T, array_size : size_t) : mut_span<'a, T> {
        return mut_span<'a, T> {
            _data : array_ptr,
            _size : array_size
        }
    }

    @constructor
    func empty_make() : span<'a, T> {
        return mut_span<'a, T> {
            _data : null,
            _size : 0
        }
    }

    func data(&self) : *mut T {
        return self._data;
    }

    func get(&self, loc : size_t) : Option<&T> {
        if(loc >= _size) { return Option.None<&T>() }
        return Option.Some<&T>(unsafe(&*(_data + loc)))
    }

    func get_mut(&mut self, loc : size_t) : Option<&mut T> {
        if(loc >= _size) { return Option.None<&mut T>() }
        return Option.Some<&mut T>(unsafe(&mut *(_data + loc)))
    }

    // Returns two exclusive references to distinct elements. The single
    // validation rejects equal indices and out-of-bounds indices, so the
    // returned references always point at different elements.
    func get_disjoint_mut(&mut self, i : size_t, j : size_t) : mut_pair<'self, T> {
        if(i == j || i >= _size || j >= _size) {
            return mut_pair.Absent<'self, T>()
        }
        return mut_pair.Present<'self, T>(
            unsafe(&mut *(_data + i)),
            unsafe(&mut *(_data + j))
        )
    }

    func at(&self, loc : size_t) : *mut T {
        if(loc >= _size) {
            unsafe(panic("mut_span index out of bounds"))
        }
        return unsafe(_data + loc);
    }

    func at_ref(&self, loc : size_t) : &T {
        return unsafe(&*self.at(loc))
    }

    func at_mut(&mut self, loc : size_t) : &mut T {
        return unsafe(&mut *self.at(loc))
    }

    func set(&mut self, loc : size_t, value : T) {
        if(loc >= _size) {
            unsafe(panic("mut_span index out of bounds"))
        }
        unsafe { _data[loc] = value; }
    }

    func size(&self) : size_t {
        return _size;
    }

    func empty(&self) : bool {
        return _size == 0;
    }

    func subview(&mut self, start : size_t, end : size_t) : mut_span<'self, T> {
        if(start > end || end > _size) {
            unsafe(panic("mut_span subview out of bounds"))
        }
        var ptr : *mut T = null
        if(start < _size) {
            ptr = unsafe(_data + start)
        }
        return unsafe(mut_span<T>(ptr, end - start))
    }

    func split_at(&mut self, at : size_t) : mut_slice_pair<T> {
        if(at > _size) {
            unsafe(panic("mut_span split_at out of bounds"))
        }
        var left_ptr : *mut T = null
        if(at != 0) {
            left_ptr = _data
        }
        var right_ptr : *mut T = null
        if(at < _size) {
            right_ptr = unsafe(_data + at)
        }
        return mut_slice_pair<T> {
            first : unsafe(mut_span<T>(left_ptr, at)),
            second : unsafe(mut_span<T>(right_ptr, _size - at))
        }
    }

    // Non-panicking split of the mutable view into two disjoint halves.
    func split_at_mut(&mut self, at : size_t) : Option<mut_slice_pair<T>> {
        if(at > _size) {
            return Option.None<mut_slice_pair<T>>()
        }
        var left_ptr : *mut T = null
        if(at != 0) {
            left_ptr = _data
        }
        var right_ptr : *mut T = null
        if(at < _size) {
            right_ptr = unsafe(_data + at)
        }
        var parts = mut_slice_pair<T> {
            first : unsafe(mut_span<T>(left_ptr, at)),
            second : unsafe(mut_span<T>(right_ptr, _size - at))
        }
        return Option.Some<mut_slice_pair<T>>(parts)
    }

    func chunks_mut(&mut self, width : size_t) : mut_span_chunks<'self, 'a, T> {
        if(width == 0) unsafe(panic("mut_span chunks width must be non-zero"))
        return mut_span_chunks<'self, 'a, T> {
            _span : self,
            _width : width,
            _offset : 0
        }
    }

    func windows(&self, width : size_t) : span_windows<T> {
        return as_span().windows(width)
    }

    func chunks(&self, width : size_t) : span_chunks<T> {
        return as_span().chunks(width)
    }

    func split_by(&self, predicate : (value:&T)=>bool) : span_split<T> where T: Copy {
        return as_span().split_by(predicate)
    }

    func split(&self, delim : T) : span_delim_split<T> where T: Copy + core::ops::PartialEq {
        return as_span().split(delim)
    }

    func as_span(&self) : span<'self, T> {
        return unsafe(span<T>(_data as *T, _size))
    }

    unsafe impl core::iterable::Linear<T> for mut_span<T> {
        func data(&self) : *T {
            return _data;
        }
        func size(&self) : size_t {
            return _size
        }
    }

}

impl<'a, T> core::ops::Index<size_t, T> for mut_span<'a, T> {
    func index(&self, loc : size_t) : &T {
        return self.at_ref(loc)
    }
}

impl<'a, T> core::ops::IndexMut<size_t, T> for mut_span<'a, T> {
    func index_mut(&mut self, loc : size_t) : &mut T {
        return self.at_mut(loc)
    }
}

}