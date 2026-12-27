// Goose workload `lru`: array-backed hash table + doubly linked LRU list.
using namespace std;
using std::string;

comptime const LRU_TABLE_SIZE : u32 = 4096u32

func lru_bucket(key : u32) : u32 {
    var prod = key * 2654435761u32
    return (prod >> 20u32) & 4095u32
}

public func main() : int {
    var args = environment::args()
    if(args is Result.Err) { return 2 }
    var Ok(argv) = args else return 2
    if(argv.size() < 2u) { return 2 }
    var Some(inarg) = argv.get(1u) else return 2
    var inpath = path::PathBuf.from(inarg.to_view())
    var rd = fs::read(&inpath.as_path())
    if(rd is Result.Err) { return 3 }
    var Ok(data) = rd else return 3
    if(data.size() < 8u) { return 5 }
    var capacity = read_u32_le(&data, 0u)
    var nitems = read_u32_le(&data, 4u)
    if(capacity == 0u32 || capacity > 1024u32) { return 5 }
    if(data.size() < 8u + (nitems as size_t) * 4u) { return 5 }
    var bucket_head = vector<i32>()
    var bi : u32 = 0u32
    while(bi < LRU_TABLE_SIZE) {
        bucket_head.push(-1i32)
        bi = bi + 1u32
    }
    var node_key = vector<u32>()
    var bucket_next = vector<i32>()
    var lru_prev = vector<i32>()
    var lru_next = vector<i32>()
    var head : i32 = -1i32
    var tail : i32 = -1i32
    var size : u32 = 0u32
    var hits : u64 = 0u64
    var misses : u64 = 0u64
    var evictions : u64 = 0u64
    var i : u32 = 0u32
    while(i < nitems) {
        var key = read_u32_le(&data, 8u + (i as size_t) * 4u)
        var bidx = lru_bucket(key)
        var slot : i32 = -1i32
        var s = bucket_head.at(bidx as size_t)
        while(s >= 0i32) {
            if(node_key.at(s as size_t) == key) {
                slot = s
                break
            }
            s = bucket_next.at(s as size_t)
        }
        if(slot >= 0i32) {
            hits = hits + 1u64
            var p = lru_prev.at(slot as size_t)
            var n = lru_next.at(slot as size_t)
            if(p >= 0i32) {
                lru_next.set(p as size_t, n)
            } else {
                head = n
            }
            if(n >= 0i32) {
                lru_prev.set(n as size_t, p)
            } else {
                tail = p
            }
            lru_prev.set(slot as size_t, -1i32)
            lru_next.set(slot as size_t, head)
            if(head >= 0i32) {
                lru_prev.set(head as size_t, slot)
            } else {
                tail = slot
            }
            head = slot
        } else {
            misses = misses + 1u64
            if(size < capacity) {
                slot = node_key.size() as i32
                node_key.push(key)
                bucket_next.push(bucket_head.at(bidx as size_t))
                bucket_head.set(bidx as size_t, slot)
                lru_prev.push(-1i32)
                lru_next.push(head)
                if(head >= 0i32) {
                    lru_prev.set(head as size_t, slot)
                } else {
                    tail = slot
                }
                head = slot
                size = size + 1u32
            } else {
                evictions = evictions + 1u64
                var oldslot = tail
                var oldkey = node_key.at(oldslot as size_t)
                var obidx = lru_bucket(oldkey)
                var bs = bucket_head.at(obidx as size_t)
                var prevb : i32 = -1i32
                while(bs >= 0i32) {
                    if(bs == oldslot) {
                        var nxt = bucket_next.at(bs as size_t)
                        if(prevb < 0i32) {
                            bucket_head.set(obidx as size_t, nxt)
                        } else {
                            bucket_next.set(prevb as size_t, nxt)
                        }
                        break
                    }
                    prevb = bs
                    bs = bucket_next.at(bs as size_t)
                }
                var tp = lru_prev.at(oldslot as size_t)
                tail = tp
                if(tp >= 0i32) {
                    lru_next.set(tp as size_t, -1i32)
                } else {
                    head = -1i32
                }
                node_key.set(oldslot as size_t, key)
                bucket_next.set(oldslot as size_t, bucket_head.at(bidx as size_t))
                bucket_head.set(bidx as size_t, oldslot)
                lru_prev.set(oldslot as size_t, -1i32)
                lru_next.set(oldslot as size_t, head)
                if(head >= 0i32) {
                    lru_prev.set(head as size_t, oldslot)
                } else {
                    tail = oldslot
                }
                head = oldslot
            }
        }
        i = i + 1u32
    }
    var sum_keys : u64 = 0u64
    var order_count : u64 = 0u64
    var h : u64 = FNV_OFFSET
    var cur = head
    while(cur >= 0i32) {
        var k = node_key.at(cur as size_t)
        sum_keys = sum_keys + (k as u64)
        order_count = order_count + 1u64
        h = fnv_u32(h, k)
        cur = lru_next.at(cur as size_t)
    }
    var out = string()
    out.append_view("lru capacity=")
    append_u64(&mut out, capacity as u64)
    out.append_view(" items=")
    append_u64(&mut out, nitems as u64)
    out.append_view(" hits=")
    append_u64(&mut out, hits)
    out.append_view(" misses=")
    append_u64(&mut out, misses)
    out.append_view(" evictions=")
    append_u64(&mut out, evictions)
    out.append_view(" cached=")
    append_u64(&mut out, order_count)
    out.append_view(" sum_keys=")
    append_u64(&mut out, sum_keys)
    out.append_view(" fnv=")
    append_hex16(&mut out, h)
    out.append('\n')
    return emit_output(&out)
}
