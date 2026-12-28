# update_feed_http — optional HTTP(S) download transport

This separate library implements `update_feed::DownloadTransport` with the
production `http::Client`:

```chemical
var transport = update_feed_http::http_transport()
transport.set_max_body(64u * 1024u * 1024u)
var receipt = update_feed::download(&mut transport, &verified_manifest, dest, max_bytes)
```

HTTPS uses the normal system CA bundle and hostname verification. HTTP status
must be 2xx and the response must be an in-memory body; the transport copies it
only after the caller-supplied byte ceiling check.

It is separate so apps that only verify a manifest (`update_feed`) do not link
`http`/`tls`/`net`.
