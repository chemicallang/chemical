# P8.2b — signed update feed, crash reporting, and diagnostics bundles

**State:** `review` · **Date:** 2026-12-11 · **Commit:** `4f2c3df3e` · **Tag:** `ui-P8.2b`
**Libraries:** `lang/libs/update_feed`, `lang/libs/update_feed_http`,
`lang/libs/diagnostics`
**Probes:** `lang/tests/update_feed`, `lang/tests/diagnostics`
**Driver:** `scripts/ui-p82b-test.sh`

The libraries are named `update_feed`/`diagnostics` rather than `ui_*`: they
are application infrastructure, not view/widget code, and do not import the UI
view builder. This keeps the UI panic/view lint domain focused without
disabling any rule.

This packet is opt-in and uncommitted. It does not claim final release
validation: P8.1 TCC/PSS/full-frame budgets, public `ui-examples` promotion,
comparison, and Windows/macOS/WASM packaging remain open.

## 1. What is real

- Ed25519 verification is a real OpenSSL 3 `EVP_DigestVerify` call over a
  documented canonical payload. The Linux C helper is
  `lang/libs/update_feed/native/ed25519_openssl.c`; the raw 32-byte public key
  and 64-byte detached signature are passed directly to `libcrypto`.
- The test driver generates a fresh Ed25519 key with `openssl genpkey`, signs
  canonical bytes with `openssl pkeyutl -sign -rawin`, and records whether
  OpenSSL itself verifies the same bytes. There is no symmetric MAC or
  hard-coded secret.
- `file://` download reads real local bytes, checks size and SHA-256, writes a
  sibling `*.part*` file, and renames it into place. A second identical download
  is reused. Failure leaves no destination file.
- `update_feed_http` performs a real HTTP GET through the production
  `http::Client`; the driver serves a payload from a loopback Python HTTP server
  and compares the downloaded bytes.
- The diagnostics probe launches its own process, raises `SIGSEGV`, and the
  installed handler writes a real bundle (`exit 139`). `SIGFPE` and `SIGILL` are
  covered the same way (136/132).
- The non-crash report is written by the same code and tested with real
  metadata/log/state/screenshot files.

No fabricated signature, download, backtrace, or crash output is used.

## 2. Manifest contract and signed bytes

A manifest is exactly 11 JSON fields; unknown fields are rejected:

```json
{
  "schema": 1,
  "app_id": "ui_settings",
  "channel": "stable",
  "version": "1.2.0",
  "min_version": "1.0.0",
  "notes": "P8.2b evidence manifest with \"quoted\" text and unicode é",
  "url": "file:///tmp/p82b_evidence/payload.bin",
  "size": 24,
  "sha256": "…",
  "published_at": "2026-12-11T20:00:00Z",
  "signature": "…"
}
```

The detached Ed25519 signature covers **canonical payload bytes**, not the
manifest file bytes. Canonical bytes are UTF-8 JSON with keys in this exact
order, no whitespace, no trailing newline, and `signature` excluded:

```json
{"schema":1,"app_id":"ui_settings","channel":"stable","version":"1.2.0","min_version":"1.0.0","notes":"P8.2b evidence manifest with \"quoted\" text and unicode é","url":"file:///tmp/p82b_evidence/payload.bin","size":24,"sha256":"…","published_at":"2026-12-11T20:00:00Z"}
```

Strings use standard JSON escaping (`"`, `\`, `\b`, `\f`, `\n`, `\r`, `\t`,
other controls as `\u00XX`; `/` is not escaped; non-ASCII bytes are emitted
unchanged). `schema`/`size` are base-10 integers without leading zeros.
`update_feed::canonical_payload` rebuilds exactly these bytes, so a feed may
pretty-print or reorder the JSON file without changing the signature. The
actual sample bytes, key, and signature are in
`sample-canonical.json`, `sample-manifest.json`, `sample-public-key.txt`, and
`sample-signature.txt`; `openssl pkeyutl -verify` prints
`Signature Verified Successfully`.

### Key generation and signing (exact)

```bash
openssl genpkey -algorithm ED25519 -out feed.pem
openssl pkey -in feed.pem -pubout -out feed.pub
openssl pkey -in feed.pem -pubout -outform DER | tail -c 32 | xxd -p -c 64
openssl pkeyutl -sign -inkey feed.pem -rawin -in sample-canonical.json -out feed.sig
openssl pkeyutl -verify -pubin -inkey feed.pub -rawin \
    -in sample-canonical.json -sigfile feed.sig
```

The private key exists only in the temporary test directory and is never
committed.

## 3. Public APIs

### `update_feed`

```chemical
public struct UpdateManifest { schema; app_id; channel; version; min_version;
                               notes; url; size; sha256; published_at; signature }
public struct UpdatePolicy { app_id; channel; public_key; current_version;
                             max_manifest_bytes; max_download_bytes }
public variant UpdateDecision { Available(manifest); UpToDate(current, available);
                                Incompatible(current, min_version) }
public struct DownloadReceipt { path; size; sha256; reused }
public interface DownloadTransport { fetch(&mut self, url, max_bytes) }

public func parse_manifest(text : string_view) : Result<UpdateManifest, UpdateError>
public func canonical_payload(m : &UpdateManifest) : Result<string, UpdateError>
public func parse_public_key_hex(text : string_view) : Result<vector<u8>, UpdateError>
public func policy_make(app_id, channel, public_key : &[u8], current_version)
                       : Result<UpdatePolicy, UpdateError>
public func verify_ed25519(public_key : &[u8], message : &[u8], signature : &[u8])
                          : Result<bool, UpdateError>
public func verify_manifest_signature(m : &UpdateManifest, public_key : &[u8])
                                     : Result<Unit, UpdateError>
public func verify_manifest(m : &UpdateManifest, policy : &UpdatePolicy)
                           : Result<Unit, UpdateError>
public func decide(m : &UpdateManifest, policy : &UpdatePolicy)
                  : Result<UpdateDecision, UpdateError>
public func check_manifest(text : string_view, policy : &UpdatePolicy)
                          : Result<UpdateDecision, UpdateError>
public func compare_versions(a : string_view, b : string_view) : Result<int, UpdateError>
public func file_transport() : FileTransportHandle
public func fetch_file_url(url : string_view, max_bytes : u64)
                          : Result<vector<u8>, UpdateError>
public func <T : DownloadTransport> fetch_text(transport, url, max_bytes)
                      : Result<string, UpdateError>
public func <T : DownloadTransport> download(transport, manifest, dest, max_bytes)
                      : Result<DownloadReceipt, UpdateError>
public func <T : DownloadTransport> download_checked(transport, manifest_text, policy, dest)
                      : Result<DownloadReceipt, UpdateError>
```

`UpdatePolicy.public_key` is a 32-byte raw key. `compare_versions` accepts
`MAJOR.MINOR.PATCH[-prerelease][+build]` only; numeric core parts have no
leading zero, prerelease identifiers follow SemVer 2.0.0 (numeric identifiers
compare numerically, numeric sorts before alphanumeric, shorter equal prefix is
smaller), build metadata is ignored, and no range operators are accepted.
`check_manifest` enforces schema 1, signature, app id, channel,
`current_version >= min_version`, and newer-version classification.

### `update_feed_http`

```chemical
public struct HttpTransport { /* owned http::Client */ }
public func http_transport() : HttpTransport
public func HttpTransport.set_max_body(&mut self, max_bytes : u64)
impl update_feed::DownloadTransport for HttpTransport
```

HTTPS uses the normal system CA bundle and hostname verification in
`http::Client`; HTTP status must be 2xx and the body must be in memory.

### `diagnostics`

```chemical
public struct DiagnosticsConfig { app_id; app_version; backend; target;
                                  bundle_root; max_log_bytes; max_state_bytes;
                                  screenshot_path }
public variant DiagnosticsError { NotConfigured; AlreadyConfigured; InvalidConfig;
                                  Unsupported; TooLarge; Io; OutOfMemory }
public struct BundlePaths { dir; metadata_json; backtrace_txt; logs_txt;
                            state_json; readme_txt; screenshot_png; has_screenshot }
public func configure(cfg : &DiagnosticsConfig) : Result<Unit, DiagnosticsError>
public func install_crash_handler() : Result<string, DiagnosticsError>   // Linux
public func report_error(error_kind : string_view, message : string_view)
                        : Result<BundlePaths, DiagnosticsError>
public func record_log(line : string_view)
public func record_state(json : string_view)
public func is_configured() : bool
public func is_crash_handler_installed() : bool
```

Defaults: 16 KiB log/state rings (hard caps 64 KiB), 8 MiB screenshot cap.
`install_crash_handler` pre-creates `crash-<pid>-<epoch>/`, copies the optional
screenshot, pre-opens the directory fd, warms `backtrace`, and installs
`SIGSEGV`/`SIGFPE`/`SIGILL`. The handler writes `metadata.json`,
`backtrace.txt` (64 raw addresses), `logs.txt`, `state.json`, and the
pre-created `README.txt` using `openat`/`write`/`_exit`, then exits with
`128 + signal`.

Non-Linux targets and non-Linux Ed25519 return typed `Unsupported` /
`CryptoUnsupported`; no fake implementation is compiled.

## 4. Exact test commands

```bash
scripts/ui-p82b-test.sh --tcc
scripts/ui-p82b-test.sh --llvm
scripts/ui-p82b-test.sh --both
scripts/ui-p82b-test.sh --both --asan
scripts/ui-test.sh --tcc --filter p82b
scripts/ui-test.sh --llvm --filter p82b
scripts/ui-test.sh --tcc --filter '*'
scripts/ui-test.sh --llvm --filter '*'
scripts/ui-lint.sh
scripts/ui-lint.sh --fixtures
scripts/ui-api-index.sh --check
scripts/ui-catalog.sh --check
scripts/ui-docs-check.sh --full
scripts/ui-verify.sh --self-test
scripts/build.sh --tcc
scripts/build.sh --llvm
```

Logs are in this directory. `--both` runs 47 assertions per backend (94
total); `--asan` adds 3. The driver checks:

- canonical bytes match the bytes OpenSSL signed;
- `available` / `up_to_date` / `min_version incompatible` decisions;
- tampered manifest, wrong key, app mismatch, channel mismatch, and unknown
  field rejection;
- real `file://` download + byte comparison + reuse flag, plus the one-call
  `download_checked` path (authenticate + classify + download);
- hash mismatch rejection with no destination left;
- a genuinely signed manifest with a dishonest `size` rejected by size check;
- signed but unsupported URL produces typed `UnsupportedUrl`;
- prerelease ordering (`2.0.0-beta.2 > beta.1`, `< beta.10`);
- real loopback HTTP download and byte comparison;
- non-crash report files/JSON/log/state/screenshot;
- child-process `SIGSEGV` exit 139 with non-empty metadata/backtrace/log/state/
  README/screenshot, plus real `SIGFPE`/`SIGILL` bundles (136/132) and signal
  metadata on both backends.

### Observed results

- `--both`: `P8.2b PASS=94 FAIL=0` (47 per backend).
- `--both --asan`: `P8.2b PASS=97 FAIL=0`; ASAN logs clean. The crash-signal
  path is intentionally not run under ASAN because ASan owns `SIGSEGV` and
  replaces the diagnostics handler; the non-crash report and update download
  are ASAN-exercised.
- `ui-lint.sh`: pass (0 findings); fixtures pass.
- `ui-api-index.sh --check`, `ui-catalog.sh --check`, `ui-docs-check.sh --full`,
  `ui-verify.sh --self-test`: see logs.

### Full UI `*` note

Both full `scripts/ui-test.sh --filter '*'` runs stop at
`text_pipeline FAIL png` in this checkout. The isolated
`--filter text_pipeline` and `--filter core` runs pass TCC+LLVM (logs:
`ui-text-pipeline-tcc.log`, `ui-text-pipeline-llvm.log`, `ui-core-tcc.log`,
`ui-core-llvm.log`). `ui_tests` does not import `update_feed` or `diagnostics`,
so this is a pre-existing suite-order PNG issue, not a P8.2b regression; no
full-suite pass is claimed.

## 5. Bundle contents (real)

`bundle-contents.txt` contains the exact tree and file bodies from a probe run:

```text
crash-<pid>-<epoch>/backtrace.txt
crash-<pid>-<epoch>/logs.txt
crash-<pid>-<epoch>/metadata.json
crash-<pid>-<epoch>/README.txt
crash-<pid>-<epoch>/screenshot.png
crash-<pid>-<epoch>/state.json
report-<pid>-<epoch>-<seq>/logs.txt
report-<pid>-<epoch>-<seq>/metadata.json
report-<pid>-<epoch>-<seq>/README.txt
report-<pid>-<epoch>-<seq>/screenshot.png
report-<pid>-<epoch>-<seq>/state.json
```

Crash metadata example:

```json
{"schema":1,"kind":"crash","app_id":"ui_chat","version":"2.1.0","backend":"tcc","target":"linux-x86_64","exe":"/tmp/diagnostics_probe","pid":644735,"timestamp_unix":1797007974,"signal":11}
```

Non-crash metadata additionally carries `timestamp_iso`, `error_kind`,
`message`, and `screenshot`. The crash backtrace is raw return addresses (for
example `[0] 0x5c552b`) and can be resolved later with
`addr2line -e <exe> 0x…`; no symbolization is claimed inside the handler.

## 6. Size impact

The four example apps are **not** wired to `update_feed` or `diagnostics`, so
their binaries and the TCCCompiler size are unchanged by this packet. Only apps
that import the new libraries pay for them:

| Probe | TCC (stripped, bytes) | LLVM (stripped, bytes) |
|-------|----------------------:|-----------------------:|
| `update_feed_probe` (includes `update_feed_http`) | 5,148,944 | 2,216,792 |
| `diagnostics_probe` | 1,883,360 | 470,048 |

Link dependencies: `update_feed` on Linux links `libcrypto` (OpenSSL 3) and
compiles one small C helper; `update_feed_http` additionally pulls
`http`/`tls`/`net`; `diagnostics` uses only `std`, `cstd`, `fs`, `path`,
`environment`, and `datetime`. Apps that do not import these libraries are not
affected.

`uapi`/binary sizes are debug_quick probes, not release app budgets. No budget
or golden files were changed.

## 7. Limits and non-claims

- Ed25519 and signal crash bundles are Linux-only. Windows/macOS/WASM return
  typed `Unsupported` / `CryptoUnsupported`; no SDK/runtime was available.
- The legacy `crashsave` handler prints through `fprintf` and runs `popen(addr2line)`; this packet does not reuse those paths. The diagnostics handler is best-effort async-signal-safe: `write`/`openat`/`close`/
  `_exit` and stack buffers are used, and `backtrace` is warmed at install, but
  strict POSIX async-signal-safety of glibc `backtrace` is not claimed.
- No symbolization, minidump, core dump, retry queue, or network upload.
- Diagnostics configuration is thread-local; configure/install on the crashing
  thread (normally the UI/main thread).
- Bundle sizes are bounded by 64 KiB log/state rings, 64 frames, and 8 MiB
  screenshots; no unbounded collection.
- The local HTTP test is loopback Python; public-network HTTPS was not exercised
  in this packet. The atomic download temp path is a sibling chosen by an
  existence check and is not a multi-user security boundary; the payload hash
  is still verified before rename.
- The four examples were not integrated, so no app size delta or release budget
  claim is made. P8.1 blockers (TCC/PSS/full-frame budgets, public promotion,
  comparison, final validation) remain open.
