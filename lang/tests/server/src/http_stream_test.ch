// ============================================================================
// Streaming responses and Server-Sent Events
// ============================================================================
// A `ResponseBody.Stream` carries a producer the encoder drives one piece at a
// time. The properties that matter are behavioural, not structural, so every
// test below drives a real loopback connection:
//
//   - the first chunk is readable while the producer is still blocked (the
//     stream is not buffered until it ends);
//   - framing is HTTP/1.1 chunked (hex size, CRLF, payload, CRLF) and ends with
//     the zero chunk;
//   - a failed write stops the producer (the client closed the connection);
//   - HEAD writes the head and never invokes the producer;
//   - an SSE event formats its fields, splits multi-line data, and a comment is
//     a valid heartbeat;
//   - a stream returned by a `web::App` endpoint keeps its framing through
//     routing, the session cookie and the dynamic-gzip path (which must skip
//     it);
//   - a buffered response is framed exactly as before (Content-Length).
//
// Run with ./scripts/test.sh --tcc --server
// ============================================================================

using std::Option;
using std::Result;
using std::string;
using std::string_view;

const STREAM_HEADER_TIMEOUT : long = 2
// The endless producer's safety cap: a regression must fail an assertion, not
// hang the suite's join.
const STREAM_CAP : int = 300

// Nested generic argument lists (`Arc<Mutex<T>>`) followed by a comma trip the
// parser, so the shared cells are named once and the signatures stay flat.
type StreamGate = std::Arc<std::Mutex<bool>>
type StreamCounter = std::Arc<std::Mutex<int>>

func stream_addr(port : uint) : string {
    var out = string("127.0.0.1:")
    out.append_uinteger(port as ubigint)
    return out
}

// ── Shared cells ─────────────────────────────────────────────────────────────
// A producer outlives the handler that made it, so its state lives in an
// `Arc<Mutex<_>>` the test thread can also read: a plain captured local would
// be a copy the test could never observe.

func stream_counter_bump(c : &StreamCounter) : int {
    var guard = c.get().lock()
    var p = guard.get()
    *p = *p + 1
    return *p
}

func stream_counter_get(c : &StreamCounter) : int {
    var guard = c.get().lock()
    var p = guard.get()
    return *p
}

func stream_gate_is_open(g : &StreamGate) : bool {
    var guard = g.get().lock()
    var p = guard.get()
    return *p
}

func stream_gate_set(g : &StreamGate, want : bool) {
    var guard = g.get().lock()
    var p = guard.get()
    *p = want
}

// ── Raw socket harness ──────────────────────────────────────────────────────

// Read from `sock` until `marker` is in `acc` or the socket times out. `acc` is
// the whole conversation so far, so a marker split across TCP segments is still
// found, and a timeout returns false instead of blocking the suite.
func stream_read_until(sock : net::raw::Socket, marker : string_view, acc : *mut string, seconds : uint) : bool {
    unsafe {
        net::raw::set_recv_timeout(sock, seconds as long, 0)
        var chunk : [4096]u8
        while(true) {
            if(acc.contains(&marker)) { return true }
            var n = net::raw::recv_all(sock, &raw mut chunk[0], 4096u)
            if(n <= 0) { return acc.contains(&marker) }
            var piece = std::string_view(&chunk[0] as *char, n as size_t)
            acc.append_view(&piece)
        }
        return false
    }
}

func stream_dial(port : uint) : net::raw::Socket {
    unsafe {
        return net::raw::dial("127.0.0.1", port)
    }
}

func stream_send(sock : net::raw::Socket, raw : &string) {
    unsafe {
        net::raw::send_all(sock, raw.data(), raw.size() as int)
    }
}

func stream_close(sock : net::raw::Socket) {
    unsafe {
        net::raw::close_socket(sock)
    }
}

// ── Producers ───────────────────────────────────────────────────────────────

// Piece 1 goes out immediately; piece 2 waits for the gate the test opens only
// after it has read piece 1. A buffered encoder would send nothing until the
// gate opened, so reading piece 1 first is the proof of incremental delivery.
func stream_gated_response(gate : StreamGate, calls : StreamCounter) : http::Response {
    var producer : http::StreamProducer = |gate, calls|() => {
        var n = stream_counter_bump(&calls)
        if(n == 1) { return Option.Some<string>(string("one")) }
        if(n == 2) {
            var waited : int = 0
            while(!stream_gate_is_open(&gate) && waited < 600) {
                std::concurrent.sleep_ms(5)
                waited = waited + 1
            }
            return Option.Some<string>(string("two"))
        }
        return Option.None<string>()
    }
    var res = http::Response()
    res.body = http::ResponseBody.Stream(producer)
    return res
}

// An endless producer, bounded by `cap` so a regression cannot hang the join.
func stream_endless_response(calls : StreamCounter, cap : int) : http::Response {
    var producer : http::StreamProducer = |calls, cap|() => {
        var n = stream_counter_bump(&calls)
        if(n > cap) { return Option.None<string>() }
        std::concurrent.sleep_ms(10)
        return Option.Some<string>(string("tick"))
    }
    var res = http::Response()
    res.body = http::ResponseBody.Stream(producer)
    return res
}

func stream_probed_response(calls : StreamCounter) : http::Response {
    var producer : http::StreamProducer = |calls|() => {
        var _ = stream_counter_bump(&calls)
        return Option.Some<string>(string("never"))
    }
    var res = http::Response()
    res.body = http::ResponseBody.Stream(producer)
    return res
}

// A `web::App` endpoint: starts a session (so the head must carry Set-Cookie)
// and answers with two SSE events. `web::App.handle` runs the dynamic-gzip path
// for a client that accepts gzip; a stream must come out untouched.
func stream_app_endpoint(ctx : &mut web::RequestContext) : http::Response {
    var _ = ctx.csrf_token()
    var calls : StreamCounter = std::arc(std::new_mutex(0))
    var producer : http::StreamProducer = |calls|() => {
        var n = stream_counter_bump(&calls)
        if(n > 2) { return Option.None<string>() }
        var ev = http::SseEvent.make(string_view("hello"))
        ev.with_id(string_view("7"))
        ev.with_event(string_view("greeting"))
        var wire = ev.to_wire()
        return Option.Some<string>(wire)
    }
    return http::sse_response(producer)
}

// ===========================================================================
// 1. Chunked framing, read incrementally
// ===========================================================================
@test
@test.timeout(120000)
public func STREAM_chunked_framing_is_incremental(env : &mut TestEnv) {
    const PORT : uint = 19920u

    var cfg = server::ServerConfig()
    cfg.addr = stream_addr(PORT)
    cfg.header_timeout_secs = STREAM_HEADER_TIMEOUT
    var bound = server.Server.bind(cfg)
    if(bound is Result.Err) {
        env.error("could not bind 127.0.0.1:19920")
        return
    }
    var Ok(srv) = bound else unsafe { unreachable }
    var gate : StreamGate = std::arc(std::new_mutex(false))
    var calls : StreamCounter = std::arc(std::new_mutex(0))
    var gate_in_handler = gate.clone()
    var calls_in_handler = calls.clone()
    srv.router.add("GET", "/gated", |gate_in_handler, calls_in_handler|(req) => {
        return stream_gated_response(gate_in_handler.clone(), calls_in_handler.clone())
    })
    var stop = srv.handle()
    var thread = srv.serve_async()
    std::concurrent.sleep_ms(200u)

    var sock = stream_dial(PORT)
    if((sock as longlong) < 0) {
        env.error("could not connect to the gated server")
        stop.shutdown()
        thread.join()
        return
    }
    var req = string("GET /gated HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    stream_send(sock, &req)

    // The producer is blocked on the gate after its first piece, so only an
    // unbuffered encoder can have delivered this chunk already.
    var acc = string::empty_str()
    if(!stream_read_until(sock, string_view("3\r\none\r\n"), &raw mut acc, 2)) {
        var got = acc.to_view()
        env.error(`first chunk did not arrive while the producer was blocked, got: ${got}`)
        stream_gate_set(&gate, true)
        stream_close(sock)
        stop.shutdown()
        thread.join()
        return
    }
    var head = acc.to_view()
    if(!head.contains(string_view("Transfer-Encoding: chunked"))) {
        env.error("a streaming response must be chunked")
    }
    if(head.contains(string_view("Content-Length"))) {
        env.error("a streaming response must not carry Content-Length")
    }
    if(!head.contains(string_view("Connection: close"))) {
        env.error("a streaming response must close the connection")
    }

    stream_gate_set(&gate, true)
    if(!stream_read_until(sock, string_view("0\r\n\r\n"), &raw mut acc, 5)) {
        env.error("the stream did not end with the zero chunk")
    }
    var done = acc.to_view()
    if(!done.contains(string_view("3\r\ntwo\r\n"))) {
        env.error("the second piece was not framed as its own chunk")
    }
    stream_close(sock)

    stop.shutdown()
    thread.join()
}

// ===========================================================================
// 2. A failed write stops the producer
// ===========================================================================
@test
@test.timeout(120000)
public func STREAM_producer_stops_when_the_client_disconnects(env : &mut TestEnv) {
    const PORT : uint = 19921u

    var cfg = server::ServerConfig()
    cfg.addr = stream_addr(PORT)
    cfg.header_timeout_secs = STREAM_HEADER_TIMEOUT
    var bound = server.Server.bind(cfg)
    if(bound is Result.Err) {
        env.error("could not bind 127.0.0.1:19921")
        return
    }
    var Ok(srv) = bound else unsafe { unreachable }
    var calls : StreamCounter = std::arc(std::new_mutex(0))
    var calls_in_handler = calls.clone()
    srv.router.add("GET", "/endless", |calls_in_handler|(req) => {
        return stream_endless_response(calls_in_handler.clone(), STREAM_CAP)
    })
    var stop = srv.handle()
    var thread = srv.serve_async()
    std::concurrent.sleep_ms(200u)

    var sock = stream_dial(PORT)
    if((sock as longlong) < 0) {
        env.error("could not connect to the endless server")
        stop.shutdown()
        thread.join()
        return
    }
    var req = string("GET /endless HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    stream_send(sock, &req)

    var acc = string::empty_str()
    if(!stream_read_until(sock, string_view("tick"), &raw mut acc, 2)) {
        env.error("the endless stream produced no chunk to read")
    }
    // Hang up while the producer is still going.
    stream_close(sock)

    // The writes fail once the peer's close is seen: the count must settle well
    // below the cap instead of running it to the end.
    var settled = -1
    var waited : int = 0
    while(waited < 3000) {
        var before = stream_counter_get(&calls)
        std::concurrent.sleep_ms(200u)
        var after = stream_counter_get(&calls)
        if(before == after) {
            settled = after
            break
        }
        waited = waited + 200
    }
    if(settled < 0) {
        env.error("the producer never stopped after the client disconnected")
    } else if(settled >= STREAM_CAP) {
        var m = string("the producer ran to its cap (")
        m.append_uinteger(settled as ubigint)
        m.append_view(") instead of stopping on the failed write")
        unsafe(test_env::ffi::log_cstr(env, LogType.Error, m.data(), 0, 0))
    }

    stop.shutdown()
    thread.join()
}

// ===========================================================================
// 3. HEAD never invokes the producer
// ===========================================================================
@test
@test.timeout(120000)
public func STREAM_head_does_not_run_the_producer(env : &mut TestEnv) {
    const PORT : uint = 19922u

    var cfg = server::ServerConfig()
    cfg.addr = stream_addr(PORT)
    cfg.header_timeout_secs = STREAM_HEADER_TIMEOUT
    var bound = server.Server.bind(cfg)
    if(bound is Result.Err) {
        env.error("could not bind 127.0.0.1:19922")
        return
    }
    var Ok(srv) = bound else unsafe { unreachable }
    var calls : StreamCounter = std::arc(std::new_mutex(0))
    var calls_for_get = calls.clone()
    var calls_for_head = calls.clone()
    srv.router.add("GET", "/probe", |calls_for_get|(req) => {
        return stream_probed_response(calls_for_get.clone())
    })
    // The low-level router matches the method exactly (web::App maps HEAD onto
    // GET, http::server::web::Router does not), so HEAD needs its own route.
    srv.router.add("HEAD", "/probe", |calls_for_head|(req) => {
        return stream_probed_response(calls_for_head.clone())
    })
    var stop = srv.handle()
    var thread = srv.serve_async()
    std::concurrent.sleep_ms(200u)

    var sock = stream_dial(PORT)
    if((sock as longlong) < 0) {
        env.error("could not connect to the probe server")
        stop.shutdown()
        thread.join()
        return
    }
    var req = string("HEAD /probe HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    stream_send(sock, &req)
    var acc = string::empty_str()
    var _ = stream_read_until(sock, string_view("\r\n\r\n"), &raw mut acc, 2)
    if(!acc.starts_with(string_view("HTTP/1.1 200"))) {
        env.error("HEAD should still answer with the response head")
    }
    if(acc.contains(string_view("never"))) {
        env.error("HEAD wrote the stream body")
    }
    stream_close(sock)
    std::concurrent.sleep_ms(100u)

    if(stream_counter_get(&calls) != 0) {
        env.error("HEAD invoked the stream producer")
    }

    stop.shutdown()
    thread.join()
}

// ===========================================================================
// 4. SSE field formatting
// ===========================================================================
@test
public func STREAM_sse_event_formats_fields_and_multiline_data(env : &mut TestEnv) {
    var ev = http::SseEvent.make(string_view("line one\nline two"))
    ev.with_id(string_view("42"))
    ev.with_event(string_view("tick"))
    ev.with_retry(3000)
    var wire = ev.to_wire()
    var want = string_view("id: 42\nevent: tick\nretry: 3000\ndata: line one\ndata: line two\n\n")
    var wire_view = wire.to_view()
    if(!wire_view.equals(&want)) {
        var got = wire.to_view()
        env.error(`unexpected SSE wire form: ${got}`)
        return
    }

    // CRLF and a lone CR are line ends too, and the fields a request can feed
    // must not be able to inject a line.
    var crlf = http::SseEvent.make(string_view("a\r\nb\rc"))
    crlf.with_id(string_view("x\ny"))
    var crlf_wire = crlf.to_wire()
    var crlf_want = string_view("id: x y\ndata: a\ndata: b\ndata: c\n\n")
    var crlf_view = crlf_wire.to_view()
    if(!crlf_view.equals(&crlf_want)) {
        var got = crlf_wire.to_view()
        env.error(`CRLF handling or field injection guard is wrong: ${got}`)
    }

    // A trailing newline is part of the payload: the client strips one final
    // '\n' on dispatch, so the empty line after the terminator must be sent too.
    var trailing = http::SseEvent.make(string_view("ends\n"))
    var trailing_wire = trailing.to_wire()
    if(!trailing_wire.to_view().equals(&string_view("data: ends\ndata:\n\n"))) {
        var got = trailing_wire.to_view()
        env.error(`a trailing newline was lost from the SSE payload: ${got}`)
    }

    // A heartbeat is a comment: one line, ignored by the client, two newlines.
    var beat = http::sse_comment(string_view("ping"))
    var beat_view = beat.to_view()
    if(!beat_view.equals(&string_view(": ping\n\n"))) {
        env.error("a heartbeat must be a comment event")
    }
}

// ===========================================================================
// 5. A web::App endpoint can stream (routing + cookie + gzip path)
// ===========================================================================
@test
@test.timeout(120000)
public func STREAM_web_app_endpoint_streams_through_routing_cookie_and_gzip(env : &mut TestEnv) {
    const PORT : uint = 19923u

    var app = web::App.make("lang/tests/build/webapp-stream-out", "app", "assets")
    app.endpoint("GET", "/events", stream_app_endpoint)
    app.set_dynamic_gzip(true)
    if(!app.build()) {
        var why = app.error_message()
        env.error(`the streaming fixture app did not build: ${why}`)
        return
    }
    unsafe { web::install(&raw mut app) }

    var cfg = server::ServerConfig()
    cfg.addr = stream_addr(PORT)
    cfg.header_timeout_secs = STREAM_HEADER_TIMEOUT
    var bound = server.Server.bind(cfg)
    if(bound is Result.Err) {
        env.error("could not bind 127.0.0.1:19923")
        web::uninstall()
        return
    }
    var Ok(srv) = bound else unsafe { unreachable }
    srv.router.add("GET", "/:path*", ||(req) => web::serve_request(req))
    var stop = srv.handle()
    var thread = srv.serve_async()
    std::concurrent.sleep_ms(200u)

    var sock = stream_dial(PORT)
    if((sock as longlong) < 0) {
        env.error("could not connect to the app server")
        stop.shutdown()
        thread.join()
        web::uninstall()
        return
    }
    // Accept-Encoding: gzip puts the request on the dynamic-gzip path; the
    // stream must still come out uncompressed.
    var req = string("GET /events HTTP/1.1\r\nHost: 127.0.0.1\r\nAccept-Encoding: gzip\r\nConnection: close\r\n\r\n")
    stream_send(sock, &req)
    var acc = string::empty_str()
    var complete = stream_read_until(sock, string_view("0\r\n\r\n"), &raw mut acc, 5)
    stream_close(sock)

    var body = acc.to_view()
    if(!complete) {
        env.error("the app's stream did not terminate with the zero chunk")
    }
    if(!body.contains(string_view("HTTP/1.1 200"))) {
        env.error("the /events endpoint did not answer 200")
    }
    if(!body.contains(string_view("Content-Type: text/event-stream"))) {
        env.error("the endpoint lost its event-stream content type")
    }
    if(!body.contains(string_view("Transfer-Encoding: chunked"))) {
        env.error("the app's stream must be chunked")
    }
    if(body.contains(string_view("Content-Encoding: gzip"))) {
        env.error("a stream must never be gzipped")
    }
    if(!body.contains(string_view("Set-Cookie: session="))) {
        env.error("the session cookie must still be attached to a streaming response")
    }
    if(!body.contains(string_view("data: hello"))) {
        env.error("the formatted SSE event did not reach the peer")
    }

    stop.shutdown()
    thread.join()
    web::uninstall()
}

// ===========================================================================
// 6. A buffered response is unchanged
// ===========================================================================
@test
@test.timeout(120000)
public func STREAM_buffered_response_keeps_content_length(env : &mut TestEnv) {
    const PORT : uint = 19924u

    var cfg = server::ServerConfig()
    cfg.addr = stream_addr(PORT)
    cfg.header_timeout_secs = STREAM_HEADER_TIMEOUT
    var bound = server.Server.bind(cfg)
    if(bound is Result.Err) {
        env.error("could not bind 127.0.0.1:19924")
        return
    }
    var Ok(srv) = bound else unsafe { unreachable }
    srv.router.add("GET", "/plain", ||(req) => {
        return http::response_text(200u, "hello")
    })
    var stop = srv.handle()
    var thread = srv.serve_async()
    std::concurrent.sleep_ms(200u)

    var sock = stream_dial(PORT)
    if((sock as longlong) < 0) {
        env.error("could not connect to the plain server")
        stop.shutdown()
        thread.join()
        return
    }
    var req = string("GET /plain HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")
    stream_send(sock, &req)
    var acc = string::empty_str()
    var _ = stream_read_until(sock, string_view("hello"), &raw mut acc, 2)
    stream_close(sock)

    var body = acc.to_view()
    if(!body.contains(string_view("Content-Length: 5"))) {
        env.error("a buffered response must keep its exact Content-Length")
    }
    if(body.contains(string_view("Transfer-Encoding"))) {
        env.error("a buffered response must not be chunked")
    }
    if(!body.ends_with(string_view("hello"))) {
        env.error("the buffered body did not arrive intact")
    }

    stop.shutdown()
    thread.join()
}

// ===========================================================================
// 7. An HTTP/1.0 peer gets a close-delimited stream, not chunked
// ===========================================================================
// HTTP/1.0 has no chunked coding: framing a stream as chunks would hand the
// peer hex sizes as body bytes. The encoder writes the pieces raw and lets the
// close it already announced delimit the body.
@test
@test.timeout(120000)
public func STREAM_http_1_0_gets_a_close_delimited_body(env : &mut TestEnv) {
    const PORT : uint = 19925u

    var cfg = server::ServerConfig()
    cfg.addr = stream_addr(PORT)
    cfg.header_timeout_secs = STREAM_HEADER_TIMEOUT
    var bound = server.Server.bind(cfg)
    if(bound is Result.Err) {
        env.error("could not bind 127.0.0.1:19925")
        return
    }
    var Ok(srv) = bound else unsafe { unreachable }
    var gate : StreamGate = std::arc(std::new_mutex(true))
    var calls : StreamCounter = std::arc(std::new_mutex(0))
    var gate_in_handler = gate.clone()
    var calls_in_handler = calls.clone()
    srv.router.add("GET", "/legacy", |gate_in_handler, calls_in_handler|(req) => {
        return stream_gated_response(gate_in_handler.clone(), calls_in_handler.clone())
    })
    var stop = srv.handle()
    var thread = srv.serve_async()
    std::concurrent.sleep_ms(200u)

    var sock = stream_dial(PORT)
    if((sock as longlong) < 0) {
        env.error("could not connect to the legacy server")
        stop.shutdown()
        thread.join()
        return
    }
    var req = string("GET /legacy HTTP/1.0\r\nHost: 127.0.0.1\r\n\r\n")
    stream_send(sock, &req)
    var acc = string::empty_str()
    // The gate is never opened here: the producer gives up after its own 3 s cap,
    // so the read timeout must stay comfortably above that under parallel load.
    var _ = stream_read_until(sock, string_view("two"), &raw mut acc, 10)
    stream_close(sock)

    var body = acc.to_view()
    if(body.contains(string_view("Transfer-Encoding"))) {
        env.error("HTTP/1.0 has no chunked coding: the stream must not be chunked")
    }
    if(!body.contains(string_view("Connection: close"))) {
        env.error("a close-delimited stream must announce Connection: close")
    }
    if(!body.contains(string_view("one")) || !body.contains(string_view("two"))) {
        env.error("the raw pieces did not reach the HTTP/1.0 peer")
    }
    if(body.contains(string_view("3\r\n"))) {
        env.error("a chunk frame leaked into the HTTP/1.0 body")
    }

    stop.shutdown()
    thread.join()
}
