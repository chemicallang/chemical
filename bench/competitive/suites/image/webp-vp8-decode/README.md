# webp-vp8-decode — unavailable (honest status)

This workload is declared in `bench/competitive/targets.json` suite `image`
with target bar `chemical_target_ms = 380`, but lossy WebP VP8 decode remains
**not implemented** as a safe-tier Chemical port in this bounded A1.20 image
track.

- Context: the suite now implements safe-tier baseline JPEG 4:2:0 decode/encode
  and WebP VP8L lossless decode/encode. Lossy VP8 (RFC 6386) is a much larger
  codec surface (boolean arithmetic range decoder, macroblock modes, intra
  prediction, forward/inverse transforms, quantization, loop filter, token
  partitions, YUV->RGB), so it remains out of bounded scope for this pass.
- Fixture: `photo.webp` (VP8 lossy quality=75 method=4, 3840x2160) is generated
  deterministically by `../fixture.py` and hashed in results
  `fixture_manifest.json`; Pillow is only an independent reference oracle.
- Result row: `status = "unavailable"`, no timing/RSS/binary-size/parity
  values, `claim.claimed = false`.
