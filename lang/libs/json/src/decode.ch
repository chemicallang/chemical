// ===== Decoder (owned-copy approach) =====
// We store owned copies of JsonValue to avoid raw-pointer-to-destructible-type issues.

public struct JsonDecoder {
    var value : &JsonValue
}

// deliberately NON-GENERIC helper used by the #json compiler plugin's generated
// deserialize error path: it stores `repl` in `value` and returns the ORIGINAL
// error value. non-generic so the generated code can call it without needing a
// generic instantiation of std::replace during codegen.
public func se_repl(value : &mut std::SerializationError, repl : std::SerializationError) : std::SerializationError {
    var temp : std::SerializationError
    unsafe {
        memcpy(&raw mut temp, &raw value, sizeof(std::SerializationError))
        memcpy(&raw mut value, &raw repl, sizeof(std::SerializationError))
        intrinsics::forget(repl)
        return temp;
    }
}

// Moves the Ok payload OUT of a `Result<T, SerializationError>`, leaving the
// result in a safe `Err` state (so its destructor won't touch the moved-out
// payload). Mirrors `std::Option.take` semantics: the payload is bitwise moved
// into a fresh local and the whole variant slot is re-initialized to `Err`
// WITHOUT destroying the old payload bytes.
//
// The #json plugin's generated deserialize uses this instead of binding the
// Ok payload with a pattern match, because a pattern-bound value cannot be
// moved onward into an aggregate literal ("cannot move this value without
// re-initializing memory"); the take leaves an owned local that CAN be moved.
// NOTE: the struct literal below must be std::qualified - unqualified names
// inside a generic function fail to resolve during generic instantiation.
public func <T> take_ok(t : &mut std::Result<T, std::SerializationError>) : T {
    if(t is std::Result.Err) {
        unsafe(panic("take_ok: result is in error state"))
    }
    var Ok(value) = t else unsafe { unreachable }
    var temp : T
    var err_val = std::Result.Err<T, std::SerializationError>(std::SerializationError {
        kind : std::SerializationErrorKind.Generic,
        message : std::string("take_ok: payload moved out")
    })
    unsafe {
        memcpy(&raw mut temp, &raw value, sizeof(T))
        memcpy(&raw mut *t, &raw err_val, sizeof(std::Result<T, std::SerializationError>))
        intrinsics::forget(err_val)
        return temp
    }
}

// shared error constructor: most decode errors are a plain generic
// SerializationError. public because it is called from public generic
// declarations (retention rule).
public func se_err(message : std::string_view) : std::SerializationError {
    return std::SerializationError {
        kind : std::SerializationErrorKind.Generic,
        message : std::string(message)
    }
}

// Exact integer value of a JSON number spelling: the full digit sequence
// (integer and fraction parts) becomes one magnitude, then the net exponent
// `exp - frac_digits` scales it. A non-integral result ("3.99"), an
// out-of-range magnitude, or malformed input is refused — never truncated
// ("1e3" is 1000 or an error, never 1) and never wrapped.
func json_exact_magnitude(s : std::string_view, neg_out : *mut bool, mag_out : *mut u64) : bool {
    var i : size_t = 0
    var neg = false
    if(i < s.size() && s.at(i) == '-') {
        neg = true
        i = i + 1
    }
    var mag : u64 = 0u
    var all_ones : u64 = 0
    all_ones = all_ones - 1
    var limit10 = all_ones / 10
    var any_digit = false
    var frac_digits : i64 = 0
    while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
        var d = (s.at(i) as u64) - 48u
        if(mag > limit10 || (mag == limit10 && d > 5u)) { return false }
        mag = mag * 10u + d
        any_digit = true
        i = i + 1
    }
    if(i < s.size() && s.at(i) == '.') {
        i = i + 1
        while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
            var d = (s.at(i) as u64) - 48u
            if(mag > limit10 || (mag == limit10 && d > 5u)) { return false }
            mag = mag * 10u + d
            any_digit = true
            frac_digits = frac_digits + 1
            i = i + 1
        }
    }
    if(!any_digit) { return false }
    var exp_val : i64 = 0
    if(i < s.size() && (s.at(i) == 'e' || s.at(i) == 'E')) {
        i = i + 1
        var exp_neg = false
        if(i < s.size() && s.at(i) == '+') { i = i + 1 }
        else if(i < s.size() && s.at(i) == '-') {
            exp_neg = true
            i = i + 1
        }
        var exp_any = false
        while(i < s.size() && s.at(i) >= '0' && s.at(i) <= '9') {
            if(exp_val <= 100000) { exp_val = exp_val * 10 + ((s.at(i) as i64) - 48) }
            exp_any = true
            i = i + 1
        }
        if(!exp_any) { return false }
        if(exp_neg) { exp_val = -exp_val }
    }
    if(i != s.size()) { return false }
    if(mag == 0u) {
        unsafe { *neg_out = false }
        unsafe { *mag_out = 0u }
        return true
    }
    var eff = exp_val - frac_digits
    if(eff >= 0) {
        var k : i64 = 0
        while(k < eff) {
            if(mag > limit10) { return false }
            mag = mag * 10u
            k = k + 1
            if(k > 25 && mag != 0u) { return false }
        }
    } else {
        var steps = -eff
        while(steps > 0) {
            if(mag % 10u != 0u) { return false }
            mag = mag / 10u
            steps = steps - 1
        }
    }
    unsafe { *neg_out = neg }
    unsafe { *mag_out = mag }
    return true
}

// ===== Decoder Interface Implementation =====

impl std::Decoder for JsonDecoder {
    func decode_null(&self) : std::Result<std::Unit, std::SerializationError> {
        if(self.value is JsonValue.Null) {
            return std::Result.Ok(std::Unit {})
        }
        return std::Result.Err(se_err("expected null"))
    }

    func decode_bool(&self) : std::Result<bool, std::SerializationError> {
        if(self.value is JsonValue.Bool) {
            var Bool(v) = self.value else unsafe { unreachable }
            return std::Result.Ok(v)
        }
        return std::Result.Err(se_err("expected bool"))
    }

    func decode_char(&self) : std::Result<char, std::SerializationError> {
        if(self.value is JsonValue.String) {
            var String(s) = self.value else unsafe { unreachable }
            if(s.size() == 1) {
                return std::Result.Ok(s.at(0))
            }
            return std::Result.Err(se_err("expected single-char string"))
        }
        return std::Result.Err(se_err("expected string"))
    }

    func decode_u64(&self) : std::Result<u64, std::SerializationError> {
        if(self.value is JsonValue.Number) {
            var Number(s) = self.value else unsafe { unreachable }
            var neg = false
            var mag : u64 = 0u
            var sv = s.to_view()
            if(!json_exact_magnitude(sv, &raw mut neg, &raw mut mag)) {
                return std::Result.Err(se_err("expected unsigned integer"))
            }
            if(neg) {
                return std::Result.Err(se_err("expected unsigned integer"))
            }
            return std::Result.Ok(mag)
        }
        return std::Result.Err(se_err("expected number"))
    }

    func decode_i64(&self) : std::Result<i64, std::SerializationError> {
        if(self.value is JsonValue.Number) {
            var Number(s) = self.value else unsafe { unreachable }
            var neg = false
            var mag : u64 = 0u
            var sv = s.to_view()
            if(!json_exact_magnitude(sv, &raw mut neg, &raw mut mag)) {
                return std::Result.Err(se_err("expected integer"))
            }
            if(neg) {
                // 2^63 spelled as u64 arithmetic: the literal itself would be
                // typed signed and corrupt the comparison.
                var min_mag : u64 = 1u
                min_mag = min_mag << 63
                if(mag == min_mag) {
                    return std::Result.Ok(-9223372036854775807i64 - 1i64)
                }
                if(mag > min_mag) {
                    return std::Result.Err(se_err("expected integer"))
                }
                return std::Result.Ok(-(mag as i64))
            }
            var max_mag : u64 = 1u
            max_mag = (max_mag << 63) - 1u
            if(mag > max_mag) {
                return std::Result.Err(se_err("expected integer"))
            }
            return std::Result.Ok(mag as i64)
        }
        return std::Result.Err(se_err("expected number"))
    }

    func decode_double(&self) : std::Result<double, std::SerializationError> {
        if(self.value is JsonValue.Number) {
            var Number(s) = self.value else unsafe { unreachable }
            return std::Result.Ok(unsafe(json::raw::parse_double(s.data())))
        }
        return std::Result.Err(se_err("expected number"))
    }

    func decode_float(&self) : std::Result<float, std::SerializationError> {
        if(self.value is JsonValue.Number) {
            var Number(s) = self.value else unsafe { unreachable }
            return std::Result.Ok(unsafe(json::raw::parse_double(s.data())) as float)
        }
        return std::Result.Err(se_err("expected number"))
    }

    func decode_str(&self) : std::Result<std::string_view, std::SerializationError> {
        if(self.value is JsonValue.String) {
            var String(s) = self.value else unsafe { unreachable }
            return std::Result.Ok(s.to_view())
        }
        return std::Result.Err(se_err("expected string"))
    }

    func decode_bytes(&self) : std::Result<std::span<u8>, std::SerializationError> {
        return std::Result.Err(se_err("bytes not supported for JSON decoder"))
    }

    func array(&self) : std::Result<JsonArrayDecoder, std::SerializationError> {
        if(self.value is JsonValue.Array) {
            var Array(v) = self.value else unsafe { unreachable }
            return std::Result.Ok(JsonArrayDecoder { elements : unsafe(std::span<JsonValue>(v.data(), v.size())), index : 0u64 })
        }
        return std::Result.Err(se_err("expected array"))
    }

    func object(&self) : std::Result<JsonObjectDecoder, std::SerializationError> {
        if(self.value is JsonValue.Object) {
            var Object(m) = self.value else unsafe { unreachable }
            return std::Result.Ok(JsonObjectDecoder { iterator : m.iterator(), _total : m.size() })
        }
        return std::Result.Err(se_err("expected object"))
    }

    func map(&self) : std::Result<JsonMapDecoder, std::SerializationError> {
        if(self.value is JsonValue.Object) {
            var Object(m) = self.value else unsafe { unreachable }
            return std::Result.Ok(JsonMapDecoder { iterator : m.iterator(), _total : m.size() })
        }
        return std::Result.Err(se_err("expected object"))
    }

}

// ===== JsonArrayDecoder =====

public struct JsonArrayDecoder {
    var elements : std::span<JsonValue>
    var index : u64
}

impl std::ArrayDecoder<JsonValue> for JsonArrayDecoder {

    func item_decoder(&mut self) : std::Result<JsonDecoder, std::SerializationError> { unsafe {
        if(self.index >= self.elements.size()) {
        return std::Result.Err(se_err("array index out of bounds"))
        }
        const i = self.index;
        self.index++;
        return std::Result.Ok(JsonDecoder { value : &*(self.elements.data() + i) })
     }}

    func remaining(&self) : u64 {
        return if(self.index >= self.elements.size()) 0u64 else self.elements.size() - self.index
    }

    func total(&self) : u64 {
        return self.elements.size();
    }

}

// ===== JsonObjectDecoder =====

public struct JsonObjectDecoder {
    var iterator : std::ordered_map_iterator<std::string, JsonValue>
    var _total : u64
}

impl std::ObjectDecoder<JsonValue> for JsonObjectDecoder {

    func item_decoder(&mut self) : std::Result<std::pair<std::string_view, JsonDecoder>, std::SerializationError> {
        if(!iterator.valid()) {
        return std::Result.Err(se_err("array index out of bounds"))
        }
        var r = std::Result.Ok<std::pair<std::string_view, JsonDecoder>, std::SerializationError>(std::pair<std::string_view, JsonDecoder> {
            first : iterator.key().to_view(),
            second : JsonDecoder { value : iterator.value() }
        })
        iterator.next();
        return r;
    }

    func total(&self) : u64 {
        return self._total;
    }

}

// placeholder struct that allows dispatching methods to different types
// based on a generic type
public struct TypeDecoder<T> { var decoder : &JsonDecoder }

public func <T> (decoder : &JsonDecoder) decode() : std::Result<T, std::SerializationError> {
    var t = TypeDecoder<T> { decoder : decoder }
    return json::raw::decode_dispatch_2<T, TypeDecoder<T>>(&t)
}

// ===== JsonMapDecoder =====

public struct JsonMapDecoder {
    var iterator : std::ordered_map_iterator<std::string, JsonValue>
    var _total : u64
}

impl std::MapDecoder<JsonValue> for JsonMapDecoder {
    func item_decoder(&mut self) : std::Result<std::pair<JsonStringDecoder, JsonDecoder>, std::SerializationError> {
        if(!iterator.valid()) {
        return std::Result.Err(se_err("array index out of bounds"))
        }
        var r = std::Result.Ok<std::pair<JsonStringDecoder, JsonDecoder>, std::SerializationError>(std::pair<JsonStringDecoder, JsonDecoder> {
            first : JsonStringDecoder { value : iterator.key().to_view() },
            second : JsonDecoder { value : iterator.value() }
        })
        iterator.next();
        return r;
    }

    func total(&self) : u64 {
        return self._total;
    }
}

// ===== JsonStringDecoder =====
// Required for JsonMapDecoder

public struct JsonStringDecoder {
    var value : std::string_view
}

impl std::Decoder for JsonStringDecoder {
    func decode_null(&self) : std::Result<std::Unit, std::SerializationError> {
        return std::Result.Err(se_err("expected null"))
    }

    func decode_bool(&self) : std::Result<bool, std::SerializationError> {
        return std::Result.Err(se_err("expected bool"))
    }

    func decode_char(&self) : std::Result<char, std::SerializationError> {
        return std::Result.Err(se_err("expected string"))
    }

    func decode_u64(&self) : std::Result<u64, std::SerializationError> {
        return std::Result.Err(se_err("expected number"))
    }

    func decode_i64(&self) : std::Result<i64, std::SerializationError> {
        return std::Result.Err(se_err("expected number"))
    }

    func decode_double(&self) : std::Result<double, std::SerializationError> {
        return std::Result.Err(se_err("expected number"))
    }

    func decode_float(&self) : std::Result<float, std::SerializationError> {
        return std::Result.Err(se_err("expected number"))
    }

    func decode_str(&self) : std::Result<std::string_view, std::SerializationError> {
        return std::Result.Ok(self.value)
    }

    func decode_bytes(&self) : std::Result<std::span<u8>, std::SerializationError> {
        return std::Result.Err(se_err("bytes not supported for JSON decoder"))
    }

    func array(&self) : std::Result<std::ArrayDecoder, std::SerializationError> {
        return std::Result.Err(se_err("expected array"))
    }

    func object(&self) : std::Result<std::ObjectDecoder, std::SerializationError> {
        return std::Result.Err(se_err("expected object"))
    }

    func map(&self) : std::Result<std::MapDecoder, std::SerializationError> {
        return std::Result.Err(se_err("expected object"))
    }

}