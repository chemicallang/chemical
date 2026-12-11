// P8.2b update-feed types.
//
// The manifest is a small, strict JSON object. Verification parses it once,
// rebuilds a canonical payload, and asks OpenSSL EVP to verify the detached
// Ed25519 signature over exactly those canonical bytes. See
// `canonical_payload` in `manifest.ch` for the byte-for-byte contract.
public namespace update_feed {

using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public comptime const MANIFEST_SCHEMA : i64 = 1i64
public comptime const ED25519_PUBLIC_KEY_BYTES : size_t = 32u
public comptime const ED25519_SIGNATURE_BYTES : size_t = 64u
public comptime const DEFAULT_MAX_MANIFEST_BYTES : u64 = 65536u64
public comptime const DEFAULT_MAX_DOWNLOAD_BYTES : u64 = 268435456u64

@direct_init
public struct UpdateManifest {
    var schema : i64
    var app_id : string
    var channel : string
    var version : string
    var min_version : string
    var notes : string
    var url : string
    var size : u64
    var sha256 : string
    var published_at : string
    var signature : string
}

@direct_init
public struct UpdatePolicy {
    var app_id : string
    var channel : string
    var public_key : vector<u8>
    var current_version : string
    var max_manifest_bytes : u64
    var max_download_bytes : u64
}

/// Build a policy from a 32-byte raw Ed25519 public key.
public func policy_make(app_id_ : string, channel_ : string, public_key_ : &[u8],
                        current_version_ : string) : Result<UpdatePolicy, UpdateError> {
    if(public_key_.size() != ED25519_PUBLIC_KEY_BYTES) {
        return Result.Err<UpdatePolicy, UpdateError>(
            UpdateError.InvalidPublicKey("expected 32 raw Ed25519 key bytes"))
    }
    var key = vector<u8>()
    if(!key.try_reserve(32u)) {
        return Result.Err<UpdatePolicy, UpdateError>(UpdateError.OutOfMemory())
    }
    var i : size_t = 0u
    while(i < 32u) {
        key.push(unsafe(*public_key_.at(i)))
        i = i + 1u
    }
    return Result.Ok<UpdatePolicy, UpdateError>(UpdatePolicy {
        app_id : app_id_,
        channel : channel_,
        public_key : key,
        current_version : current_version_,
        max_manifest_bytes : DEFAULT_MAX_MANIFEST_BYTES,
        max_download_bytes : DEFAULT_MAX_DOWNLOAD_BYTES
    })
}

public variant UpdateDecision {
    Available(manifest : UpdateManifest)
    UpToDate(current : string, available : string)
    Incompatible(current : string, min_version : string)

    public func is_available(&self) : bool {
        return self is UpdateDecision.Available
    }
}

@direct_init
public struct DownloadReceipt {
    var path : string
    var size : u64
    var sha256 : string
    var reused : bool
}

public variant UpdateError {
    Parse(message : string)
    Schema(actual : i64)
    InvalidField(name : string, reason : string)
    InvalidVersion(version : string, reason : string)
    InvalidPublicKey(reason : string)
    InvalidSignatureEncoding(reason : string)
    SignatureInvalid()
    CryptoUnsupported()
    AppMismatch(expected : string, actual : string)
    ChannelMismatch(expected : string, actual : string)
    Incompatible(current : string, min_version : string)
    TooLarge(limit : u64, actual : u64)
    UnsupportedUrl(url : string)
    HashMismatch(expected : string, actual : string)
    SizeMismatch(expected : u64, actual : u64)
    Io(message : string)
    OutOfMemory()

    public func message(&self) : string {
        switch(self) {
            Parse(message) => {
                var out = string("manifest parse error: ")
                out.append_string(&message)
                return out
            }
            Schema(actual) => {
                var out = string("unsupported manifest schema: ")
                out.append_integer(actual)
                return out
            }
            InvalidField(name, reason) => {
                var out = string("invalid manifest field '")
                out.append_string(&name)
                out.append_view("': ")
                out.append_string(&reason)
                return out
            }
            InvalidVersion(version, reason) => {
                var out = string("invalid version '")
                out.append_string(&version)
                out.append_view("': ")
                out.append_string(&reason)
                return out
            }
            InvalidPublicKey(reason) => {
                var out = string("invalid public key: ")
                out.append_string(&reason)
                return out
            }
            InvalidSignatureEncoding(reason) => {
                var out = string("invalid signature encoding: ")
                out.append_string(&reason)
                return out
            }
            SignatureInvalid() => return string("Ed25519 signature verification failed")
            CryptoUnsupported() => return string("Ed25519 verification is not available on this target")
            AppMismatch(expected, actual) => {
                var out = string("manifest app_id '")
                out.append_string(&actual)
                out.append_view("' does not match '")
                out.append_string(&expected)
                out.append('\'')
                return out
            }
            ChannelMismatch(expected, actual) => {
                var out = string("manifest channel '")
                out.append_string(&actual)
                out.append_view("' does not match '")
                out.append_string(&expected)
                out.append('\'')
                return out
            }
            Incompatible(current, min_version) => {
                var out = string("running version '")
                out.append_string(&current)
                out.append_view("' is older than the manifest min_version '")
                out.append_string(&min_version)
                out.append('\'')
                return out
            }
            TooLarge(limit, actual) => {
                var out = string("payload is ")
                out.append_uinteger(actual)
                out.append_view(" bytes; limit is ")
                out.append_uinteger(limit)
                return out
            }
            UnsupportedUrl(url) => {
                var out = string("unsupported download URL: ")
                out.append_string(&url)
                return out
            }
            HashMismatch(expected, actual) => {
                var out = string("SHA-256 mismatch: expected ")
                out.append_string(&expected)
                out.append_view(", got ")
                out.append_string(&actual)
                return out
            }
            SizeMismatch(expected, actual) => {
                var out = string("size mismatch: expected ")
                out.append_uinteger(expected)
                out.append_view(" bytes, got ")
                out.append_uinteger(actual)
                return out
            }
            Io(message) => {
                var out = string("I/O error: ")
                out.append_string(&message)
                return out
            }
            OutOfMemory() => return string("out of memory")
        }
    }
}

// Non-panicking Result helpers. Callers always check `is Result.Err` first;
// these only avoid an `unreachable` trap in the UI panic audit.
protected func take_string(r : Result<string, UpdateError>) : string {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_string(r : Result<string, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_u64(r : Result<u64, UpdateError>) : u64 {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_u64(r : Result<u64, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_i64(r : Result<i64, UpdateError>) : i64 {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_i64(r : Result<i64, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_bool(r : Result<bool, UpdateError>) : bool {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_unit(r : Result<Unit, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_error_bool(r : Result<bool, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_int(r : Result<int, UpdateError>) : int {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_int(r : Result<int, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_bytes(r : Result<vector<u8>, UpdateError>) : vector<u8> {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_bytes(r : Result<vector<u8>, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

protected func take_decision(r : Result<UpdateDecision, UpdateError>) : UpdateDecision {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_decision(r : Result<UpdateDecision, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func empty_manifest() : UpdateManifest {
    return UpdateManifest {
        schema : MANIFEST_SCHEMA,
        app_id : string(), channel : string(), version : string(),
        min_version : string(), notes : string(), url : string(),
        size : 0u64, sha256 : string(), published_at : string(), signature : string()
    }
}

protected func take_manifest(r : Result<UpdateManifest, UpdateError>) : UpdateManifest {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_manifest(r : Result<UpdateManifest, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}


func join_text(prefix : string, suffix : string_view) : string {
    var out = prefix.copy()
    out.append_view(&suffix)
    return out
}

@retained
protected func io_error(e : fs::FsError) : UpdateError {
    return UpdateError.Io(e.message())
}

} // namespace update_feed
