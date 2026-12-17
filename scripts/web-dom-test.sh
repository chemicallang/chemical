#!/usr/bin/env bash
# `dom` gate: browser code written in `client/*.ch`, compiled by `--web`'s client job
# and run against a real host API.
#
# The fixture (`lang/tests/web/fixtures/dom_client`) is one application, two jobs:
#   client pass — `shared` + `client` → JavaScript (typed `dom` calls)
#   server pass — `shared` + `server` + `src` → native executable
#
# The bundle is then executed by `scripts/js_backend/dom_harness.mjs`, which installs a
# small DOM, `localStorage` and `fetch` on `globalThis` and dispatches the clicks a
# page would deliver. That makes the check about the emitted JavaScript — handle
# plumbing, the `$fns` callback table, string marshalling — rather than about HTML.
#
#   ./scripts/web-dom-test.sh
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
cd "$root"

compiler="${CHX_COMPILER:-cmake-build-debug/TCCCompiler}"
[ -x "$compiler" ] || compiler="cmake-build-debug/TCCCompiler.exe"
if [ ! -x "$compiler" ]; then
    echo "web-dom-test: no compiler at cmake-build-debug/TCCCompiler (build it with ./scripts/build.sh --tcc)" >&2
    exit 1
fi
compiler="$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")"

fail=0
check() {
    if [ "$2" = "1" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1" >&2
        fail=1
    fi
}
file_has() { grep -qF -- "$2" "$1" 2>/dev/null && echo 1 || echo 0; }
# A client bundle is one `.mjs` per Chemical module (plus `index.mjs` and the
# runtime), so "the emitted JavaScript does X" is a property of the union of them.
bundle_has() {
    local dir="$1" needle="$2"
    grep -rqF --include='*.mjs' -- "$needle" "$dir" 2>/dev/null && echo 1 || echo 0
}
bundle_file() { ls "$1"/*.mjs 2>/dev/null | head -1; }

command -v node >/dev/null 2>&1 || {
    echo "web-dom-test: node is required to run the emitted bundle" >&2
    exit 1
}

out="lang/compiled/web-dom-gate"
rm -rf "$out"
mkdir -p "$out"
build_dir="$out/build"
log="$out/build.log"

echo "== two-job build of the dom fixture"
if "$compiler" lang/tests/web/fixtures/dom_client/chemical.mod --web \
        --build-dir "$build_dir" -o "$out/dom_client.exe" > "$log" 2>&1; then
    check "the two-job build succeeds" 1
else
    check "the two-job build succeeds" 0
    tail -20 "$log" >&2
fi
assets="$build_dir/web-client/assets"
check "the client job emits a JavaScript bundle" \
      "$([ -f "$assets/index.mjs" ] && [ -f "$assets/client.mjs" ] && [ -f "$assets/shared.mjs" ] && echo 1 || echo 0)"
check "the client job emits one module file per Chemical module" \
      "$([ -f "$assets/dom.mjs" ] && [ -f "$assets/std.mjs" ] && echo 1 || echo 0)"
check "the client job emits a source map per module" \
      "$([ -f "$assets/client.mjs.map" ] && [ -f "$assets/shared.mjs.map" ] && echo 1 || echo 0)"
check "every module links its own source map" \
      "$([ "$(grep -l 'sourceMappingURL=' "$assets"/*.mjs | wc -l)" = "$(ls "$assets"/*.mjs | grep -v 'runtime.mjs\|index.mjs\|boot.mjs' | wc -l)" ] && echo 1 || echo 0)"
check "the server job emits a native executable" \
      "$([ -x "$out/dom_client.exe" ] && echo 1 || echo 0)"

# The two jobs share `shared` and nothing else: the server's HTML must not appear in
# the client bundle, and the client's DOM calls must not appear in the server binary.
check "server-only code is absent from the client bundle" \
      "$([ "$(bundle_has "$assets" 'DOCTYPE html')" = "0" ] && echo 1 || echo 0)"
check "client-only code is absent from the server executable" \
      "$([ "$(file_has "$out/dom_client.exe" 'chx_dom_get_element_by_id')" = "0" ] && echo 1 || echo 0)"

echo "== server side"
server_out="$out/server.txt"
"$out/dom_client.exe" > "$server_out" 2>&1 || true
check "the server executable runs and renders the page" \
      "$([ "$(file_has "$server_out" 'server:')" = "1" ] && [ "$(file_has "$server_out" 'bytes of HTML')" = "1" ] && echo 1 || echo 0)"

echo "== client side: emitted JavaScript against a host DOM"
check "the emitted bundle resolves the shared rule through the JS backend" \
      "$(bundle_has "$assets" 'shared_next')"
check "the emitted bundle calls the dom host (not raw externs)" \
      "$([ "$(bundle_has "$assets" 'rt.dom.get_element_by_id')" = "1" ] && [ "$(bundle_has "$assets" 'chx_dom_get_element_by_id')" = "0" ] && echo 1 || echo 0)"
check "the emitted bundle registers its function table for host callbacks" \
      "$(bundle_has "$assets" 'rt.register_fns($fns)')"

harness_out="$out/harness.txt"
if node scripts/js_backend/dom_harness.mjs "$build_dir/web-client/assets" > "$harness_out" 2>&1; then
    check "the emitted bundle runs against the DOM harness" 1
else
    check "the emitted bundle runs against the DOM harness" 0
    tail -20 "$harness_out" >&2
fi

expected="$out/expected.txt"
cat > "$expected" <<'EOF'
dom found=1 missing=0
dom text=Hello dom role=card has=1
dom classes none=0 added=1 toggled=1 matches=1 closest=1 parent=1 kids=5 first=1 past_end=0 removed=0
dom qsa doc=2 element=2 texts=hi|Hello dom
dom classlist before=0 added=1 off=0 after_off=0 on=1 after_on=1 removed=0
dom style color=rgb(1, 2, 3) display_empty=1
dom rect x=12.5 y=20.5 w=100.0 h=40.0 top=20.5 right=112.5 bottom=60.5 left=12.5
dom value=typed
dom document title=dom harness root=html active=name
dom window w=1024 h=768 x=30 y=120
dom storage=dark removed=1
dom url origin=https://example.com path=/a/b q=7
dom url-relative survived=1 a=NONE
dom url-invalid survived=1 originlen=0 pathlen=0
dom location href=https://example.com/start?q=1#frag path=/start search=?q=1 hash=#frag origin=https://example.com
dom location nav path=/assigned search=?x=1 after_replace=/replaced
dom history before=2 after_ops=3
dom canvas surface=1
dom pointer x=10 y=20 button=0 id=1
dom current=count-button
dom click count=1
dom pointer x=10 y=20 button=0 id=1
dom current=count-button
dom click count=2
dom event doc=1
dom event win=1
dom fetch status=200 body={"ok":true,"url":"/api/ok"}
dom fetch-request status=200 body={"ok":true,"url":"/api/ok"}
dom timeout=1
dom clipboard=chemical clip
dom nav ops=assign(/assigned?x=1);replace(/replaced);push(/pushed);replace(/replaced-state);back;forward;go(-2)
dom request ops=POST /api/ok body=payload type=text/plain
dom raf t=16
dom canvas ops=save;fillRect(0,0,320,200);beginPath;moveTo(0,0);lineTo(320,200);stroke(rgb(255, 0, 0),2);restore;translate(4,6);setTransform(1,0,0,1,0,0);fillText(chemical,8,24);setPointerCapture(1)
dom style ops=set(color=rgb(1, 2, 3));set(display=block);remove(display)
dom-harness: done
EOF

# The harness prints `dom-harness: done` last; compare the program's lines exactly,
# so a silently-missing call (an empty tree walk, a dead callback) fails here.
grep -F 'dom ' "$harness_out" > "$out/actual.txt" 2>/dev/null || true
grep -F 'dom ' "$expected" > "$out/expected_dom.txt"
if diff -u "$out/expected_dom.txt" "$out/actual.txt" > "$out/diff.txt" 2>&1; then
    check "every dom call produced the expected result (document, element, event, fetch, storage, URL)" 1
else
    check "every dom call produced the expected result (document, element, event, fetch, storage, URL)" 0
    cat "$out/diff.txt" >&2
fi
check "the listener fired for both dispatched clicks" \
      "$([ "$(grep -c 'dom click count=' "$harness_out")" = "2" ] && echo 1 || echo 0)"
check "event.currentTarget names the listener's element on both dispatches" \
      "$([ "$(grep -c 'dom current=count-button' "$harness_out")" = "2" ] && echo 1 || echo 0)"
check "the fetch completion ran with the response body" \
      "$(file_has "$harness_out" 'dom fetch status=200 body={"ok":true,"url":"/api/ok"}')"
check "document.title/documentElement/activeElement read from the host" \
      "$(file_has "$harness_out" 'dom document title=dom harness root=html active=name')"
check "querySelectorAll copies the NodeList into an indexable vector (document + element)" \
      "$(file_has "$harness_out" 'dom qsa doc=2 element=2 texts=hi|Hello dom')"
check "classList add/contains/toggle/remove reach the host token set" \
      "$(file_has "$harness_out" 'dom classlist before=0 added=1 off=0 after_off=0 on=1 after_on=1 removed=0')"
check "style setProperty/getPropertyValue/removeProperty reach the host style object" \
      "$([ "$(file_has "$harness_out" 'dom style color=rgb(1, 2, 3) display_empty=1')" = "1" ] \
          && [ "$(file_has "$harness_out" 'dom style ops=set(color=rgb(1, 2, 3));set(display=block);remove(display)')" = "1" ] && echo 1 || echo 0)"
check "getBoundingClientRect copied all eight DOMRect fields" \
      "$(file_has "$harness_out" 'dom rect x=12.5 y=20.5 w=100.0 h=40.0 top=20.5 right=112.5 bottom=60.5 left=12.5')"
check "window.innerWidth/innerHeight/scrollX/scrollY read from the host" \
      "$(file_has "$harness_out" 'dom window w=1024 h=768 x=30 y=120')"
check "document listeners add and remove (one line for two dispatches)" \
      "$([ "$(grep -c 'dom event doc=1' "$harness_out")" = "1" ] && echo 1 || echo 0)"
check "window listeners add and remove (one line for two dispatches)" \
      "$([ "$(grep -c 'dom event win=1' "$harness_out")" = "1" ] && echo 1 || echo 0)"
check "a live window timer fires and a cleared one does not" \
      "$([ "$(grep -c 'dom timeout=1' "$harness_out")" = "1" ] && echo 1 || echo 0)"
check "window.requestAnimationFrame delivered the frame callback" \
      "$(file_has "$harness_out" 'dom raf t=16')"
check "navigator.clipboard.writeText reached the host with the text" \
      "$(file_has "$harness_out" 'dom clipboard=chemical clip')"
check "location getters and assign/replace reach the host" \
      "$([ "$(file_has "$harness_out" 'dom location href=https://example.com/start?q=1#frag path=/start search=?q=1 hash=#frag origin=https://example.com')" = "1" ] \
          && [ "$(file_has "$harness_out" 'dom location nav path=/assigned search=?x=1 after_replace=/replaced')" = "1" ] && echo 1 || echo 0)"
check "history push/replace/back/forward/go and length reach the host" \
      "$([ "$(file_has "$harness_out" 'dom history before=2 after_ops=3')" = "1" ] \
          && [ "$(file_has "$harness_out" 'dom nav ops=assign(/assigned?x=1);replace(/replaced);push(/pushed);replace(/replaced-state);back;forward;go(-2)')" = "1" ] && echo 1 || echo 0)"
check "fetchRequest sends method, body and content type" \
      "$(file_has "$harness_out" 'dom request ops=POST /api/ok body=payload type=text/plain')"

echo "== source map decodes to the client source"
if node scripts/js_backend/sourcemap_check.mjs "$build_dir/web-client/assets" main.ch on_click \
        > "$out/sourcemap.txt" 2>&1; then
    check "the source map points at the code that produced the dom listener" 1
else
    check "the source map points at the code that produced the dom listener" 0
    tail -10 "$out/sourcemap.txt" >&2
fi

# ── promise-based async: `await dom::fetchStatus(...)` ─────────────────────
# The second fixture's client entry point is an `async func` that awaits a host
# `fetch`. The emitted JavaScript must suspend on a real promise (not poll), and
# the bundle's `$run` must resolve only after the request settles.
echo "== promise-based async fetch (dom_async fixture)"
async_out="$out/async"
async_build="$async_out/build"
rm -rf "$async_out"
mkdir -p "$async_out"
if "$compiler" lang/tests/web/fixtures/dom_async/chemical.mod --web \
        --build-dir "$async_build" -o "$async_out/dom_async.exe" > "$async_out/build.log" 2>&1; then
    check "the async-fetch fixture builds (two jobs)" 1
else
    check "the async-fetch fixture builds (two jobs)" 0
    tail -20 "$async_out/build.log" >&2
fi
async_assets="$async_build/web-client/assets"
check "the async client bundle is an async function, not a poll loop" \
      "$([ "$(bundle_has "$async_assets" 'async () =>')" = "1" ] && [ "$(bundle_has "$async_assets" 'async.await')" = "0" ] && echo 1 || echo 0)"
check "the awaited fetch is a host promise, not a raw extern" \
      "$([ "$(bundle_has "$async_assets" 'rt.dom.fetch_status')" = "1" ] && [ "$(bundle_has "$async_assets" 'chx_dom_fetch_status')" = "0" ] && echo 1 || echo 0)"

async_harness="$async_out/harness.txt"
if node scripts/js_backend/dom_harness.mjs "$async_assets" > "$async_harness" 2>&1; then
    check "the async bundle runs against the DOM harness" 1
else
    check "the async bundle runs against the DOM harness" 0
    tail -20 "$async_harness" >&2
fi
echo "dom async ok=200" > "$async_out/expected.txt"
echo "dom async missing=404" >> "$async_out/expected.txt"
echo "dom async down=0" >> "$async_out/expected.txt"
echo "dom async request=200" >> "$async_out/expected.txt"
if diff -u "$async_out/expected.txt" <(grep -F 'dom async ' "$async_harness" 2>/dev/null || true) > "$async_out/diff.txt" 2>&1; then
    check "awaited fetches settled to 200, 404, 0 and the request form to 200" 1
else
    check "awaited fetches settled to 200, 404, 0 and the request form to 200" 0
    cat "$async_out/diff.txt" >&2
fi
check "the awaited request crossed with its method, body and content type" \
      "$(file_has "$async_harness" 'dom request ops=POST /api/ok body=payload type=text/plain')"

if [ "$fail" -ne 0 ]; then
    echo "web-dom-test: FAILED" >&2
    exit 1
fi
echo "web-dom-test: PASS (client/*.ch compiles to JS, typed dom runs against the host, async fetch awaits real promises)"
