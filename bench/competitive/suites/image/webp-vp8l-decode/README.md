# webp-vp8l-decode — unavailable (honest status)

This workload is declared in `bench/competitive/targets.json` suite `image`
with target bar `chemical_target_ms = 172`, but it is
**not implemented** as a safe-tier Chemical port in this bounded A1.20 image
track.

- Reason: `lang/libs/image` only provides PNG/BMP/PPM codecs; the repository
  has no JPEG or WebP codec in `lang/libs`. Implementing a correct baseline
  JPEG 4:2:0 decode/encode or WebP VP8/VP8L decode/encode in safe Chemical was
  out of the bounded A1.20 scope; a partial/mismatched port would fail exact
  parity (JPEG/WebP IDCT/chroma/boolean-decoder/precision differences), so no
  fake parity or placeholder measurement is produced.
- Fixture: `photo.jpg` (baseline 4:2:0 quality=85), `photo.webp` (VP8 lossy
  quality=75 method=4), `ui.webp` (VP8L lossless quality=80 method=4) are
  generated deterministically by `../fixture.py` and hashed in results
  `fixture_manifest.json`; Pillow is used only as an independent reference
  oracle, never as rival timing.
- Result row: `status = "unavailable"`, no timing/RSS/binary size values,
  `claim.claimed = false`.
