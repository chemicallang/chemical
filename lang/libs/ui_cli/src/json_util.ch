// Small JSON helpers shared by the ui_cli client and commands. These are not a
// second protocol parser: request/response JSON is produced and consumed by the
// `json` library; the helpers only make `JsonValue` field access ergonomic.
public namespace ui_cli {

using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

/// Append `value` as a JSON string literal (with quotes).
public func append_json_string(out : &mut string, value : string_view) {
    out.append('"')
    var i : size_t = 0
    while(i < value.size()) {
        var c = value.at(i)
        switch(c) {
            '"' => { out.append_view("\\\"") }
            '\\' => { out.append_view("\\\\") }
            '\b' => { out.append_view("\\b") }
            '\f' => { out.append_view("\\f") }
            '\n' => { out.append_view("\\n") }
            '\r' => { out.append_view("\\r") }
            '\t' => { out.append_view("\\t") }
            default => {
                if(c as u8 <= 0x1Fu) {
                    var hex = "0123456789abcdef"
                    out.append_view("\\u00")
                    out.append(hex[(c >> 4) & 0xF])
                    out.append(hex[c & 0xF])
                } else {
                    out.append(c)
                }
            }
        }
        i = i + 1u
    }
    out.append('"')
}

/// Pointer to an object field, or null when `obj` is not an object / the key is
/// absent. The pointer is valid while `obj` is alive and is not mutated.
public func json_field(obj : &JsonValue, key : string_view) : *mut JsonValue {
    if(!(obj is JsonValue.Object)) { return null }
    var Object(map) = obj else return null
    var k = string(key)
    return map.get_ptr(&k)
}

/// Owned copy of a string field (empty when absent or not a string).
public func json_get_string(obj : &JsonValue, key : string_view) : string {
    var p = json_field(obj, key)
    if(p == null) { return string() }
    var val = unsafe(&*p)
    if(!(val is JsonValue.String)) { return string() }
    var String(s) = val else return string()
    return s.copy()
}

/// Owned copy of a JSON number's text (empty when absent or not a number).
public func json_get_number_text(obj : &JsonValue, key : string_view) : string {
    var p = json_field(obj, key)
    if(p == null) { return string() }
    var val = unsafe(&*p)
    if(!(val is JsonValue.Number)) { return string() }
    var Number(s) = val else return string()
    return s.copy()
}

/// Integer field, parsed from the JSON number text. Returns `0` when absent.
public func json_get_i64(obj : &JsonValue, key : string_view) : i64 {
    var text = json_get_number_text(obj, key)
    if(text.size() == 0u) { return 0i64 }
    var parsed = text.to_i64()
    if(parsed is Result.Err) { return 0i64 }
    var Ok(v) = parsed else return 0i64
    return v
}

/// Boolean field. Returns `false` when absent.
public func json_get_bool(obj : &JsonValue, key : string_view) : bool {
    var p = json_field(obj, key)
    if(p == null) { return false }
    var val = unsafe(&*p)
    if(!(val is JsonValue.Bool)) { return false }
    var Bool(v) = val else return false
    return v
}

/// Double field. Returns `0.0` when absent.
public func json_get_double(obj : &JsonValue, key : string_view) : double {
    var text = json_get_number_text(obj, key)
    if(text.size() == 0u) { return 0.0 }
    var parsed = text.to_double()
    if(parsed is Result.Err) { return 0.0 }
    var Ok(v) = parsed else return 0.0
    return v
}

/// Array length field (0 when absent).
public func json_array_len(obj : &JsonValue, key : string_view) : size_t {
    var p = json_field(obj, key)
    if(p == null) { return 0u }
    var val = unsafe(&*p)
    if(!(val is JsonValue.Array)) { return 0u }
    var Array(items) = val else return 0u
    return items.size()
}

} // namespace ui_cli
