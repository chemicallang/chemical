// P8.2b manifest JSON helpers and canonical signing bytes.
public namespace update_feed {

using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

func json_append_string(out : &mut string, value : string_view) {
    out.append('"')
    var i : size_t = 0u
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
                if((c as u8) <= 0x1Fu) {
                    var hex = "0123456789abcdef"
                    out.append_view("\\u00")
                    out.append(hex[((c as u8) >> 4) & 0xF])
                    out.append(hex[(c as u8) & 0xF])
                } else {
                    out.append(c)
                }
            }
        }
        i = i + 1u
    }
    out.append('"')
}

func json_field(obj : &JsonValue, key : string_view) : *mut JsonValue {
    if(!(obj is JsonValue.Object)) { return null }
    var Object(map) = obj else return null
    var k = string(key)
    return map.get_ptr(&k)
}

func json_object_size(obj : &JsonValue) : size_t {
    if(!(obj is JsonValue.Object)) { return 0u }
    var Object(map) = obj else return 0u
    return map.size()
}

func take_json_string_value(value : &JsonValue) : string {
    switch(value) {
        String(text) => { return text.copy() }
        default => { return string() }
    }
}

func take_json_number_text(value : &JsonValue) : string {
    switch(value) {
        Number(text) => { return text.copy() }
        default => { return string() }
    }
}

func take_parsed_json(r : Result<JsonValue, json::JsonParseError>) : JsonValue {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_parse_error(r : Result<JsonValue, json::JsonParseError>) : string {
    switch(r) {
        Err(e) => { return e.message.copy() }
        Ok(_) => { return string("unexpected Ok") }
    }
}

func required_string(obj : &JsonValue, key : string_view) : Result<string, UpdateError> {
    var p = json_field(obj, key)
    if(p == null) {
        return Result.Err<string, UpdateError>(UpdateError.InvalidField(string(key), "missing"))
    }
    var value = unsafe(&*p)
    if(!(value is JsonValue.String)) {
        return Result.Err<string, UpdateError>(UpdateError.InvalidField(string(key), "expected a string"))
    }
    return Result.Ok<string, UpdateError>(take_json_string_value(value))
}

func required_u64(obj : &JsonValue, key : string_view) : Result<u64, UpdateError> {
    var p = json_field(obj, key)
    if(p == null) {
        return Result.Err<u64, UpdateError>(UpdateError.InvalidField(string(key), "missing"))
    }
    var value = unsafe(&*p)
    if(!(value is JsonValue.Number)) {
        return Result.Err<u64, UpdateError>(UpdateError.InvalidField(string(key), "expected a JSON integer"))
    }
    var text = take_json_number_text(value)
    var parsed = text.to_view().to_u64()
    if(parsed is Result.Err) {
        return Result.Err<u64, UpdateError>(UpdateError.InvalidField(string(key), "expected a non-negative integer"))
    }
    return Result.Ok<u64, UpdateError>(take_u64_str(parsed))
}

func required_i64(obj : &JsonValue, key : string_view) : Result<i64, UpdateError> {
    var p = json_field(obj, key)
    if(p == null) {
        return Result.Err<i64, UpdateError>(UpdateError.InvalidField(string(key), "missing"))
    }
    var value = unsafe(&*p)
    if(!(value is JsonValue.Number)) {
        return Result.Err<i64, UpdateError>(UpdateError.InvalidField(string(key), "expected a JSON integer"))
    }
    var text = take_json_number_text(value)
    var parsed = text.to_view().to_i64()
    if(parsed is Result.Err) {
        return Result.Err<i64, UpdateError>(UpdateError.InvalidField(string(key), "expected an integer"))
    }
    return Result.Ok<i64, UpdateError>(take_i64_str(parsed))
}

// Concrete extraction helpers keep the generic Result payload out of the
// caller. A failure is propagated by the caller before these are used.
func ok_string(r : Result<string, UpdateError>) : string { return take_string(r) }
func ok_u64(r : Result<u64, UpdateError>) : u64 { return take_u64(r) }
func ok_i64(r : Result<i64, UpdateError>) : i64 { return take_i64(r) }
func err_string(r : Result<string, UpdateError>) : UpdateError { return take_error_string(r) }
func err_u64(r : Result<u64, UpdateError>) : UpdateError { return take_error_u64(r) }
func err_i64(r : Result<i64, UpdateError>) : UpdateError { return take_error_i64(r) }

/// Parse the manifest object. Unknown keys are rejected: the detached
/// signature covers this exact field set, so accepting an unsigned extra field
/// would create ambiguity for readers.
public func parse_manifest(text : string_view) : Result<UpdateManifest, UpdateError> {
    var parsed = json::parse_with_limit(text, 65536u)
    if(parsed is Result.Err) {
        return Result.Err<UpdateManifest, UpdateError>(UpdateError.Parse(take_parse_error(parsed)))
    }
    var root = take_parsed_json(parsed)
    if(!(root is JsonValue.Object)) {
        return Result.Err<UpdateManifest, UpdateError>(UpdateError.Parse("manifest must be a JSON object"))
    }
    if(json_object_size(&root) != 11u) {
        return Result.Err<UpdateManifest, UpdateError>(
            UpdateError.InvalidField("*", "manifest must contain exactly the 11 contract fields (no unknown keys)"))
    }

    var schema_r = required_i64(&root, string_view("schema"))
    if(schema_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_i64(schema_r)) }
    var schema = ok_i64(schema_r)
    if(schema != MANIFEST_SCHEMA) {
        return Result.Err<UpdateManifest, UpdateError>(UpdateError.Schema(schema))
    }

    var app_r = required_string(&root, string_view("app_id"))
    if(app_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(app_r)) }
    var channel_r = required_string(&root, string_view("channel"))
    if(channel_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(channel_r)) }
    var version_r = required_string(&root, string_view("version"))
    if(version_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(version_r)) }
    var min_r = required_string(&root, string_view("min_version"))
    if(min_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(min_r)) }
    var notes_r = required_string(&root, string_view("notes"))
    if(notes_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(notes_r)) }
    var url_r = required_string(&root, string_view("url"))
    if(url_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(url_r)) }
    var size_r = required_u64(&root, string_view("size"))
    if(size_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_u64(size_r)) }
    var sha_r = required_string(&root, string_view("sha256"))
    if(sha_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(sha_r)) }
    var published_r = required_string(&root, string_view("published_at"))
    if(published_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(published_r)) }
    var sig_r = required_string(&root, string_view("signature"))
    if(sig_r is Result.Err) { return Result.Err<UpdateManifest, UpdateError>(err_string(sig_r)) }

    var app_id = ok_string(app_r)
    var channel = ok_string(channel_r)
    var version = ok_string(version_r)
    var min_version = ok_string(min_r)
    var notes = ok_string(notes_r)
    var url = ok_string(url_r)
    var size = ok_u64(size_r)
    var sha256 = ok_string(sha_r)
    var published_at = ok_string(published_r)
    var signature = ok_string(sig_r)

    if(app_id.size() == 0u || channel.size() == 0u || version.size() == 0u ||
       min_version.size() == 0u || url.size() == 0u || sha256.size() == 0u ||
       published_at.size() == 0u || signature.size() == 0u) {
        return Result.Err<UpdateManifest, UpdateError>(
            UpdateError.InvalidField("*", "app_id/channel/version/min_version/url/sha256/published_at/signature must be non-empty"))
    }
    if(sha256.size() != 64u) {
        return Result.Err<UpdateManifest, UpdateError>(
            UpdateError.InvalidField("sha256", "expected 64 lowercase hex characters"))
    }

    return Result.Ok<UpdateManifest, UpdateError>(UpdateManifest {
        schema : schema,
        app_id : app_id,
        channel : channel,
        version : version,
        min_version : min_version,
        notes : notes,
        url : url,
        size : size,
        sha256 : sha256,
        published_at : published_at,
        signature : signature
    })
}

/// Canonical bytes signed by the feed key.
///
/// Exact contract: UTF-8 JSON, keys in the order below, no whitespace, no
/// trailing newline, `signature` excluded. Strings use standard JSON escaping
/// (`"`, `\`, `\b`, `\f`, `\n`, `\r`, `\t`, other controls as `\u00XX`;
/// `/` is not escaped; non-ASCII bytes are emitted unchanged). `schema` and
/// `size` are emitted as base-10 integers without leading zeros. A manifest
/// is rejected if any version is not valid semver-ish or the payload exceeds
/// 64 KiB.
public func canonical_payload(m : &UpdateManifest) : Result<string, UpdateError> {
    var vr = parse_semver(m.version.to_view())
    if(vr is Result.Err) {
        return Result.Err<string, UpdateError>(take_error_semver(vr))
    }
    var mr = parse_semver(m.min_version.to_view())
    if(mr is Result.Err) {
        return Result.Err<string, UpdateError>(take_error_semver(mr))
    }

    var out = string()
    out.append_view("{\"schema\":")
    out.append_integer(m.schema as bigint)
    out.append_view(",\"app_id\":")
    json_append_string(&mut out, m.app_id.to_view())
    out.append_view(",\"channel\":")
    json_append_string(&mut out, m.channel.to_view())
    out.append_view(",\"version\":")
    json_append_string(&mut out, m.version.to_view())
    out.append_view(",\"min_version\":")
    json_append_string(&mut out, m.min_version.to_view())
    out.append_view(",\"notes\":")
    json_append_string(&mut out, m.notes.to_view())
    out.append_view(",\"url\":")
    json_append_string(&mut out, m.url.to_view())
    out.append_view(",\"size\":")
    out.append_uinteger(m.size)
    out.append_view(",\"sha256\":")
    json_append_string(&mut out, m.sha256.to_view())
    out.append_view(",\"published_at\":")
    json_append_string(&mut out, m.published_at.to_view())
    out.append('}')
    if(out.size() > DEFAULT_MAX_MANIFEST_BYTES as size_t) {
        return Result.Err<string, UpdateError>(
            UpdateError.InvalidField("*", "canonical manifest payload exceeds 64 KiB"))
    }
    return Result.Ok<string, UpdateError>(out)
}

} // namespace update_feed
