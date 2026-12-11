// P8.2b optional HTTP(S) download transport.
//
// This lives in its own library so `update_feed` (and apps that only check a
// manifest) do not link the HTTP/TLS stack. It is a real client transport: the
// body is read through the production `http::Client`, bounded before copying,
// and HTTP status 2xx is required.
public namespace update_feed_http {

using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public struct HttpTransport {
    internal var client : http::Client

    @constructor
    func constructor() {
        return HttpTransport { client : http::Client() }
    }

    /// Set the client's body ceiling as well as the transport's own check.
    public func set_max_body(&mut self, max_bytes : u64) {
        self.client.max_body_len = max_bytes as usize
    }
}

func take_response(r : Result<http::Response, http::HttpError>) : http::Response {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_response(r : Result<http::Response, http::HttpError>) : update_feed::UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return update_feed::UpdateError.Io(string(e.message()))
}

impl update_feed::DownloadTransport for HttpTransport {
    func fetch(&mut self, url : string_view, max_bytes : u64) : Result<vector<u8>, update_feed::UpdateError> {
        if(max_bytes < self.client.max_body_len as u64) {
            self.client.max_body_len = max_bytes as usize
        }
        var response = self.client.get_view(&url)
        if(response is Result.Err) {
            return Result.Err<vector<u8>, update_feed::UpdateError>(take_error_response(response))
        }
        var resp = take_response(response)
        if(resp.status < 200u16 || resp.status >= 300u16) {
            var msg = string("HTTP status ")
            msg.append_uinteger(resp.status as ubigint)
            return Result.Err<vector<u8>, update_feed::UpdateError>(update_feed::UpdateError.Io(msg))
        }
        var body = resp.body.data()
        var bytes : std::span<u8>
        switch(body) {
            Some(value) => { bytes = value }
            None() => {
                return Result.Err<vector<u8>, update_feed::UpdateError>(
                    update_feed::UpdateError.Io(string("HTTP response has no in-memory body")))
            }
        }
        if(bytes.size() as u64 > max_bytes) {
            return Result.Err<vector<u8>, update_feed::UpdateError>(
                update_feed::UpdateError.TooLarge(max_bytes, bytes.size() as u64))
        }
        var out = vector<u8>()
        if(!out.try_reserve(bytes.size())) {
            return Result.Err<vector<u8>, update_feed::UpdateError>(update_feed::UpdateError.OutOfMemory())
        }
        var i : size_t = 0u
        while(i < bytes.size()) {
            out.push(unsafe(*bytes.at(i)))
            i = i + 1u
        }
        return Result.Ok<vector<u8>, update_feed::UpdateError>(out)
    }
}

/// Construct an HTTP(S) transport. HTTPS uses the system CA bundle and the
/// normal hostname verification path in `http::Client`.
public func http_transport() : HttpTransport {
    return HttpTransport()
}

} // namespace update_feed_http
