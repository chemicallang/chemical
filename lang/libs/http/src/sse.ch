// ===== Server-Sent Events =====
//
// `text/event-stream` is a line protocol, not a document: an event is a set of
// `field: value` lines terminated by a blank line, `data` may repeat (the
// client joins the lines with '\n'), and a line starting with ':' is a comment
// (the heartbeat that keeps a proxy from closing an idle stream).
//
// These helpers own the wire format so an endpoint writes events instead of
// hand-rolling field lines and escaping. The transport is the streaming body
// (body.ch): the producer returns one formatted event per call, and the encoder
// writes it as its own chunk, so an event reaches the peer when it is produced.
public namespace http {

using std::Option;
using std::string;
using std::string_view;

/// One `text/event-stream` event.
///
/// ```chemical
/// var ev = SseEvent.make("line one\nline two")
/// ev.with_event("message").with_id("42")
/// var wire = ev.to_wire()
/// ```
///
/// `data` is the payload; `event` names the type the browser dispatches
/// (`message` when empty); `id` sets the `Last-Event-ID` a reconnecting client
/// sends back; `retry_ms` is the reconnection delay (`0` omits it).
public struct SseEvent {
    public var id : string
    public var event : string
    public var data : string
    public var retry_ms : int

    @make
    public func make(data : string_view) : SseEvent {
        var d = string()
        d.append_view(&data)
        return SseEvent {
            id : string(),
            event : string(),
            data : d,
            retry_ms : 0
        }
    }

    /// Set the event id (chainable).
    public func with_id(&mut self, id : string_view) : &mut SseEvent {
        self.id.clear()
        self.id.append_view(&id)
        return self
    }

    /// Set the event type (chainable).
    public func with_event(&mut self, event : string_view) : &mut SseEvent {
        self.event.clear()
        self.event.append_view(&event)
        return self
    }

    /// Set the reconnection delay in milliseconds; `0` omits the field
    /// (chainable).
    public func with_retry(&mut self, ms : int) : &mut SseEvent {
        self.retry_ms = ms
        return self
    }

    /// Append this event's wire form to `out`: the `id`/`event`/`retry` fields
    /// when set, one `data:` line per line of the payload, and the blank line
    /// that ends the event.
    public func format_into(&self, out : &mut string) {
        append_sse_field(out, string_view("id"), self.id.to_view())
        append_sse_field(out, string_view("event"), self.event.to_view())
        if(self.retry_ms > 0) {
            out.append_view("retry: ")
            out.append_uinteger(self.retry_ms as ubigint)
            out.append('\n')
        }
        append_sse_data(out, self.data.to_view())
        out.append('\n')
    }

    /// This event as a fresh wire string, ready to hand to a stream producer.
    public func to_wire(&self) : string {
        var out = string()
        self.format_into(&mut out)
        return out
    }
}

/// Append one `name: value` line, or nothing when `value` is empty. CR/LF in
/// the value becomes a space: a field is one line by definition, and a value
/// taken from a request must not be able to inject another field or end the
/// event early.
func append_sse_field(out : &mut string, name : string_view, value : string_view) {
    if(value.empty()) { return }
    out.append_view(&name)
    out.append_view(": ")
    var i : ubigint = 0
    while(i < value.size()) {
        var c = value.at(i)
        if(c == '\r' || c == '\n') {
            out.append(' ')
        } else {
            out.append(c)
        }
        i = i + 1
    }
    out.append('\n')
}

/// Append one `data:` line per line of `data` (CRLF, CR and LF all end a line,
/// as the event-stream format says), so a multi-line payload survives and the
/// client reconstructs it by joining the lines with '\n'.
func append_sse_data(out : &mut string, data : string_view) {
    if(data.empty()) {
        out.append_view("data:\n")
        return
    }
    var start : ubigint = 0
    var i : ubigint = 0
    while(i < data.size()) {
        var c = data.at(i)
        if(c == '\r' || c == '\n') {
            var line = data.subview(start, i)
            out.append_view("data: ")
            out.append_view(&line)
            out.append('\n')
            if(c == '\r' && i + 1u < data.size() && data.at(i + 1u) == '\n') { i = i + 1u }
            start = i + 1u
        }
        i = i + 1u
    }
    if(start < data.size()) {
        var line = data.subview(start, data.size())
        out.append_view("data: ")
        out.append_view(&line)
        out.append('\n')
    } else {
        // The payload ended with a line terminator, so its final line is empty.
        // The client strips exactly one trailing '\n' when it dispatches, so that
        // empty line is what makes a trailing newline survive the round trip.
        out.append_view("data:\n")
    }
}

/// A comment event (`: text\n\n`). Every client ignores it, but it puts bytes
/// on an idle connection, which is what keeps a proxy or an idle timeout from
/// closing a quiet stream. Return one from a producer that has nothing to send
/// yet instead of blocking forever.
public func sse_comment(text : string_view) : string {
    var out = string()
    out.append_view(": ")
    // A comment is one line too: CR/LF would end it and start a field line.
    var i : ubigint = 0
    while(i < text.size()) {
        var c = text.at(i)
        if(c == '\r' || c == '\n') {
            out.append(' ')
        } else {
            out.append(c)
        }
        i = i + 1
    }
    out.append('\n')
    out.append('\n')
    return out
}

/// An SSE response: `Content-Type: text/event-stream`, `Cache-Control:
/// no-cache`, `X-Accel-Buffering: no` (a buffering proxy would hold every event
/// until the stream ended), and a streaming body over `producer`.
///
/// `producer` returns one formatted event per call (`SseEvent.to_wire`,
/// `sse_comment`) and `None` to end. Each event is written as its own chunk as
/// soon as it is returned, so it reaches the client immediately. `web::App`
/// never gzips a stream, and a `Set-Cookie` from the session is in the head
/// that precedes the first event.
///
/// One stream occupies one worker thread for its whole life (a producer that
/// blocks waiting for events keeps that worker). That is the same cost as any
/// other long request; see `lang/docs/web-stack-production.md` §"Concurrency".
public func sse_response(producer : StreamProducer) : Response {
    var res = Response()
    res.status = 200u
    res.set_header_view("Content-Type", "text/event-stream; charset=utf-8")
    res.set_header_view("Cache-Control", "no-cache")
    res.set_header_view("X-Accel-Buffering", "no")
    res.body = ResponseBody.Stream(producer)
    return res
}

} // namespace http
