// ===== HTTP bodies =====
//
// Two distinct shapes, because the two directions are different problems:
//
//   * a request body is a *reader* the framework fills from the socket, so the
//     handler can consume it without ever touching a descriptor;
//   * a response body is a *payload* the framework writes, which may be memory
//     or a file on disk.
//
// Neither touches the connection. That is what lets `Handler` be a plain
// `(Request) => Response` callback with no raw pointer and no lifetime in its
// signature.
public namespace http {

using std::Result;
using std::Option;

/// One step of a streaming response: the next payload, or `None` when the
/// stream is finished.
///
/// The encoder pulls one piece at a time and writes it before asking for the
/// next, so a producer may block between pieces (that is how an SSE endpoint
/// waits for its next event) without buffering the stream. It is given no
/// connection, no pointer and no lifetime: it can only hand bytes back, which
/// is what keeps `Stream` a safe body in a safe `Response`.
public type StreamProducer = std::function<() => std::Option<std::string>>

/// A response payload. Every variant but `Stream` is self-describing (the
/// encoder can compute `Content-Length`); a `Stream` is produced while it is
/// written, so it is chunked for an HTTP/1.1 peer instead (close-delimited for
/// HTTP/1.0, which has no chunked coding).
public variant ResponseBody {
    Empty()
    Bytes(data : std::vector<u8>)
    Text(text : std::string)
    File(file : fs::File, len : u64)
    /// Bytes the response does **not** own: a frozen site bundle, a prebuilt
    /// response, a static table. The encoder writes them straight from the view,
    /// so answering a 100 KB asset costs no allocation and no `memcpy` — the copy
    /// used to be the largest per-request cost for immutable assets.
    ///
    /// Constructing one is an assertion that the bytes outlive the response being
    /// written (a process-lifetime build, which is what `StaticSite`/`Bundle` are),
    /// so it is the `unsafe` path; use `Text`/`Bytes` when in doubt.
    View(view : std::string_view)
    /// A payload produced incrementally, one piece per call (SSE, a log tail, a
    /// long download). `next` returns the next piece or `None` to finish; the
    /// encoder writes each non-empty piece as one HTTP/1.1 chunk and stops
    /// calling `next` as soon as a write fails, so a stream ends with the
    /// connection. An empty piece is ignored (a zero-size chunk would end the
    /// body early), so a producer that has nothing to say yet returns a
    /// non-empty keep-alive/comment instead of `""`.
    Stream(next : StreamProducer)

    public func size(&self) : u64 {
        switch(self) {
            Empty() => { return 0u }
            Bytes(d) => { return d.size() as u64 }
            Text(t) => { return t.size() as u64 }
            File(_, len) => { return len }
            View(v) => { return v.size() as u64 }
            // Unknown until it is written; the head carries no Content-Length.
            Stream(_) => { return 0u }
            default => { return 0u }
        }
    }

    /// True when the payload is produced while it is written: its length is
    /// unknown up front, so the encoder must not send `Content-Length` and must
    /// not reuse the connection afterwards.
    public func is_stream(&self) : bool {
        switch(self) {
            Stream(_) => { return true }
            default => { return false }
        }
    }

    /// True when the payload is borrowed (`View`): nothing was copied to own it.
    public func is_view(&self) : bool {
        switch(self) {
            View(_) => { return true }
            default => { return false }
        }
    }

    public func is_empty(&self) : bool {
        // A stream has no length yet, so it is never "empty": skipping it would
        // drop the whole body.
        switch(self) {
            Stream(_) => { return false }
            default => { return self.size() == 0u }
        }
    }

    /// The payload as text, when it lives in memory.
    public func text(&self) : Option<std::string_view> {
        switch(self) {
            Text(t) => { return Option.Some<std::string_view>(t.to_view()) }
            Bytes(d) => { return Option.Some<std::string_view>(unsafe(std::string_view(d.data() as *char, d.size()))) }
            View(v) => { return Option.Some<std::string_view>(v) }
            default => { return Option.None<std::string_view>() }
        }
    }

    /// The payload as bytes, when it lives in memory.
    public func data(&self) : Option<std::span<'self, u8>> {
        switch(self) {
            Bytes(d) => { return Option.Some<std::span<'self, u8>>(d.as_span()) }
            Text(t) => { return Option.Some<std::span<'self, u8>>(unsafe(std::span<u8>(t.data() as *u8, t.size()))) }
            View(v) => { return Option.Some<std::span<'self, u8>>(v.as_bytes()) }
            default => { return Option.None<std::span<'self, u8>>() }
        }
    }
}

/// Builders keep handler bodies short: `http.Response.text_view(200, v)`.
public func (b: &ResponseBody) is_text() : bool {
    switch(b) {
        Text(_) => { return true }
        default => { return false }
    }
}

/// A request payload, fully buffered by the framework before dispatch, bounded
/// by `ServerConfig.max_body_bytes`. It is a reader: reading consumes.
public struct RequestBody {
    internal var buf : net::Buffer
    internal var total : size_t

    @constructor
    func constructor() {
        return RequestBody {
            buf : net::Buffer(),
            total : 0u
        }
    }

    /// Bytes the client sent (before any consumption).
    public func size(&self) : size_t { return self.total }

    /// Bytes still unread.
    public func remaining(&self) : size_t { return self.buf.len() }

    public func is_empty(&self) : bool { return self.buf.len() == 0u }

    /// The unread bytes, without consuming them.
    public func view(&self) : std::span<'self, u8> { return self.buf.view() }

    /// The unread bytes interpreted as text (no UTF-8 validation; use
    /// `read_to_string` when you need a checked `string`).
    public func text(&self) : std::string_view {
        var v = self.buf.view()
        return unsafe(std::string_view(v.data() as *char, v.size()))
    }

    public func read(&mut self, out : &mut [u8]) : Result<size_t, std::io::IoError> {
        var avail = self.buf.len()
        if(avail == 0u) { return Result.Ok(0 as size_t) }
        var take = avail
        if(out.size() < take) { take = out.size() }
        if(take > 0u) {
            unsafe { memcpy(out.data(), self.buf.as_ptr(), take) }
            self.buf.consume(take)
        }
        return Result.Ok(take)
    }

    public func read_exact(&mut self, out : &mut [u8]) : Result<std::Unit, std::io::IoError> {
        if(self.buf.len() < out.size()) {
            return Result.Err(std::io::IoError.Kind(std::io::IoErrorKind::UnexpectedEof()))
        }
        var r = self.read(out)
        if(r is Result.Err) { return Result.Err(std::io::IoError.Kind(std::io::IoErrorKind::Other())) }
        return Result.Ok(std::Unit { })
    }

    public func read_to_end(&mut self, out : &mut std::vector<u8>) : Result<size_t, std::io::IoError> {
        var taken = self.buf.take()
        var n = taken.size()
        var i : size_t = 0
        while(i < n) {
            if(!out.try_push(taken.at(i))) {
                return Result.Err(std::io::IoError.Kind(std::io::IoErrorKind::OutOfMemory()))
            }
            i += 1
        }
        return Result.Ok(n)
    }

    /// Consume the rest of the body as an owned string. The bytes are copied
    /// verbatim; callers that require valid UTF-8 should validate the result.
    public func read_to_string(&mut self) : Result<std::string, std::io::IoError> {
        var out = std::string()
        var view = self.buf.view()
        var text = unsafe(std::string_view(view.data() as *char, view.size()))
        out.append_view(&text)
        self.buf.consume(view.size())
        return Result.Ok(out)
    }

    /// Replace the buffered body with `text`. Public because a test, a fixture or
    /// an embedder that already holds the bytes must be able to hand them to a
    /// handler; a server fills the body through `append` below.
    public func set_text(&mut self, text : std::string_view) {
        self.buf = net::Buffer()
        self.buf.append(text.as_bytes())
        self.total = text.size()
    }

    /// Replace the buffered body with `data`.
    public func set_bytes(&mut self, data : &[u8]) {
        self.buf = net::Buffer()
        self.buf.append(data)
        self.total = data.size()
    }

    /// Framework-side append. Not part of the handler-facing API.
    func append(&mut self, data : &[u8]) {
        self.buf.append(data)
        self.total += data.size()
    }

    /// Append raw bytes. Not part of the handler-facing API.
    func append_raw(&mut self, src : *u8, n : usize) {
        unsafe {
            self.buf.append_bytes(src, n)
            self.total += n
        }
    }

    func reserve_hint(&mut self, n : usize) {
        self.buf.reserve(n)
    }

    /// Move the remaining bytes out, leaving the body empty.
    func take_all(&mut self) : std::vector<u8> {
        return self.buf.take()
    }
}

} // namespace http
