// P8.2b download transport and atomic installation.
//
// The core library ships a real `file://` transport. Network transports are
// caller-supplied implementations of `DownloadTransport`; `update_feed_http`
// provides a real HTTP(S) implementation without making every UI app link the
// HTTP/TLS stack.
public namespace update_feed {

using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public interface DownloadTransport {
    /// Fetch the complete resource. Implementations must reject payloads above
    /// `max_bytes` before allocating unbounded memory.
    func fetch(&mut self, url : string_view, max_bytes : u64) : Result<vector<u8>, UpdateError>
}

public struct FileTransport {}

impl DownloadTransport for FileTransport {
    func fetch(&mut self, url : string_view, max_bytes : u64) : Result<vector<u8>, UpdateError> {
        return fetch_file_url(url, max_bytes)
    }
}

@direct_init
public struct FileTransportHandle {
    var transport : FileTransport
}

/// Build a `file://` transport. This is a real local transport, not a stub;
/// `file://<absolute-path>` and `file://localhost/<absolute-path>` are accepted.
public func file_transport() : FileTransportHandle {
    return FileTransportHandle { transport : FileTransport{} }
}

protected func take_fs_metadata(r : Result<fs::Metadata, fs::FsError>) : fs::Metadata {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_fs_metadata(r : Result<fs::Metadata, fs::FsError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return io_error(e)
}

protected func take_fs_bytes(r : Result<vector<u8>, fs::FsError>) : vector<u8> {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

protected func take_error_fs_bytes(r : Result<vector<u8>, fs::FsError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return io_error(e)
}

protected func take_fs_unit_error(r : Result<UnitTy, fs::FsError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return io_error(e)
}

protected func take_utf8(r : Result<std::str, string_view>) : string {
    switch(r) {
        Ok(v) => { return string(v.to_view()) }
        Err(_) => { return string() }
    }
}

protected func take_error_utf8(r : Result<std::str, string_view>) : UpdateError {
    var Err(_) = r else unsafe { unreachable }
    return UpdateError.InvalidField("response", "payload is not valid UTF-8")
}

protected func take_encoding(r : Result<string, encoding::EncodingError>) : string {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func file_url_path(url : string_view) : Result<string, UpdateError> {
    var prefix = string_view("file://")
    if(!url.starts_with(&prefix)) {
        return Result.Err<string, UpdateError>(UpdateError.UnsupportedUrl(string(url)))
    }
    var rest = url.skip(7u)
    var localhost = string_view("localhost")
    if(rest.starts_with(&localhost)) {
        rest = rest.skip(9u)
    }
    comptime if(def.windows) {
        // Accept `file:///C:/path` (strip the URL's leading slash before the
        // drive) and `file://C:/path`, plus root-relative `/path`. Relative
        // URLs remain typed Unsupported.
        if(rest.size() >= 4u && rest.at(0u) == '/' && rest.at(2u) == ':' &&
           (rest.at(3u) == '/' || rest.at(3u) == '\\')) {
            rest = rest.skip(1u)
        }
        var win_abs = false
        if(rest.size() >= 3u && rest.at(1u) == ':' &&
           ((rest.at(0u) >= 'A' && rest.at(0u) <= 'Z') ||
            (rest.at(0u) >= 'a' && rest.at(0u) <= 'z')) &&
           (rest.at(2u) == '/' || rest.at(2u) == '\\')) {
            win_abs = true
        }
        if(rest.size() > 0u && rest.at(0u) == '/') { win_abs = true }
        if(!win_abs) {
            return Result.Err<string, UpdateError>(UpdateError.UnsupportedUrl(string(url)))
        }
    } else {
        if(rest.size() == 0u || rest.at(0u) != '/') {
            return Result.Err<string, UpdateError>(UpdateError.UnsupportedUrl(string(url)))
        }
    }
    var query = string_view("?")
    var fragment = string_view("#")
    if(rest.find_or_npos(&query) != std::NPOS ||
       rest.find_or_npos(&fragment) != std::NPOS) {
        return Result.Err<string, UpdateError>(UpdateError.UnsupportedUrl(string(url)))
    }
    var i : size_t = 0u
    while(i < rest.size()) {
        if(rest.at(i) == '\0') {
            return Result.Err<string, UpdateError>(UpdateError.UnsupportedUrl(string(url)))
        }
        i = i + 1u
    }
    return Result.Ok<string, UpdateError>(string(rest))
}


/// Authenticate a manifest document, classify it, and download only when the
/// result is a newer compatible release. This is the one-call API for callers
/// that do not already hold a parsed/verified manifest.
@retained public func <T : DownloadTransport> download_checked(transport : &mut T, manifest_text : string_view, policy : &UpdatePolicy, dest : string_view) : Result<DownloadReceipt, UpdateError> {
    if(manifest_text.size() as u64 > policy.max_manifest_bytes) {
        return Result.Err<DownloadReceipt, UpdateError>(
            UpdateError.TooLarge(policy.max_manifest_bytes, manifest_text.size() as u64))
    }
    var decision = check_manifest(manifest_text, policy)
    if(decision is Result.Err) {
        return Result.Err<DownloadReceipt, UpdateError>(take_error_decision(decision))
    }
    var d = take_decision(decision)
    if(d is UpdateDecision.Available) {
        var Available(m) = d else unsafe { unreachable }
        return download(transport, &m, dest, policy.max_download_bytes)
    }
    if(d is UpdateDecision.Incompatible) {
        var Incompatible(current, min_version) = d else unsafe { unreachable }
        return Result.Err<DownloadReceipt, UpdateError>(
            UpdateError.Incompatible(current, min_version))
    }
    var UpToDate(current, available) = d else unsafe { unreachable }
    return Result.Err<DownloadReceipt, UpdateError>(
        UpdateError.InvalidField("version", "manifest is not newer than the running version"))
}

/// Read a local file with a hard size ceiling. The metadata check avoids
/// reading an oversized file; the post-read check closes the TOCTOU window.
public func fetch_file_url(url : string_view, max_bytes : u64) : Result<vector<u8>, UpdateError> {
    var path_r = file_url_path(url)
    if(path_r is Result.Err) {
        return Result.Err<vector<u8>, UpdateError>(take_error_string(path_r))
    }
    var text = take_string(path_r)
    var p = path::Path.new(text.to_view())
    var md = fs::metadata(&p)
    if(md is Result.Err) {
        return Result.Err<vector<u8>, UpdateError>(take_error_fs_metadata(md))
    }
    var meta = take_fs_metadata(md)
    if(meta.len as u64 > max_bytes) {
        return Result.Err<vector<u8>, UpdateError>(
            UpdateError.TooLarge(max_bytes, meta.len as u64))
    }
    var bytes_r = fs::read(&p)
    if(bytes_r is Result.Err) {
        return Result.Err<vector<u8>, UpdateError>(take_error_fs_bytes(bytes_r))
    }
    var bytes = take_fs_bytes(bytes_r)
    if(bytes.size() as u64 > max_bytes) {
        return Result.Err<vector<u8>, UpdateError>(
            UpdateError.TooLarge(max_bytes, bytes.size() as u64))
    }
    return Result.Ok<vector<u8>, UpdateError>(bytes)
}

/// Fetch a small UTF-8 document such as a manifest.
@retained public func <T : DownloadTransport> fetch_text(transport : &mut T, url : string_view, max_bytes : u64) : Result<string, UpdateError> {
    var fetched = transport.fetch(url, max_bytes)
    if(fetched is Result.Err) {
        return Result.Err<string, UpdateError>(take_error_bytes(fetched))
    }
    var bytes = take_bytes(fetched)
    var view = unsafe(string_view(bytes.data() as *char, bytes.size()))
    var made = std::try_from_utf8(view)
    if(made is Result.Err) {
        return Result.Err<string, UpdateError>(take_error_utf8(made))
    }
    return Result.Ok<string, UpdateError>(take_utf8(made))
}

func ascii_hex_value(c : char) : int {
    if(c >= '0' && c <= '9') { return (c as int) - ('0' as int) }
    if(c >= 'a' && c <= 'f') { return (c as int) - ('a' as int) + 10 }
    if(c >= 'A' && c <= 'F') { return (c as int) - ('A' as int) + 10 }
    return -1
}

@retained
protected func hex_equal_ignore_case(a : string_view, b : string_view) : bool {
    if(a.size() != b.size()) { return false }
    var i : size_t = 0u
    while(i < a.size()) {
        var av = ascii_hex_value(a.at(i))
        var bv = ascii_hex_value(b.at(i))
        if(av < 0 || bv < 0 || av != bv) { return false }
        i = i + 1u
    }
    return true
}

@retained
protected func sha256_hex(bytes : &[u8]) : Result<string, UpdateError> {
    var digest = crypto::sha256(bytes)
    var view = unsafe(std::span<u8>(&raw mut digest[0], 32u))
    var hex = encoding::hex_encode(view)
    if(hex is Result.Err) {
        return Result.Err<string, UpdateError>(UpdateError.OutOfMemory())
    }
    return Result.Ok<string, UpdateError>(take_encoding(hex))
}

@retained
protected func temp_path_for(dest : string_view) : string {
    var base = string(dest)
    base.append_view(".part")
    if(!fs::exists(&path::Path.new(base.to_view()))) {
        return base
    }
    var i : int = 1
    var suffix_limit : int = 100
    while(i < suffix_limit) {
        var candidate = string(dest)
        candidate.append_view(".part-")
        candidate.append_integer(i as bigint)
        if(!fs::exists(&path::Path.new(candidate.to_view()))) {
            return candidate
        }
        i = i + 1
    }
    return base
}

@retained
protected func existing_matches(dest : string_view, expected_size : u64, expected_sha : string_view) : bool {
    var p = path::Path.new(dest)
    var md = fs::metadata(&p)
    if(md is Result.Err) { return false }
    var meta = take_fs_metadata(md)
    if((meta.len as u64) != expected_size) { return false }
    var bytes_r = fs::read(&p)
    if(bytes_r is Result.Err) { return false }
    var bytes = take_fs_bytes(bytes_r)
    var hash_r = sha256_hex(bytes.as_span())
    if(hash_r is Result.Err) { return false }
    var actual = take_string(hash_r)
    return hex_equal_ignore_case(actual.to_view(), expected_sha)
}

/// Download, verify size + SHA-256, then install at `dest`.
///
/// The payload is first written to a sibling `*.part*` file and renamed into
/// place only after both checks pass, so `dest` never contains an unverified
/// partial download. Existing identical files are reused. The caller must have
/// authenticated the manifest with `verify_manifest`/`decide` first; this
/// function verifies payload integrity, not feed authenticity.
@retained public func <T : DownloadTransport> download(transport : &mut T, manifest : &UpdateManifest,
                                             dest : string_view, max_bytes : u64) : Result<DownloadReceipt, UpdateError> {
    if(manifest.size > max_bytes) {
        return Result.Err<DownloadReceipt, UpdateError>(
            UpdateError.TooLarge(max_bytes, manifest.size))
    }
    if(existing_matches(dest, manifest.size, manifest.sha256.to_view())) {
        return Result.Ok<DownloadReceipt, UpdateError>(DownloadReceipt {
            path : string(dest),
            size : manifest.size,
            sha256 : manifest.sha256.copy(),
            reused : true
        })
    }
    var fetched = transport.fetch(manifest.url.to_view(), max_bytes)
    if(fetched is Result.Err) {
        return Result.Err<DownloadReceipt, UpdateError>(take_error_bytes(fetched))
    }
    var bytes = take_bytes(fetched)
    if(bytes.size() as u64 != manifest.size) {
        return Result.Err<DownloadReceipt, UpdateError>(
            UpdateError.SizeMismatch(manifest.size, bytes.size() as u64))
    }
    var hash_r = sha256_hex(bytes.as_span())
    if(hash_r is Result.Err) {
        return Result.Err<DownloadReceipt, UpdateError>(take_error_string(hash_r))
    }
    var actual_sha = take_string(hash_r)
    if(!hex_equal_ignore_case(actual_sha.to_view(), manifest.sha256.to_view())) {
        return Result.Err<DownloadReceipt, UpdateError>(
            UpdateError.HashMismatch(manifest.sha256.copy(), actual_sha.copy()))
    }

    var tmp = temp_path_for(dest)
    var tmp_path = path::Path.new(tmp.to_view())
    var wrote = fs::write(&tmp_path, bytes.as_span())
    if(wrote is Result.Err) {
        var _ = fs::remove_file(&tmp_path)
        return Result.Err<DownloadReceipt, UpdateError>(take_fs_unit_error(wrote))
    }
    var dest_path = path::Path.new(dest)
    var moved = fs::move_path(&tmp_path, &dest_path)
    if(moved is Result.Err) {
        var _ = fs::remove_file(&tmp_path)
        return Result.Err<DownloadReceipt, UpdateError>(take_fs_unit_error(moved))
    }
    return Result.Ok<DownloadReceipt, UpdateError>(DownloadReceipt {
        path : string(dest),
        size : manifest.size,
        sha256 : actual_sha,
        reused : false
    })
}

} // namespace update_feed
