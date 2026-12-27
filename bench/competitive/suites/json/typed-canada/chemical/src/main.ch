// JSON typed workload — safe-tier Chemical DOM parse + typed extraction.
// 0 unsafe tokens in benchmark source. Corpus kind is read from the fixture's
// top-level "kind" field; extraction uses typed locals/accumulators + safe
// string_view/JsonValue APIs. The fixed-point number parser keeps parity exact
// across Chemical, Python and the C reference without floating-point rounding.
using std::string;
using std::string_view;
using std::Option;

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

func append_i64(out : &mut string, value : i64) {
    if(value < 0i64) {
        out.append('-')
        var mag : u64 = 0u64 - (value as u64)
        append_u64(out, mag)
    } else {
        append_u64(out, value as u64)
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

struct Hasher {
    var h : u64

    func feed_byte(&mut self, b : u8) {
        self.h = (self.h ^ (b as u64)) * FNV_PRIME
    }

    func feed_view(&mut self, view : &string_view) {
        var i : size_t = 0
        while(i < view.size()) {
            self.feed_byte(byte_of(view.at(i)))
            i = i + 1
        }
    }

    func feed_sep(&mut self) {
        self.feed_byte(0u8)
    }
}

func field(obj : &JsonValue, key : &string_view) : Option<&JsonValue> {
    if(obj is JsonValue.Object) {
        var Object(map) = obj else return Option.None<&JsonValue>()
        var k = string(key)
        return map.get(&k)
    }
    return Option.None<&JsonValue>()
}

func parse_scaled100(token : &string_view) : i64 {
    var i : size_t = 0
    var neg = false
    var s = token
    if(i < s.size() && s.at(i) == '-') {
        neg = true
        i = i + 1
    } else if(i < s.size() && s.at(i) == '+') {
        i = i + 1
    }
    var whole : i64 = 0
    var digits = 0
    while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
        whole = whole * 10i64 + ((s.at(i) as i64) - 48i64)
        digits = digits + 1
        i = i + 1
    }
    var frac : i64 = 0
    var frac_digits = 0
    if(i < s.size() && s.at(i) == '.') {
        i = i + 1
        while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
            var d = (s.at(i) as i64) - 48i64
            if(frac_digits == 0) {
                frac = d * 10i64
            } else if(frac_digits == 1) {
                frac = frac + d
            } else if(d != 0) {
                return 0
            }
            frac_digits = frac_digits + 1
            i = i + 1
        }
    }
    if(digits == 0) {
        return 0
    }
    var val = whole * 100i64 + frac
    if(neg) {
        return -val
    }
    return val
}

func parse_i64_raw(token : &string_view) : i64 {
    var i : size_t = 0
    var neg = false
    var s = token
    if(i < s.size() && s.at(i) == '-') {
        neg = true
        i = i + 1
    } else if(i < s.size() && s.at(i) == '+') {
        i = i + 1
    }
    var val : i64 = 0i64
    var digits = 0
    while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
        val = val * 10i64 + ((s.at(i) as i64) - 48i64)
        digits = digits + 1
        i = i + 1
    }
    if(digits == 0 || i != s.size()) {
        return 0i64
    }
    if(neg) {
        return -val
    }
    return val
}

func value_i64(v : &JsonValue) : i64 {
    if(v is JsonValue.Number) {
        var Number(s) = v else return 0
        var view = s.to_view()
        return parse_i64_raw(&view)
    }
    return 0
}

func value_scaled100(v : &JsonValue) : i64 {
    if(v is JsonValue.Number) {
        var Number(s) = v else return 0
        var view = s.to_view()
        return parse_scaled100(&view)
    }
    return 0
}

func field_i64(obj : &JsonValue, key : &string_view) : i64 {
    var f = field(obj, key)
    if(f is Option.Some) {
        var Some(v) = f else return 0
        return value_i64(v)
    }
    return 0
}

func field_scaled100(obj : &JsonValue, key : &string_view) : i64 {
    var f = field(obj, key)
    if(f is Option.Some) {
        var Some(v) = f else return 0
        return value_scaled100(v)
    }
    return 0
}

func hash_field_string(obj : &JsonValue, key : &string_view, hs : &mut Hasher) : u64 {
    var f = field(obj, key)
    if(f is Option.Some) {
        var Some(v) = f else return 0u64
        if(v is JsonValue.String) {
            var String(s) = v else return 0u64
            var view = s.to_view()
            hs.feed_view(&view)
            hs.feed_sep()
            return view.size() as u64
        }
    }
    return 0u64
}

func hash_scalar_string(v : &JsonValue, hs : &mut Hasher) : u64 {
    if(v is JsonValue.String) {
        var String(s) = v else return 0u64
        var view = s.to_view()
        hs.feed_view(&view)
        hs.feed_sep()
        return view.size() as u64
    }
    return 0u64
}

struct CanadaAcc {
    var hs : Hasher
    var features : i64
    var id_sum : i64
    var pairs : i64
    var sum_x100 : i64
    var sum_y100 : i64
    var name_bytes : u64
    var region_bytes : u64
}

func walk_coords(v : &JsonValue, acc : &mut CanadaAcc) {
    if(v is JsonValue.Array) {
        var Array(arr) = v else return
        if(arr.size() == 2) {
            var f0 = arr.get(0)
            var f1 = arr.get(1)
            var is_pair = false
            if(f0 is Option.Some && f1 is Option.Some) {
                var Some(a) = f0 else return
                var Some(b) = f1 else return
                if(a is JsonValue.Number && b is JsonValue.Number) {
                    is_pair = true
                    acc.pairs = acc.pairs + 1i64
                    acc.sum_x100 = acc.sum_x100 + value_scaled100(a)
                    acc.sum_y100 = acc.sum_y100 + value_scaled100(b)
                }
            }
            if(is_pair) {
                return
            }
        }
        var i : size_t = 0
        while(i < arr.size()) {
            var item = arr.get(i)
            if(item is Option.Some) {
                var Some(child) = item else return
                walk_coords(child, acc)
            }
            i = i + 1
        }
    }
}

func run_canada(root : &JsonValue) : int {
    var acc = CanadaAcc {
        hs : Hasher { h : FNV_OFFSET },
        features : 0i64,
        id_sum : 0i64,
        pairs : 0i64,
        sum_x100 : 0i64,
        sum_y100 : 0i64,
        name_bytes : 0u64,
        region_bytes : 0u64,
    }
    var feats = field(root, string_view("features"))
    if(feats is Option.Some) {
        var Some(fv) = feats else return 1
        if(fv is JsonValue.Array) {
            var Array(items) = fv else return 1
            var i : size_t = 0
            while(i < items.size()) {
                var item = items.get(i)
                if(item is Option.Some) {
                    var Some(feat) = item else return 1
                    acc.features = acc.features + 1i64
                    acc.id_sum = acc.id_sum + field_i64(feat, string_view("id"))
                    var props = field(feat, string_view("properties"))
                    if(props is Option.Some) {
                        var Some(pv) = props else return 1
                        acc.name_bytes = acc.name_bytes + hash_field_string(pv, string_view("name"), &mut acc.hs)
                        acc.region_bytes = acc.region_bytes + hash_field_string(pv, string_view("region"), &mut acc.hs)
                    }
                    var geom = field(feat, string_view("geometry"))
                    if(geom is Option.Some) {
                        var Some(gv) = geom else return 1
                        var _ = hash_field_string(gv, string_view("type"), &mut acc.hs)
                        var coords = field(gv, string_view("coordinates"))
                        if(coords is Option.Some) {
                            var Some(cv) = coords else return 1
                            walk_coords(cv, &mut acc)
                        }
                    }
                }
                i = i + 1
            }
        }
    }
    var out = string()
    out.append_view("typed canada features=")
    append_i64(&mut out, acc.features)
    out.append_view(" id_sum=")
    append_i64(&mut out, acc.id_sum)
    out.append_view(" pairs=")
    append_i64(&mut out, acc.pairs)
    out.append_view(" sum_x100=")
    append_i64(&mut out, acc.sum_x100)
    out.append_view(" sum_y100=")
    append_i64(&mut out, acc.sum_y100)
    out.append_view(" name_bytes=")
    append_u64(&mut out, acc.name_bytes)
    out.append_view(" region_bytes=")
    append_u64(&mut out, acc.region_bytes)
    out.append_view(" fnv=")
    append_hex16(&mut out, acc.hs.h)
    out.append('\n')
    var w = write_stdout(&out)
    if(w is std::Result.Err) { return 2 }
    return 0
}

struct CitmAcc {
    var hs : Hasher
    var events : i64
    var venues : i64
    var perfs : i64
    var id_sum : i64
    var capacity_sum : i64
    var price_sum : i64
    var name_bytes : u64
}

func run_citm(root : &JsonValue) : int {
    var acc = CitmAcc {
        hs : Hasher { h : FNV_OFFSET },
        events : 0i64,
        venues : 0i64,
        perfs : 0i64,
        id_sum : 0i64,
        capacity_sum : 0i64,
        price_sum : 0i64,
        name_bytes : 0u64,
    }
    var ev_opt = field(root, string_view("events"))
    if(ev_opt is Option.Some) {
        var Some(ev) = ev_opt else return 1
        if(ev is JsonValue.Object) {
            var Object(emap) = ev else return 1
            var it = emap.iterator()
            while(it.valid()) {
                acc.events = acc.events + 1i64
                var key_view = it.key().to_view()
                acc.hs.feed_view(&key_view)
                acc.hs.feed_sep()
                var eval = it.value()
                acc.id_sum = acc.id_sum + field_i64(eval, string_view("id"))
                acc.name_bytes = acc.name_bytes + hash_field_string(eval, string_view("name"), &mut acc.hs)
                it.next()
            }
        }
    }
    var ve_opt = field(root, string_view("venues"))
    if(ve_opt is Option.Some) {
        var Some(ve) = ve_opt else return 1
        if(ve is JsonValue.Object) {
            var Object(vmap) = ve else return 1
            var vit = vmap.iterator()
            while(vit.valid()) {
                acc.venues = acc.venues + 1i64
                var key_view = vit.key().to_view()
                acc.hs.feed_view(&key_view)
                acc.hs.feed_sep()
                var vval = vit.value()
                acc.id_sum = acc.id_sum + field_i64(vval, string_view("id"))
                acc.capacity_sum = acc.capacity_sum + field_i64(vval, string_view("capacity"))
                acc.name_bytes = acc.name_bytes + hash_field_string(vval, string_view("name"), &mut acc.hs)
                vit.next()
            }
        }
    }
    var pf_opt = field(root, string_view("performances"))
    if(pf_opt is Option.Some) {
        var Some(pf) = pf_opt else return 1
        if(pf is JsonValue.Array) {
            var Array(perfs) = pf else return 1
            var i : size_t = 0
            while(i < perfs.size()) {
                var item = perfs.get(i)
                if(item is Option.Some) {
                    var Some(perf) = item else return 1
                    acc.perfs = acc.perfs + 1i64
                    acc.id_sum = acc.id_sum + field_i64(perf, string_view("id"))
                    var prices = field(perf, string_view("prices"))
                    if(prices is Option.Some) {
                        var Some(pv) = prices else return 1
                        if(pv is JsonValue.Array) {
                            var Array(plist) = pv else return 1
                            var j : size_t = 0
                            while(j < plist.size()) {
                                var pitem = plist.get(j)
                                if(pitem is Option.Some) {
                                    var Some(num) = pitem else return 1
                                    acc.price_sum = acc.price_sum + value_scaled100(num)
                                }
                                j = j + 1
                            }
                        }
                    }
                }
                i = i + 1
            }
        }
    }
    var out = string()
    out.append_view("typed citm events=")
    append_i64(&mut out, acc.events)
    out.append_view(" venues=")
    append_i64(&mut out, acc.venues)
    out.append_view(" performances=")
    append_i64(&mut out, acc.perfs)
    out.append_view(" id_sum=")
    append_i64(&mut out, acc.id_sum)
    out.append_view(" capacity_sum=")
    append_i64(&mut out, acc.capacity_sum)
    out.append_view(" price_sum=")
    append_i64(&mut out, acc.price_sum)
    out.append_view(" name_bytes=")
    append_u64(&mut out, acc.name_bytes)
    out.append_view(" fnv=")
    append_hex16(&mut out, acc.hs.h)
    out.append('\n')
    var w = write_stdout(&out)
    if(w is std::Result.Err) { return 2 }
    return 0
}

struct TwitterAcc {
    var hs : Hasher
    var statuses : i64
    var status_id_sum : i64
    var user_id_sum : i64
    var followers_sum : i64
    var retweet_sum : i64
    var favorite_sum : i64
    var text_bytes : u64
    var screen_bytes : u64
    var name_bytes : u64
}

func run_twitter(root : &JsonValue) : int {
    var acc = TwitterAcc {
        hs : Hasher { h : FNV_OFFSET },
        statuses : 0i64,
        status_id_sum : 0i64,
        user_id_sum : 0i64,
        followers_sum : 0i64,
        retweet_sum : 0i64,
        favorite_sum : 0i64,
        text_bytes : 0u64,
        screen_bytes : 0u64,
        name_bytes : 0u64,
    }
    var st_opt = field(root, string_view("statuses"))
    if(st_opt is Option.Some) {
        var Some(st) = st_opt else return 1
        if(st is JsonValue.Array) {
            var Array(items) = st else return 1
            var i : size_t = 0
            while(i < items.size()) {
                var item = items.get(i)
                if(item is Option.Some) {
                    var Some(status) = item else return 1
                    acc.statuses = acc.statuses + 1i64
                    acc.status_id_sum = acc.status_id_sum + field_i64(status, string_view("id"))
                    acc.retweet_sum = acc.retweet_sum + field_i64(status, string_view("retweet_count"))
                    acc.favorite_sum = acc.favorite_sum + field_i64(status, string_view("favorite_count"))
                    acc.text_bytes = acc.text_bytes + hash_field_string(status, string_view("text"), &mut acc.hs)
                    var user = field(status, string_view("user"))
                    if(user is Option.Some) {
                        var Some(uv) = user else return 1
                        acc.user_id_sum = acc.user_id_sum + field_i64(uv, string_view("id"))
                        acc.followers_sum = acc.followers_sum + field_i64(uv, string_view("followers_count"))
                        // Oracle hashes text, screen_name, then name.
                        acc.screen_bytes = acc.screen_bytes + hash_field_string(uv, string_view("screen_name"), &mut acc.hs)
                        acc.name_bytes = acc.name_bytes + hash_field_string(uv, string_view("name"), &mut acc.hs)
                    }
                }
                i = i + 1
            }
        }
    }
    var out = string()
    out.append_view("typed twitter statuses=")
    append_i64(&mut out, acc.statuses)
    out.append_view(" status_id_sum=")
    append_i64(&mut out, acc.status_id_sum)
    out.append_view(" user_id_sum=")
    append_i64(&mut out, acc.user_id_sum)
    out.append_view(" followers_sum=")
    append_i64(&mut out, acc.followers_sum)
    out.append_view(" retweet_sum=")
    append_i64(&mut out, acc.retweet_sum)
    out.append_view(" favorite_sum=")
    append_i64(&mut out, acc.favorite_sum)
    out.append_view(" text_bytes=")
    append_u64(&mut out, acc.text_bytes)
    out.append_view(" screen_bytes=")
    append_u64(&mut out, acc.screen_bytes)
    out.append_view(" name_bytes=")
    append_u64(&mut out, acc.name_bytes)
    out.append_view(" fnv=")
    append_hex16(&mut out, acc.hs.h)
    out.append('\n')
    var w = write_stdout(&out)
    if(w is std::Result.Err) { return 2 }
    return 0
}

public func main() : int {
    var text = string(intrinsics::embed_file("fixture.json"))
    var parsed = json::parse_with_limit(text.to_view(), 1048576u)
    if(parsed is std::Result.Err) {
        return 11
    }
    var Ok(root) = parsed else return 12
    var kind_opt = field(&root, string_view("kind"))
    if(kind_opt is Option.Some) {
        var Some(kv) = kind_opt else return 13
        if(kv is JsonValue.String) {
            var String(kind_s) = kv else return 14
            var kind = kind_s.to_view()
            if(kind.equals(string_view("canada"))) {
                return run_canada(&root)
            }
            if(kind.equals(string_view("citm"))) {
                return run_citm(&root)
            }
            if(kind.equals(string_view("twitter"))) {
                return run_twitter(&root)
            }
        }
    }
    return 15
}
