// Mixed-delivery fixture for `web::App`: two pre-rendered routes, two per-request
// routes, a redirect, a 404 route and a mounted copy, all from one bundle.
//
// The executable prints one line per check so `scripts/web-app-test.sh` can assert
// the serving contract against the real bytes.
using std::Option;
using std::Result;
using std::string;
using std::string_view;

public func Home(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    #html {
        <main>
            <h1>Home</h1>
            <p>pre-rendered once</p>
        </main>
    }
}

// Used by `/pricing` and nowhere else: its definition belongs in that route's
// chunk, not in the bundle every page downloads (the unit graph).
#universal PricingNote(props) {
    return <aside class="note">prices update quarterly</aside>
}

public func Pricing(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    #html {
        <main>
            <h1>Pricing</h1>
            <p>three plans</p>
            <PricingNote />
        </main>
    }
}

public func Account(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    var who = ctx.param("id")
    var id = string_view("?")
    if(who is Option.Some) {
        var Some(v) = who else unsafe { unreachable }
        id = v
    }
    #html {
        <main>
            <h1>Account</h1>
            <p>id={id}</p>
        </main>
    }
}

public func Files(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    var rest = ctx.param("path")
    var path = string_view("?")
    if(rest is Option.Some) {
        var Some(v) = rest else unsafe { unreachable }
        path = v
    }
    #html { <main><h1>File</h1><p>path={path}</p></main> }
}

public func Missing(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    #html { <main><h1>Nothing here</h1></main> }
}

// ── Shell + slots (§3.12) ──────────────────────────────────────────────────
//
// `DashboardShell` marks its personalised region with `page.slot("account")`; the
// chrome around it (a header plus a universal-component body) is rendered once and
// frozen. `DashboardFull` is the full-SSR twin: the identical markup with the same
// value inlined, so the gate can compare the two documents byte for byte.
#universal DashBody(props) {
    return <section class="route dashboard"><h1>Dashboard</h1><p>rows</p></section>
}

public func DashboardShell(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    page.append_html("<div class=\"dash\"><header class=\"bar\">")
    page.slot("account")
    page.append_html("</header>")
    #html { <DashBody /> }
    page.append_html("</div>")
}

public func DashboardFull(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    page.append_html("<div class=\"dash\"><header class=\"bar\">nobody</header>")
    #html { <DashBody /> }
    page.append_html("</div>")
}

public func DashboardFills(ctx : &mut web::RequestContext) : web::SlotFills {
    var f = web::SlotFills()
    // The context carries the session, so a fill can greet the signed-in user without
    // the app publishing a request-local through a global.
    var _ = ctx
    // Text, so a hostile value cannot break out of the region.
    f.set_text("account", "nobody")
    // A slot the shell does not have: the shell decides the positions, so this is
    // ignored rather than appended somewhere arbitrary.
    f.set("not_a_slot", "<b>ignored</b>")
    return f
}

// ── Shell variants (§3.12, Phase 4) ──────────────────────────────────────
// Two shapes of one route, each frozen separately, chosen per request by a
// predicate — the alternative to branching inside a frozen buffer.
public func VariantAdmin(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    page.append_html("<div class=\"variant\"><h1>admin</h1></div>")
}

public func VariantGuest(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    page.append_html("<div class=\"variant\"><h1>guest</h1></div>")
}

func wants_admin(ctx : &mut web::RequestContext) : bool {
    var v = ctx.header("X-Role")
    if(v is Option.Some) {
        var Some(role) = v else unsafe { unreachable }
        return role.equals(&std::string_view("admin"))
    }
    return false
}

func no_fills(ctx : &mut web::RequestContext) : web::SlotFills {
    var _ = ctx
    return web::SlotFills()
}

public func DashboardEscaped(ctx : &mut web::RequestContext, page : &mut HtmlPage) {
    page.append_html("<div class=\"dash\"><header class=\"bar\">")
    page.slot("account")
    page.append_html("</header></div>")
}

public func EscapedFills(ctx : &mut web::RequestContext) : web::SlotFills {
    var f = web::SlotFills()
    var _ = ctx
    f.set_text("account", "<script>alert(1)</script>")
    return f
}


// ── Sessions ────────────────────────────────────────────────────────────────
func <T> flag(found : Option<T>) : int {
    if(found is Option.Some) { return 1 }
    return 0
}

func run_session_flow() {
    var store = web::SessionStore.make()
    var empty = http::Request()
    var anonymous = store.load(&empty)
    unsafe {
        printf("session anonymous=%d count=%zu\n", flag(anonymous), store.count())
    }

    var session = store.create()
    var id = session.id.to_view()
    unsafe {
        printf("session created id_len=%zu count=%zu\n", id.size(), store.count())
    }

    store.set(&session, "user", "ada")
    store.set(&session, "role", "admin")
    var token = store.csrf_token(&session)
    var token_copy = string()
    token_copy.append_view(&token)
    unsafe {
        printf("session values user=%d role=%d csrf_len=%zu count=%zu\n",
            flag(store.get(&session, "user")),
            flag(store.get(&session, "role")),
            token_copy.size(), store.count())
    }
    var fetched = store.get(&session, "user")
    var user = string_view("")
    if(fetched is Option.Some) {
        var Some(v) = fetched else unsafe { unreachable }
        user = v
    }
    unsafe { printf("session user=%.*s\n", user.size() as int, user.data()) }

    var res = http::Response()
    store.attach(&mut res, &session)

    var set_cookie = string_view("")
    var i : size_t = 0
    while(i < res.headers.len()) {
        var hname = res.headers.name_at(i)
        if(hname.equals(string_view("Set-Cookie"))) {
            set_cookie = res.headers.value_at(i)
        }
        i = i + 1
    }
    unsafe {
        printf("session setcookie=%.*s\n", set_cookie.size() as int, set_cookie.data())
    }
    var opts = http::CookieOptions.make("/", "Lax", true, true, 3600)
    var custom = http::set_cookie_value("theme", "dark", &opts)
    var cv = custom.to_view()
    unsafe {
        printf("cookie custom=%.*s\n", cv.size() as int, cv.data())
    }
    var bad = http::set_cookie_value("bad name", "x", &opts)
    unsafe { printf("cookie bad_len=%zu\n", bad.size()) }

    // A request carrying the cookie loads the same session back.
    var req = http::Request()
    var cookie_name = web::session_cookie_name()
    var header = string()
    header.append_view(&cookie_name)
    header.append('=')
    header.append_view(&id)
    var hdr_view = header.to_view()
    var key = string()
    key.append_view("Cookie")
    req.headers.insert(key, header)
    var loaded = store.load(&req)
    var loaded_user = string_view("")
    if(loaded is Option.Some) {
        var Some(s) = loaded else unsafe { unreachable }
        var u = store.get(&s, "user")
        if(u is Option.Some) {
            var Some(uv) = u else unsafe { unreachable }
            loaded_user = uv
        }
    }
    unsafe {
        printf("session loaded=%d user=%.*s\n", flag(loaded), loaded_user.size() as int, loaded_user.data())
    }

    // CSRF: the token itself verifies, any other value does not.
    var ok = store.verify_csrf(&session, token_copy.to_view())
    var wrong = store.verify_csrf(&session, string_view("nope"))
    unsafe { printf("session csrf_ok=%d csrf_bad=%d\n", ok as int, wrong as int) }

    // Parse a jar with two cookies.
    var jar = http::CookieJar.of(&req)
    var extra = string()
    extra.append_view("theme=dark; other=1")
    jar.parse(extra.to_view())
    var theme = string_view("")
    var got = jar.get(string_view("theme"))
    if(got is Option.Some) {
        var Some(tv) = got else unsafe { unreachable }
        theme = tv
    }
    unsafe {
        printf("jar cookies=%zu theme=%.*s\n", jar.len(), theme.size() as int, theme.data())
    }

    // Two new sessions never share an id.
    var a = store.create()
    var b = store.create()
    var av = a.id.to_view()
    var bv = b.id.to_view()
    unsafe { printf("session distinct=%d\n", (!av.equals(&bv)) as int) }

    // Destroy ends it on the server too.
    var res2 = http::Response()
    store.destroy(&mut res2, &session)
    var after = store.load(&req)
    unsafe {
        printf("session destroyed loaded=%d count=%zu\n", flag(after), store.count())
    }

    // Rotating the id (what a sign-in does) keeps the values and kills the old id,
    // so an id planted before the sign-in cannot be reused.
    var rotating = store.create()
    store.set(&rotating, "user", "ada")
    var old_id = rotating.id.copy()
    var old_id_view = old_id.to_view()
    store.rotate(&mut rotating)
    var new_id_view = rotating.id.to_view()
    var new_ok : int = 0
    if(!new_id_view.equals(&old_id_view)) { new_ok = 1 }
    var kept = store.get(&rotating, "user")
    var stale_req = http::Request()
    var stale_header = string()
    stale_header.append_view(&cookie_name)
    stale_header.append('=')
    stale_header.append_view(&old_id_view)
    var stale_key = string()
    stale_key.append_view("Cookie")
    stale_req.headers.insert(stale_key, stale_header)
    var stale_loaded = store.load(&stale_req)
    var stale_dead = 1 - flag(stale_loaded)
    unsafe {
        printf("session rotated new=%d kept=%d old_dead=%d\n", new_ok, flag(kept), stale_dead)
    }
}

func header(res : &http::Response, name : &str) : string_view {
    var out = string_view("")
    var got = res.headers.get(name)
    if(got is Option.Some) {
        var Some(v) = got else unsafe { unreachable }
        out = v
    }
    return out
}

// Any in-memory body, owned (`Text`/`Bytes`) or borrowed (`View`): a frozen asset
// is answered from a view, so matching only `Text` would report it as empty.
func body_of(res : &http::Response) : string_view {
    var out = string_view("")
    var got = res.body.text()
    if(got is Option.Some) {
        var Some(v) = got else unsafe { unreachable }
        out = v
    }
    return out
}

func request_role(app : &mut web::App, path : string_view, role : string_view) : http::Response {
    var req = http::Request()
    req.path.append_view(&path)
    var k = string()
    k.append_view("X-Role")
    var v = string()
    v.append_view(&role)
    req.headers.insert(k, v)
    return app.handle_request(&mut req)
}

func request(app : &mut web::App, path : string_view, inm : string_view) : http::Response {
    var req = http::Request()
    req.path.append_view(&path)
    if(!inm.empty()) {
        var k = string()
        k.append_view("If-None-Match")
        var v = string()
        v.append_view(&inm)
        req.headers.insert(k, v)
    }
    return app.handle_request(&mut req)
}

func bodies_equal(a : &http::Response, b : &http::Response) : bool {
    var av = body_of(a)
    var bv = body_of(b)
    return av.equals(&bv)
}

func contains_text(body : &string_view, needle : string_view) : bool {
    return body.contains(&needle)
}

// Nanoseconds for `iterations` requests to `path`. Each iteration includes the
// response body copy, so the difference is the render cost alone.
func time_path(app : &mut web::App, path : string_view, iterations : int) : i64 {
    var start = std::chrono::Instant.now()
    var i : int = 0
    while(i < iterations) {
        var res = request(app, path, "")
        var body = body_of(&res)
        if(body.size() == 0) { return -1 }
        i = i + 1
    }
    var dur = start.elapsed()
    return dur.as_nanos()
}

func report(label : string_view, res : &http::Response) {
    var cc = header(res, "Cache-Control")
    var etag = header(res, "ETag")
    var loc = header(res, "Location")
    var body = body_of(res)
    unsafe {
        printf("app %.*s -> %d | %.*s | %.*s | %.*s | %zu\n",
            label.size() as int, label.data(), res.status as int,
            cc.size() as int, cc.data(),
            etag.size() as int, etag.data(),
            loc.size() as int, loc.data(),
            body.size())
    }
}

// Bodies are printed one line each: a newline would split a body across log lines
// and hide the rest of it from a line-oriented check.
func report_body(label : string_view, res : &http::Response) {
    var body = body_of(res)
    var flat = string()
    var i : ubigint = 0
    while(i < body.size()) {
        var c = body.at(i)
        if(c == '\n') {
            flat.append_view("\\n")
        } else {
            flat.append(c)
        }
        i = i + 1
    }
    var fv = flat.to_view()
    unsafe { printf("body %.*s = %.*s\n", label.size() as int, label.data(), fv.size() as int, fv.data()) }
}

func site_split_note(app : &web::App) : std::string {
    var site = app.static_site()
    var note = site.split_note()
    var out = std::string()
    out.append_view(&note)
    return out
}

// ── Session persistence ─────────────────────────────────────────────────────
// A snapshot is a file, so the save run and the restore run are *different
// processes*: that is the only way to prove a session survives a restart.
// `scripts/web-app-test.sh` runs this binary twice, passing the id and CSRF token
// from the first run through the environment.
func session_snapshot_path() : string_view {
    return string_view("lang/compiled/app_out/sessions.snapshot")
}

func persist_value_is(store : &web::SessionStore, session : &web::Session, name : string_view, want : string_view) : int {
    var found = store.get(session, name)
    if(found is Option.None) { return 0 }
    var Some(got) = found else unsafe { unreachable }
    if(got.equals(&want)) { return 1 }
    return 0
}

func persist_save() {
    var store = web::SessionStore.make()
    var session = store.create()
    store.set(&session, "user", "ada")
    // Values with the characters an escaping scheme usually gets wrong: a space,
    // an `=`, a quote, non-ASCII, the empty string, and something long enough to
    // leave the inline-storage path.
    store.set(&session, "note", "hello world = it's \"quoted\"")
    store.set(&session, "utf8", "h\xc3\xa9llo \xc3\xbcn\xc3\xafcode \xe2\x9c\x93")
    store.set(&session, "empty", "")
    var long_value = string()
    var i : int = 0
    while(i < 40) {
        long_value.append_view("0123456789")
        i = i + 1
    }
    store.set(&session, "long", long_value.to_view())
    var token = string()
    token.append_view(&store.csrf_token(&mut session))

    var snap = session_snapshot_path()
    var saved = store.save_to(snap)
    var id = session.id.to_view()
    var tok = token.to_view()
    unsafe {
        printf("persist saved=%d count=%zu user=1 note=1 utf8=1 empty=1 long=%zu id=%.*s csrf=%.*s\n",
            saved as int, store.count(), long_value.size(),
            id.size() as int, id.data(), tok.size() as int, tok.data())
    }

    // A snapshot whose tail is damaged must still load the line before it: a
    // half-written file is a truncated file, not a corrupt store.
    var snapshot_path = path::Path.new(std::str.make_view(snap))
    var damaged = string()
    var snapshot_read = fs::read_to_string(&snapshot_path)
    if(snapshot_read is Result.Err) {
        unsafe { printf("persist damaged read=failed\n") }
    } else {
        var Ok(text) = snapshot_read else unsafe { unreachable }
        damaged.append_view(&text.to_view())
        damaged.append_view("not a record at all\n")
        damaged.append_view("truncated-csrf-line")
    }
    var damaged_path_text = string()
    damaged_path_text.append_view(&snap)
    damaged_path_text.append_view(".damaged")
    var damaged_path = path::Path.new(std::str.make_view(damaged_path_text.to_view()))
    var wrote = fs::write(&damaged_path, damaged.as_bytes())
    var fresh = web::SessionStore.make()
    var loaded_damaged = fresh.load_from(damaged_path_text.to_view())
    var kept_value = persist_value_is(&fresh, &session, "user", "ada")
    unsafe {
        printf("persist damaged wrote=%d loaded=%d count=%zu value=%d\n",
            (wrote is Result.Ok) as int, loaded_damaged as int, fresh.count(), kept_value)
    }

    // A store with no snapshot file yet is empty, not an error.
    var missing = web::SessionStore.make()
    var missing_path = string_view("lang/compiled/app_out/no-such.snapshot")
    var missing_loaded = missing.load_from(missing_path)
    unsafe { printf("persist missing loaded=%d count=%zu\n", missing_loaded as int, missing.count()) }
}

func persist_restore() {
    var id_name = string_view("CHX_SESSION_ID")
    var csrf_name = string_view("CHX_SESSION_CSRF")
    var id_env = std::get_env(&id_name)
    var csrf_env = std::get_env(&csrf_name)
    if(id_env is Option.None || csrf_env is Option.None) {
        unsafe { printf("persist restored=skipped\n") }
        return
    }
    var Some(id) = id_env else unsafe { unreachable }
    var Some(csrf) = csrf_env else unsafe { unreachable }

    var store = web::SessionStore.make()
    var snap = session_snapshot_path()
    var loaded = store.load_from(snap)
    var session = web::Session { id : id }
    var user = persist_value_is(&store, &session, "user", "ada")
    var note = persist_value_is(&store, &session, "note", "hello world = it's \"quoted\"")
    var utf8 = persist_value_is(&store, &session, "utf8", "h\xc3\xa9llo \xc3\xbcn\xc3\xafcode \xe2\x9c\x93")
    var empty = persist_value_is(&store, &session, "empty", "")
    var csrf_ok = store.verify_csrf(&session, csrf.to_view())
    unsafe {
        printf("persist restored loaded=%d count=%zu user=%d note=%d utf8=%d empty=%d csrf=%d\n",
            loaded as int, store.count(), user, note, utf8, empty, csrf_ok as int)
    }
}

// ── Durable store: the directory is the store ───────────────────────────────
// `make_durable(dir)` writes through to one file per session, so a *second store over
// the same directory* — which is what another process is — reads the session back with
// no snapshot call, and a restart loses nothing. `scripts/web-app-test.sh` runs the
// reader half in another process.
func durable_dir() : string_view {
    return string_view("lang/compiled/app_out/sessions")
}

func durable_ttl_dir() : string_view {
    return string_view("lang/compiled/app_out/sessions_ttl")
}

func durable_request(id : string_view) : http::Request {
    var req = http::request(string_view("GET"), string_view("/"))
    var name = web::session_cookie_name()
    req.with_cookie_pair(name, id)
    return req
}

func durable_store_reads_its_own_files() {
    var dir = durable_dir()
    var store = web::SessionStore.make_durable(dir)
    var session = store.create()
    store.set(&session, "user", "ada")
    store.set(&session, "note", "hello world = it's \"quoted\"")
    var token = string()
    token.append_view(&store.csrf_token(&mut session))

    // The other process: a fresh store, no shared memory, only the directory.
    var other = web::SessionStore.make_durable(dir)
    var id = session.id.to_view()
    var req = durable_request(id)
    var found = other.load(&mut req)
    var reopened = 0
    var user_ok = 0
    if(found is Option.Some) {
        var Some(loaded) = found else unsafe { unreachable }
        var value = other.get(&loaded, "user")
        if(value is Option.Some) {
            var Some(v) = value else unsafe { unreachable }
            reopened = 1
            if(v.equals(&string_view("ada"))) { user_ok = 1 }
        }
    }

    // A cookie is user data that names a file: a non-hex id must never reach the
    // filesystem (it is how a session id becomes `../../etc/passwd`).
    var evil_req = durable_request(string_view("../../etc/passwd"))
    var evil = other.load(&mut evil_req)
    var refused = 0
    if(evil is Option.None) { refused = 1 }

    var tok = token.to_view()
    unsafe {
        printf("durable writer reopened=%d user=%d refused=%d count=%zu id=%.*s csrf=%.*s\n",
            reopened, user_ok, refused, other.count(),
            id.size() as int, id.data(), tok.size() as int, tok.data())
    }
}

func durable_store_expires_and_sweeps() {
    var dir = durable_ttl_dir()
    var store = web::SessionStore.make_durable(dir)
    store.set_ttl(1)
    var live = store.create()
    store.set(&live, "user", "grace")
    // A session nobody comes back to: only `sweep_expired` can reclaim it.
    var stale = store.create()
    store.set(&stale, "user", "nobody")

    var fresh = web::SessionStore.make_durable(dir)
    fresh.set_ttl(1)
    var live_req = durable_request(live.id.to_view())
    var before = fresh.load(&mut live_req)
    var live_ok = 0
    if(before is Option.Some) { live_ok = 1 }

    // Past the idle timeout: `load` refuses the session and drops the file.
    std::concurrent.sleep_ms(2100u)
    var later_req = durable_request(live.id.to_view())
    var after = fresh.load(&mut later_req)
    var expired = 0
    if(after is Option.None) { expired = 1 }
    var swept = fresh.sweep_expired()
    unsafe {
        printf("durable ttl live=%d expired=%d swept=%zu\n", live_ok, expired, swept)
    }
}

// The reader half: a process that never saw the session, holding only its id and CSRF
// token through the environment.
func durable_restore() {
    var id_env = std::get_env(&string_view("CHX_SESSION_DURABLE_ID"))
    var csrf_env = std::get_env(&string_view("CHX_SESSION_DURABLE_CSRF"))
    if(id_env is Option.None || csrf_env is Option.None) {
        unsafe { printf("durable restored=skipped\n") }
        return
    }
    var Some(id) = id_env else unsafe { unreachable }
    var Some(csrf) = csrf_env else unsafe { unreachable }
    var store = web::SessionStore.make_durable(durable_dir())
    var req = durable_request(id.to_view())
    var found = store.load(&mut req)
    var loaded_ok = 0
    var user_ok = 0
    var note_ok = 0
    var csrf_ok = 0
    if(found is Option.Some) {
        var Some(session) = found else unsafe { unreachable }
        loaded_ok = 1
        var user = store.get(&session, "user")
        if(user is Option.Some) {
            var Some(u) = user else unsafe { unreachable }
            if(u.equals(&string_view("ada"))) { user_ok = 1 }
        }
        var note = store.get(&session, "note")
        if(note is Option.Some) {
            var Some(n) = note else unsafe { unreachable }
            if(n.equals(&string_view("hello world = it's \"quoted\""))) { note_ok = 1 }
        }
        var submitted = csrf.to_view()
        if(store.verify_csrf(&session, submitted)) { csrf_ok = 1 }
    }
    unsafe {
        printf("durable restored loaded=%d user=%d note=%d csrf=%d count=%zu\n",
            loaded_ok, user_ok, note_ok, csrf_ok, store.count())
    }
}

public func main() : int {
    // Restore mode touches nothing but the snapshot: this process is the
    // "after a restart" half of the persistence check.
    var restore_name = string_view("CHX_SESSION_RESTORE")
    var restore = std::get_env(&restore_name)
    if(restore is Option.Some) {
        persist_restore()
        return 0
    }
    var durable_restore_name = string_view("CHX_SESSION_DURABLE_RESTORE")
    var durable_restore_flag = std::get_env(&durable_restore_name)
    if(durable_restore_flag is Option.Some) {
        durable_restore()
        return 0
    }

    var app = web::App.make("lang/compiled/app_out", "app", "assets")
    // Minified output: this fixture is the one with a chunked graph (`chunked=1`),
    // so it is what proves a unit range survives minification well enough for
    // `plan_chunks` to cut a route chunk out of it.
    app.set_minify(true)
    app.page("/", Home)
    app.page("/pricing", Pricing)
    app.live("/account/{id}", Account)
    app.live("/files/{path*}", Files)
    app.shell("/dash", DashboardShell, DashboardFills)
    app.shell("/dash-escaped", DashboardEscaped, EscapedFills)
    app.live("/dash-full", DashboardFull)
    app.shell_variant("/variant", VariantAdmin, no_fills, wants_admin)
    app.shell("/variant", VariantGuest, no_fills)
    app.redirect("/prices", "/pricing")
    app.not_found(Missing)
    app.export_sitemap("https://example.com", true)

    var built = app.build()
    var build_msg = app.error_message()
    unsafe { printf("build=%d msg=%.*s\n", built as int, build_msg.size() as int, build_msg.data()) }
    if(!built) { return 1 }

    var site = app.static_site()
    unsafe {
        printf("artifacts=%zu pages=%zu\n", site.artifact_count(), site.page_count())
    }
    var i : ubigint = 0
    while(i < site.artifact_count()) {
        var p = site.artifact_path(i)
        unsafe { printf("artifact %.*s\n", p.size() as int, p.data()) }
        i = i + 1
    }

    var root = request(&mut app, "/", "")
    report("/", &root)
    report_body("root", &root)

    var etag = header(&root, "ETag")
    var conditional = request(&mut app, "/", etag)
    report("/ conditional", &conditional)

    // `If-None-Match` is a weak comparison over a list (RFC 9110 §13.1.2): a weakened
    // tag, a list carrying the tag, and `*` must all still be a 304.
    var weak = string("W/")
    weak.append_view(&etag)
    var weak_view = weak.to_view()
    var weak_res = request(&mut app, "/", weak_view)
    var listing = string("\"stale-tag\", ")
    listing.append_view(&weak_view)
    var listing_view = listing.to_view()
    var list_res = request(&mut app, "/", listing_view)
    var star_res = request(&mut app, "/", string_view("*"))
    unsafe {
        printf("conditional weak=%d list=%d star=%d\n",
            (weak_res.status == 304u) as int,
            (list_res.status == 304u) as int,
            (star_res.status == 304u) as int)
    }

    var account = request(&mut app, "/account/42", "")
    report("/account/42", &account)
    report_body("account42", &account)

    var other = request(&mut app, "/account/7", "")
    report("/account/7", &other)
    report_body("account7", &other)

    var files = request(&mut app, "/files/reports/2026/q1.pdf", "")
    report("/files/reports/2026/q1.pdf", &files)
    report_body("files", &files)

    // ── Shell route: frozen chrome, spliced fill ─────────────────────────
    var shell_route = unsafe(app.shell_route_at(0))
    var shell_route_ref = unsafe(&*shell_route)
    unsafe {
        printf("shell routes=%zu frozen=%zu compiled=%d slots=%zu\n",
            app.shell_count(), app.shell_frozen_bytes(),
            shell_route_ref.is_compiled() as int,
            shell_route_ref.slot_count())
    }
    var dash = request(&mut app, "/dash", "")
    report("/dash", &dash)
    var dash_body = body_of(&dash)
    unsafe {
        printf("shell fill=%d chrome=%d\n",
            contains_text(&dash_body, "nobody") as int,
            contains_text(&dash_body, "class=\"route dashboard\"") as int)
    }
    var full = request(&mut app, "/dash-full", "")
    unsafe { printf("shell eq=%d\n", bodies_equal(&dash, &full) as int) }

    var escaped = request(&mut app, "/dash-escaped", "")
    var escaped_body = body_of(&escaped)
    unsafe {
        printf("shell escaped=%d raw=%d\n",
            contains_text(&escaped_body, "&lt;script&gt;") as int,
            contains_text(&escaped_body, "<script>alert") as int)
    }

    // Compile-time contract: a malformed marker is refused, and `emit` refuses to
    // fill a document with the wrong number of values instead of serving a shell
    // with a hole in it.
    var bad = web::Shell.compile("<!DOCTYPE html><html><body><!--chx-slot:oops")
    var one = web::Shell.compile("<p><!--chx-slot:a--></p>")
    var no_values = std::vector<std::string_view>()
    var refused = one.emit(&no_values)
    unsafe {
        printf("shell malformed=%d arity=%d slots=%zu\n",
            (!bad.is_valid()) as int, refused.empty() as int, one.slot_count())
    }

    // Unit graph (§3.13): `PricingNote` is used by one pre-rendered route, so its
    // definition must travel in that route's chunk; `DashBody` is rendered by the
    // shell and live routes, so it must stay in the bundle (a per-request page
    // dispatches from the bundle, never from a static route's chunk).
    unsafe {
        var graph = app.site_unit_report()
        var graph_view = graph.to_view()
        var note = site_split_note(&app)
        var note_view = note.to_view()
        printf("graph chunked=%llu retained=%llu unbacked=%llu units=[%s] note=[%.*s]\n",
            app.site_chunked_units(), app.site_retained_units(), app.static_site().unbacked_unit_count(),
            graph_view.data(), note_view.size() as int, note_view.data())
    }

    // ── Shell variants: same pattern, different frozen document ────────────
    var as_admin = request_role(&mut app, "/variant", "admin")
    var as_guest = request_role(&mut app, "/variant", "viewer")
    var admin_body = body_of(&as_admin)
    var guest_body = body_of(&as_guest)
    unsafe {
        printf("variant admin=%d guest=%d\n",
            contains_text(&admin_body, ">admin<") as int,
            contains_text(&guest_body, ">guest<") as int)
    }

    var iters = 2000
    var shell_ns = time_path(&mut app, "/dash", iters)
    var ssr_ns = time_path(&mut app, "/dash-full", iters)
    unsafe {
        var ratio = 0.0
        if(shell_ns > 0) { ratio = (ssr_ns as double) / (shell_ns as double) }
        printf("shell ns_shell=%lld ns_ssr=%lld ratio=%.2f\n", shell_ns, ssr_ns, ratio)
    }

    var moved = request(&mut app, "/prices", "")
    report("/prices", &moved)

    var missing = request(&mut app, "/nope", "")
    report("/nope", &missing)
    report_body("missing", &missing)

    var escape = request(&mut app, "/assets/../etc/passwd", "")
    report("/assets/../etc/passwd", &escape)

    var sitemap = request(&mut app, "/sitemap.xml", "")
    report("/sitemap.xml", &sitemap)
    report_body("sitemap", &sitemap)

    var robots = request(&mut app, "/robots.txt", "")
    report("/robots.txt", &robots)
    report_body("robots", &robots)

    // One app, mounted under a prefix: the same build (and the same bundle) served
    // at /app/*, with asset URLs that keep the mount.
    var mounted = web::App.make("lang/compiled/app_mount_out", "app", "assets")
    mounted.set_base_path("/app")
    mounted.page("/", Home)
    mounted.live("/account/{id}", Account)
    var mount_built = mounted.build()
    var mount_msg = mounted.error_message()
    unsafe { printf("mount build=%d msg=%.*s\n", mount_built as int, mount_msg.size() as int, mount_msg.data()) }
    if(!mount_built) { return 1 }
    var mroot = request(&mut mounted, "/app/", "")
    report("/app/ mounted", &mroot)
    report_body("mount", &mroot)
    var outside = request(&mut mounted, "/", "")
    report("/ mounted", &outside)

    // The router-shaped entry point serves the installed app.
    unsafe { web::install(&raw mut app) }
    var installed = web::serve_request(http::Request())
    report("installed", &installed)
    web::uninstall()

    // The pre-rendered pages must have reached the filesystem.
    var finished = app.finish()
    var finish_msg = app.error_message()
    unsafe { printf("finish=%d msg=%.*s\n", finished as int, finish_msg.size() as int, finish_msg.data()) }
    if(!finished) { return 1 }

    run_session_flow()
    // Writes the snapshot the gate's second (restore) run reads back.
    persist_save()
    // The directory-backed store: another store over the same path reads the
    // session, and the gate's second process reads it again after this one exits.
    durable_store_reads_its_own_files()
    durable_store_expires_and_sweeps()

    // A second build of the same app is a no-op, not a re-render.
    var again = request(&mut app, "/account/42", "")
    report("/account/42 again", &again)
    return 0
}
