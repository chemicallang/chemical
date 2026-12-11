// P8.2b manifest authentication and channel/version policy.
public namespace update_feed {

using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

func take_encoding_bytes(r : Result<vector<u8>, encoding::EncodingError>) : vector<u8> {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func decode_hex_or_base64(text : string_view, expected_bytes : size_t, label : string) : Result<vector<u8>, UpdateError> {
    var owned = string(text)
    if(text.size() == expected_bytes * 2u) {
        var hex = encoding::hex_decode(owned.to_view())
        if(hex is Result.Ok) {
            var bytes = take_encoding_bytes(hex)
            if(bytes.size() == expected_bytes) {
                return Result.Ok<vector<u8>, UpdateError>(bytes)
            }
        }
    }
    var b64 = encoding::base64_decode(owned.to_view())
    if(b64 is Result.Ok) {
        var bytes = take_encoding_bytes(b64)
        if(bytes.size() == expected_bytes) {
            return Result.Ok<vector<u8>, UpdateError>(bytes)
        }
    }
    return Result.Err<vector<u8>, UpdateError>(
        UpdateError.InvalidSignatureEncoding(join_text(label, " must be hex or base64 for the expected byte length")))
}

/// Parse a 64-hex-character raw Ed25519 public key.
public func parse_public_key_hex(text : string_view) : Result<vector<u8>, UpdateError> {
    if(text.size() != 64u) {
        return Result.Err<vector<u8>, UpdateError>(
            UpdateError.InvalidPublicKey("expected 64 hex characters (32 raw bytes)"))
    }
    var owned = string(text)
    var decoded = encoding::hex_decode(owned.to_view())
    if(decoded is Result.Err) {
        return Result.Err<vector<u8>, UpdateError>(
            UpdateError.InvalidPublicKey("public key is not valid hex"))
    }
    var bytes = take_encoding_bytes(decoded)
    if(bytes.size() != 32u) {
        return Result.Err<vector<u8>, UpdateError>(
            UpdateError.InvalidPublicKey("decoded key is not 32 bytes"))
    }
    return Result.Ok<vector<u8>, UpdateError>(bytes)
}

func decode_signature(m : &UpdateManifest) : Result<vector<u8>, UpdateError> {
    return decode_hex_or_base64(m.signature.to_view(), ED25519_SIGNATURE_BYTES, "signature")
}

/// Verify the detached Ed25519 signature over `canonical_payload(m)`.
public func verify_manifest_signature(m : &UpdateManifest, public_key : &[u8]) : Result<Unit, UpdateError> {
    var canonical_r = canonical_payload(m)
    if(canonical_r is Result.Err) {
        return Result.Err<Unit, UpdateError>(take_error_string(canonical_r))
    }
    var canonical = take_string(canonical_r)
    var sig_r = decode_signature(m)
    if(sig_r is Result.Err) {
        return Result.Err<Unit, UpdateError>(take_error_bytes(sig_r))
    }
    var sig = take_bytes(sig_r)
    var valid = verify_ed25519(public_key, canonical.as_bytes(), sig.as_span())
    if(valid is Result.Err) {
        return Result.Err<Unit, UpdateError>(take_error_bool(valid))
    }
    var ok = take_bool(valid)
    if(!ok) {
        return Result.Err<Unit, UpdateError>(UpdateError.SignatureInvalid())
    }
    return Result.Ok<Unit, UpdateError>(Unit{})
}

/// Full feed authentication: schema, signature, app id, and channel. Version
/// policy is applied by `decide` so callers can distinguish "authentic but
/// older" from "bad signature".
public func verify_manifest(m : &UpdateManifest, policy : &UpdatePolicy) : Result<Unit, UpdateError> {
    if(m.schema != MANIFEST_SCHEMA) {
        return Result.Err<Unit, UpdateError>(UpdateError.Schema(m.schema))
    }
    var sig = verify_manifest_signature(m, policy.public_key.as_span())
    if(sig is Result.Err) {
        return Result.Err<Unit, UpdateError>(take_error_unit(sig))
    }
    if(!m.app_id.equals_with_len(policy.app_id.data(), policy.app_id.size())) {
        return Result.Err<Unit, UpdateError>(
            UpdateError.AppMismatch(policy.app_id.copy(), m.app_id.copy()))
    }
    if(!m.channel.equals_with_len(policy.channel.data(), policy.channel.size())) {
        return Result.Err<Unit, UpdateError>(
            UpdateError.ChannelMismatch(policy.channel.copy(), m.channel.copy()))
    }
    return Result.Ok<Unit, UpdateError>(Unit{})
}

/// Authenticate the feed and classify it against the running version.
public func decide(m : &UpdateManifest, policy : &UpdatePolicy) : Result<UpdateDecision, UpdateError> {
    var verified = verify_manifest(m, policy)
    if(verified is Result.Err) {
        return Result.Err<UpdateDecision, UpdateError>(take_error_unit(verified))
    }

    var min_cmp = compare_versions(policy.current_version.to_view(), m.min_version.to_view())
    if(min_cmp is Result.Err) {
        return Result.Err<UpdateDecision, UpdateError>(take_error_int(min_cmp))
    }
    var min_ord = take_int(min_cmp)
    if(min_ord < 0) {
        return Result.Ok<UpdateDecision, UpdateError>(
            UpdateDecision.Incompatible(policy.current_version.copy(), m.min_version.copy()))
    }

    var ver_cmp = compare_versions(m.version.to_view(), policy.current_version.to_view())
    if(ver_cmp is Result.Err) {
        return Result.Err<UpdateDecision, UpdateError>(take_error_int(ver_cmp))
    }
    var ord = take_int(ver_cmp)
    if(ord > 0) {
        // The manifest is moved into the decision; the caller owns it.
        var owned = UpdateManifest {
            schema : m.schema,
            app_id : m.app_id.copy(),
            channel : m.channel.copy(),
            version : m.version.copy(),
            min_version : m.min_version.copy(),
            notes : m.notes.copy(),
            url : m.url.copy(),
            size : m.size,
            sha256 : m.sha256.copy(),
            published_at : m.published_at.copy(),
            signature : m.signature.copy()
        }
        return Result.Ok<UpdateDecision, UpdateError>(UpdateDecision.Available(owned))
    }
    return Result.Ok<UpdateDecision, UpdateError>(
        UpdateDecision.UpToDate(policy.current_version.copy(), m.version.copy()))
}

/// Parse, authenticate, and classify one manifest document.
public func check_manifest(text : string_view, policy : &UpdatePolicy) : Result<UpdateDecision, UpdateError> {
    if(text.size() as u64 > policy.max_manifest_bytes) {
        return Result.Err<UpdateDecision, UpdateError>(
            UpdateError.TooLarge(policy.max_manifest_bytes, text.size() as u64))
    }
    var parsed = parse_manifest(text)
    if(parsed is Result.Err) {
        return Result.Err<UpdateDecision, UpdateError>(take_error_manifest(parsed))
    }
    var m = take_manifest(parsed)
    return decide(&m, policy)
}

} // namespace update_feed
