// P2.7b bounded LRU cache for rasterized alpha masks. Masks are alpha-only:
// color/tint and opacity are applied at blit time, so changing a stroke/fill
// color does not invalidate a cached mask.
using std::Option;
using std::vector;

public namespace ui_internal {

@direct_init
public struct MaskEntry {
    var key : u64
    var width : u32
    var height : u32
    var x : i32
    var y : i32
    var alpha : vector<u8>
    var age : u64
}

@direct_init
public struct MaskCacheStats {
    var entries : u32
    var bytes : size_t
    var hits : u64
    var misses : u64
    var evictions : u64
    var closed : bool
}

@direct_init
@no_drop
public struct MaskCache {
    var entries : vector<MaskEntry>
    var bytes : size_t
    var max_bytes : size_t
    var max_entries : u32
    var age : u64
    var hits : u64
    var misses : u64
    var evictions : u64
    var closed : bool

    public func new(max_bytes_ : size_t = 8388608u, max_entries_ : u32 = 8192u32) : MaskCache {
        return MaskCache { entries : vector<MaskEntry>(), bytes : 0u, max_bytes : max_bytes_,
            max_entries : max_entries_, age : 0u64, hits : 0u64, misses : 0u64,
            evictions : 0u64, closed : false }
    }

    public func stats(&self) : MaskCacheStats {
        return MaskCacheStats { entries : self.entries.size() as u32, bytes : self.bytes,
            hits : self.hits, misses : self.misses, evictions : self.evictions, closed : self.closed }
    }
    public func is_closed(&self) : bool { return self.closed }
    public func size(&self) : u32 { return self.entries.size() as u32 }
    public func byte_count(&self) : size_t { return self.bytes }

    public func get(&mut self, key : u64) : Option<size_t> {
        unsafe {
        if(self.closed) { self.misses = self.misses + 1u64; return Option.None<size_t>() }
        var i : size_t = 0u
        while(i < self.entries.size()) {
            var e = self.entries.get_ptr(i)
            if(e.key == key) {
                self.age = self.age + 1u64
                e.age = self.age
                self.hits = self.hits + 1u64
                return Option.Some<size_t>(i)
            }
            i = i + 1u
        }
        self.misses = self.misses + 1u64
        return Option.None<size_t>()
        }
    }
    public func entry_ptr(&self, index : size_t) : *MaskEntry {
        if(index >= self.entries.size()) { return null }
        return self.entries.get_ptr(index)
    }

    func evict_one(&mut self) {
        unsafe {
        if(self.entries.size() == 0u) { return }
        var victim : size_t = 0u
        var i : size_t = 1u
        while(i < self.entries.size()) {
            var a = self.entries.get_ptr(i)
            var b = self.entries.get_ptr(victim)
            if(a.age < b.age) { victim = i }
            i = i + 1u
        }
        var e = self.entries.get_ptr(victim)
        var n = e.alpha.size()
        if(n <= self.bytes) { self.bytes = self.bytes - n } else { self.bytes = 0u }
        self.entries.erase(victim)
        self.evictions = self.evictions + 1u64
        }
    }

    public func put(&mut self, key : u64, alpha : vector<u8>, width : u32, height : u32, x : i32, y : i32) : bool {
        if(self.closed || width == 0u32 || height == 0u32) { return false }
        // Check alpha.size() >= width*height without overflowing size_t on
        // 32-bit targets or with extreme forged dimensions.
        if((height as size_t) > 0u && alpha.size() / (height as size_t) < (width as size_t)) { return false }
        if(alpha.size() < (width as size_t) * (height as size_t)) { return false }
        var n = alpha.size()
        if(n > self.max_bytes || self.max_entries == 0u32) { return false }
        while(self.bytes + n > self.max_bytes || self.entries.size() + 1u > self.max_entries as size_t) {
            if(self.entries.size() == 0u) { return false }
            self.evict_one()
        }
        self.age = self.age + 1u64
        self.entries.push(MaskEntry { key : key, width : width, height : height, x : x, y : y, alpha : alpha, age : self.age })
        self.bytes = self.bytes + n
        return true
    }

    public func clear(&mut self) {
        unsafe {
        var i : size_t = 0u
        while(i < self.entries.size()) {
            var e = self.entries.get_ptr(i)
            e.alpha.release()
            i = i + 1u
        }
        self.entries.release()
        self.bytes = 0u
        }
    }
    public func close(&mut self) {
        self.closed = true
        self.clear()
    }
}

public func mask_mix(h : u64, v : u64) : u64 {
    return (h ^ v) * 1099511628211u64
}
public func mask_key(width : u32, height : u32, width_bits : u32, cap : u8, join : u8, kind : u64) : u64 {
    var h : u64 = 1469598103934665603u64
    h = mask_mix(h, width as u64)
    h = mask_mix(h, height as u64)
    h = mask_mix(h, width_bits as u64)
    h = mask_mix(h, cap as u64)
    h = mask_mix(h, join as u64)
    h = mask_mix(h, kind)
    return h
}
}
