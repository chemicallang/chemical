// ============================================================================
// Sessions: the in-memory store's idle timeout
// ============================================================================
// `SessionStore.set_ttl` is documented for BOTH stores ("Both expire:
// set_ttl(seconds) drops a session whose record has not been written for
// that long"), and `sweep_expired`'s contract says expiry is checked on
// every load. The durable store enforces that in `refresh`; the in-memory
// store must enforce it in `load` too — otherwise `make()` + `set_ttl(n)`
// silently serves sessions forever, and the cookie stays a credential that
// never expires, which is the exact failure set_ttl exists to prevent.
//
// Run with ./scripts/test.sh --tcc --server
// ============================================================================
using std::Option;
using std::string;
using std::string_view;

@test
public func SES_in_memory_store_expires_sessions_on_load(env : &mut TestEnv) {
    var store = web::SessionStore.make()
    store.set_ttl(1)
    var session = store.create()
    store.set(&session, "user", "ada")
    var cookie = string("session=")
    cookie.append_string(&session.id)
    var req = http::request(string_view("GET"), string_view("/"))
    req.with_header(string_view("Cookie"), cookie.to_view())

    var fresh = store.load(&req)
    if(fresh is Option.None) {
        env.error("a just-written session should load")
        return
    }

    // Longer than the TTL plus a whole epoch-second boundary, so the check
    // below is expired under any alignment of the wall clock.
    std::concurrent.sleep_ms(2100u)

    var stale = store.load(&req)
    if(stale is Option.Some) {
        env.error("an in-memory session past its TTL must not load")
    }
}
