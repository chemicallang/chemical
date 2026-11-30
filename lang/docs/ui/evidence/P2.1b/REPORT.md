# P2.1b — `ui_fonts` cache, pinning and opt-in source: report

**Date:** 2026-11-28 · **Branch:** `feature/ui-v1` · **State:** green.
No commit; P2.1c/P2.2 not started.

## 1. Cache implementation

`lang/libs/ui_fonts/src/cache.ch` adds an additive local cache API:
`FontSource`, `FontCache`, `CachePut`, `FontCacheRecord` and free functions
`cache_store_file`, `cache_store_bytes`, `cache_find_entry`, `cache_load_entry`,
`cache_load_font`, `cache_pin_family`, `cache_unpin_family`,
`cache_record_at` and `cache_bytes_used`.

- Directory selection: `$XDG_CACHE_HOME/chemical/fonts` or
  `~/.cache/chemical/fonts` on Linux; `~/Library/Caches/Chemical/fonts` on
  macOS; `%LOCALAPPDATA%\Chemical\fonts` on Windows. Tests use an explicit
  `/tmp` directory, not the user cache.
- Key: `family|style|variant|sha256`; file name is `<sha256>.font`.
- Metadata is persisted atomically in `manifest.txt` with family/style/variant/
  file/sha256/size/license/source/version/pinned/last-used. Re-opening a cache
  restores the same entry and last-used sequence.
- LRU eviction uses persisted `last_used`; pinned entries are never eviction
  candidates. `pin` survives writes/reopen; `unpin` releases it. The test
  exercises both, including a missing pin returning `NotFound`.
- `close()` clears records, closes the provider and invalidates all handles;
  `@delete` calls it. Handles obtained before close return `Err`.
- No process-lifetime font-byte cache exists. The optional process-global
  metadata list is cleared by `shutdown_cache()` (also called by
  `ui_fonts::shutdown`).

## 2. Cache/failure matrix

| Case | Result |
|---|---|
| Store Liberation Sans (410,820 B) | one entry; `hits=2`, `misses=1`, `bytes=410820` |
| LRU cache max 2 entries | `entries=2`, `evictions=3`, pinned entry retained |
| Cache hit / miss | hit increments and returns same metadata; miss returns `NotFound` |
| Reopen same directory | one entry, same family/path/sha/size |
| Corrupt/truncated entry | hash/size rejected, entry and file removed, `InvalidFormat` |
| Over-limit file | `CacheFailed`; no entry |
| `../../etc/passwd` source | `CacheFailed`; no read |
| `/dev/zero` source | `CacheFailed`; device rejected |
| symlink source | `CacheFailed`; `lstat` symlink rejected |
| Network disabled | `DownloadFailed` before transport |
| Fake 404/timeout/abort | `DownloadFailed`; no entry |
| Fake short read | `InvalidFormat`; no entry |
| Wrong expected SHA | `InvalidFormat`; no entry |
| Wrong advertised size | `InvalidFormat`; no entry |
| Successful fake transport | one entry; `calls=7`, `entries=1` |
| `file://` source | loads the local asset without network |
| Atomic writes | temp in same dir, write/all, flush/fsync, close, rename; temp removed on failure; no `.tmp` remains |
| Pin/unpin | missing pin `NotFound`; pin prevents eviction; unpin releases |
| Close/stale handle | handle load returns `Err` after close; double close safe |

Global list metadata is explicit and bounded; no font bytes are retained in a
process-global cache.

## 3. Opt-in source / network

`FontSource` has a local path, an optional URL, expected SHA/size, license,
version and `allow_network`. `FontCache.add_source` supports:

- local path via the same bounded regular-file reader;
- `file://` paths without network;
- injected `FontFetchTransport` only when `allow_network` is true;
- no real HTTP implementation in P2.1b. `ui_fonts::fetch` remains a typed
  `DownloadFailed`; a real HTTP/TLS fetcher is deliberately P2.1c/P5 territory.

Tests install a fake transport and prove 404, short read, wrong hash, wrong
size, timeout and abort paths do not write a cache entry. They never touch the
network. `use_inter_latin()` returns `DownloadFailed` because no optional file
is shipped; `inter_latin_source()` exposes metadata without claiming the file
exists.

## 4. Verification

PASS without leak suppression:

- `scripts/ui-test.sh --tcc --filter font_cache`
- `scripts/ui-test.sh --llvm --filter font_cache`
- `scripts/ui-test.sh --llvm --sanitize=address,undefined --filter font_cache`
- `scripts/ui-test.sh --tcc --filter fonts`
- `scripts/ui-test.sh --tcc --filter text_metrics`
- TCC headless and real GTK regressions
- `scripts/ui-lint.sh` — 0 findings
- `scripts/ui-api-index.sh --check` — 438 declarations, unchanged

ASAN reports no LeakSanitizer output for the cache suite.

Logs are in `lang/docs/ui/evidence/P2.1b/logs/`.

## 5. Files

- `lang/libs/ui_fonts/src/cache.ch` (new)
- `lang/libs/ui_fonts/src/provider.ch` — cache dir/list/shutdown integration
- `lang/libs/ui_fonts/chemical.mod` — crypto/encoding imports
- `lang/tests/ui/src/font_cache.ch` (new)
- `lang/tests/ui/src/main.ch`, `scripts/ui-test.sh`
- `lang/docs/ui/evidence/P2.1b/REPORT.md` + logs

## 6. Limitations / boundary

- No real HTTP/TLS downloader, CLI `ui fonts add/list/remove/pin`, or WASM
  `FontFace`/IndexedDB flow; P2.1b provides the injected transport, file URL
  and cache/pin core. `fetch`/`fetch_async` remain typed stubs.
- The optional Inter Latin file is not committed and is not claimed present;
  only its source metadata is exposed.
- Windows/macOS cache-directory selection is implemented but exercised only on
  Linux.
- Cache directory permissions are inherited from the OS; no explicit chmod.
- P2.1c owns cross-platform determinism/pinned-system reporting; P2.2 owns glyph
  rasterization.
