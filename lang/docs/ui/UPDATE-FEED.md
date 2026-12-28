# update_feed — signed UI update manifests

`update_feed` is an opt-in library for checking a signed update feed and
installing a verified payload. It does not upload telemetry and does not run a
network transport by default.

## Manifest contract

A manifest is one JSON object with exactly these fields:

```json
{
  "schema": 1,
  "app_id": "ui_settings",
  "channel": "stable",
  "version": "1.2.0",
  "min_version": "1.0.0",
  "notes": "Release notes",
  "url": "file:///abs/path/app.tar.gz",
  "size": 1234,
  "sha256": "lowercase-hex",
  "published_at": "2026-12-11T20:00:00Z",
  "signature": "hex-or-base64-detached-ed25519-signature"
}
```

Unknown fields are rejected. `schema` must be `1`; `sha256` is exactly 64
lowercase hex characters; `app_id`, `channel`, `version`, `min_version`, `url`,
`sha256`, `published_at`, and `signature` are non-empty. `notes` may be empty.
`size` is a non-negative integer.

## Exactly what is signed

The detached Ed25519 signature covers the **canonical payload bytes**, not the
manifest file bytes:

```
{"schema":1,"app_id":"...","channel":"...","version":"...","min_version":"...","notes":"...","url":"...","size":123,"sha256":"...","published_at":"..."}
```

UTF-8, keys in exactly that order, no whitespace, no trailing newline, and
`signature` excluded. Strings use standard JSON escaping (`"`, `\`, `\b`, `\f`,
`\n`, `\r`, `\t`, other controls as `\u00XX`; `/` is not escaped; non-ASCII
bytes are emitted unchanged). `schema` and `size` are base-10 integers without
leading zeros. `update_feed::canonical_payload` builds exactly these bytes.
This lets a feed add pretty-printing or reorder the JSON file without changing
the signature.

Generate and sign with OpenSSL 3:

```bash
openssl genpkey -algorithm ED25519 -out feed.pem
openssl pkey -in feed.pem -pubout -out feed.pub
openssl pkey -in feed.pem -pubout -outform DER | tail -c 32 | xxd -p -c 64
openssl pkeyutl -sign -inkey feed.pem -rawin -in payload.json -out payload.sig
```

Place the 64-byte signature as hex (`128` chars) or base64 in `signature`.

## Verification

Linux uses a real OpenSSL EVP verifier from
`native/ed25519_openssl.c` (`libcrypto`). Windows uses a pure-Chemical RFC 8032
Ed25519 verifier (`windows/verify.ch`; SHA-512 comes from the pure-Chemical
`crypto` library): it checks canonical point encodings, rejects small-order
points and non-canonical `S >= L`, and verifies `[S]B = R + [k]A` without any
C shim or OpenSSL DLL. Other targets return `UpdateError.CryptoUnsupported()`;
no symmetric secret and no fake "HMB-is-a-signature" fallback exists.

```chemical
var key = update_feed::parse_public_key_hex(pubkey_hex)
var policy = update_feed::policy_make("ui_settings", "stable", key_bytes, "1.1.0")
var decision = update_feed::check_manifest(manifest_text, &policy)
switch(decision) {
    Ok(UpdateDecision.Available(m)) => { /* download */ }
    Ok(UpdateDecision.UpToDate(current, available)) => { }
    Ok(UpdateDecision.Incompatible(current, min_version)) => { }
    Err(e) => { /* typed error */ }
}
```

`check_manifest` enforces schema, the Ed25519 signature, app id, channel,
`current_version >= min_version`, and strict semver-ish ordering. Versions are
`MAJOR.MINOR.PATCH[-prerelease][+build]` with numeric core parts; prerelease
identifiers compare per SemVer 2.0.0, build metadata is ignored, and range
operators are not accepted.

## Downloading

`update_feed::FileTransport` is a real local transport for
`file://<absolute-path>` and `file://localhost/<absolute-path>`. On Windows,
drive-letter URLs `file:///C:/path/file` and `file://C:/path/file` are also
accepted and mapped to `C:/path/file`. The core
library defines `DownloadTransport`; `update_feed_http` adds a real HTTP(S)
transport using the production `http`/`tls` stack.

`update_feed::download_checked` authenticates/classifies a manifest document and
then calls `download`; `download` requires a manifest that was authenticated first,
fetches at most the configured byte limit, checks `size` and SHA-256, writes to
a sibling `*.part*` file, fsyncs through `fs::write`, and renames into place.
An existing identical destination is reused. A failure leaves no destination
and removes the temporary file.

## Link dependencies

Apps that import `update_feed` on Linux link `libcrypto` (OpenSSL 3). On
Windows no extra link library is required: Ed25519 verification and SHA-256
use pure Chemical code (`windows/verify.ch` and `crypto`).
`update_feed_http` additionally pulls `http`/`tls`/`net`. Apps that do not
import these libraries are unchanged.
