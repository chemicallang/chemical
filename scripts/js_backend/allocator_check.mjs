// Heap allocator check for the JS backend runtime.
//
// The differential fixtures prove the emitted programs still behave; this
// proves the allocator underneath them, which a small fixture cannot reach:
//
//   * alignment: every payload satisfies the alignment it asked for;
//   * reuse: a randomized alloc/free stream stays inside the same backing
//     array (a no-op free would grow it);
//   * integrity: a live block's bytes are never handed out again, checked
//     before every free and periodically across the whole live set;
//   * coalescing: after everything is freed, one large request fits;
//   * double free: reported instead of silently corrupting the free list.
//
// Deterministic (a fixed LCG seed), so a failure is reproducible.
//
// Run: node scripts/js_backend/allocator_check.mjs
import * as rt from "./runtime.mjs";

// `HEAP` is a live binding: it is replaced when the runtime grows the array.
const heap = () => rt.HEAP;
let seed = 123456789;
function rnd() {
  seed = (seed * 1103515245 + 12345) & 0x7fffffff;
  return seed;
}

const live = [];
let failures = 0;

function fill(p, n, tag) {
  const mem = heap();
  for (let i = 0; i < n; i++) mem[p + i] = (i * 7 + tag) & 0xff;
}
function verify(p, n, tag) {
  const mem = heap();
  for (let i = 0; i < n; i++) {
    if (mem[p + i] !== ((i * 7 + tag) & 0xff)) {
      console.error(`FAIL block ${p} size ${n}: byte ${i} changed`);
      failures++;
      return;
    }
  }
}

// ── coalescing, before the heap is fragmented ──────────────────────────────
// Fill the bump region so a 1 MiB request cannot be satisfied by fresh space,
// then free two adjacent 512 KiB blocks. Only merging them makes it fit.
{
  // 14.5 MiB leaves less than 1 MiB below the frame region on the initial array.
  const hold = rt.alloc(14.5 * 1024 * 1024, 16);
  const a = rt.alloc(512 * 1024, 16);
  const b = rt.alloc(512 * 1024, 16);
  if (!hold || !a || !b) { console.error("FAIL coalescing setup"); failures++; }
  const beforeLen = heap().length;
  rt.free_(a);
  rt.free_(b);
  const merged = rt.alloc(1024 * 1024, 16);
  if (!merged) { console.error("FAIL two adjacent blocks did not coalesce"); failures++; }
  // Success alone proves nothing now that the heap can grow: a failed merge
  // would extend the bump region instead. The request must be served from
  // inside the two freed blocks, and without growing the backing array.
  if (!(merged >= a && merged < b + 512 * 1024)) {
    console.error(`FAIL the merged request came from fresh space (${merged} not in [${a}, ${b + 512 * 1024}))`);
    failures++;
  }
  if (heap().length !== beforeLen) {
    console.error(`FAIL the merged request grew the heap (${beforeLen} -> ${heap().length})`);
    failures++;
  }
  rt.free_(merged);
  rt.free_(hold);
}

// ── realloc keeps the leading bytes and free(null) is a no-op ─────────────
{
  rt.free_(0); // free(null) is a no-op, as in C
  const p = rt.alloc(100, 8);
  fill(p, 100, 9);
  const q = rt.realloc_(p, 4096);
  for (let i = 0; i < 100; i++) {
    if (heap()[q + i] !== ((i * 7 + 9) & 0xff)) { console.error(`FAIL realloc lost byte ${i}`); failures++; break; }
  }
  rt.free_(q);
}

// ── a request past the growth cap is refused, not wrapped ─────────────────
{
  let threw = false;
  try { rt.alloc(1 << 30, 8); } catch { threw = true; }
  if (!threw) { console.error("FAIL oversized allocation was not refused"); failures++; }
}

// ── a request that cannot fit even at the cap is refused before growing ───
// 250 MiB is under the 256 MiB cap but over what the heap can ever hand out:
// at the cap the heap continues above the frame region (frameTop), so at most
// MAX_HEAP_BYTES - frameTop bytes are usable. The request must throw without
// growing the array first.
{
  const beforeLen = heap().length;
  let threw = false;
  try { rt.alloc(250 * 1024 * 1024, 8); } catch { threw = true; }
  if (!threw) { console.error("FAIL a request beyond the cap was not refused"); failures++; }
  if (heap().length !== beforeLen) {
    console.error(`FAIL a refused request grew the heap (${beforeLen} -> ${heap().length})`);
    failures++;
  }
}

// ── growth: more than the initial 16 MiB can be live at once ──────────────
// Two blocks whose sizes together exceed the initial array: the second one
// must grow the backing store, and the first must survive the growth with
// its bytes intact (offsets are preserved by the copy).
{
  const a = rt.alloc(12 * 1024 * 1024, 16);
  fill(a, 1024, 21);
  const b = rt.alloc(6 * 1024 * 1024, 16);
  fill(b, 1024, 22);
  verify(a, 1024, 21);
  verify(b, 1024, 22);
  if (rt.HEAP.length <= 16 * 1024 * 1024) {
    console.error("FAIL the heap did not grow"); failures++;
  }
  rt.free_(b);
  rt.free_(a);
}

const beforeLoop = heap().length;
for (let step = 0; step < 200000; step++) {
  const op = rnd() % 100;
  if ((op < 55 && live.length < 2000) || live.length === 0) {
    const align = [1, 1, 2, 4, 8, 8, 16, 16][rnd() % 8];
    const size = (rnd() % 1024) + 1;
    const p = rt.alloc(size, align);
    if (p === 0) { console.error("FAIL null pointer"); failures++; }
    if (p % align !== 0) { console.error(`FAIL alignment ${align} got ${p}`); failures++; }
    const tag = rnd() & 0xff;
    fill(p, size, tag);
    live.push({ p, size, tag });
  } else {
    const idx = rnd() % live.length;
    const b = live[idx];
    verify(b.p, b.size, b.tag);
    rt.free_(b.p);
    live.splice(idx, 1);
  }
  if (step % 5000 === 0 && live.length) {
    const b = live[rnd() % live.length];
    verify(b.p, b.size, b.tag);
  }
}

// The live set is small (at most 2000 blocks of at most 1 KiB), so a working
// free list reuses the heap: a no-op free would instead walk the bump region
// forward and, with the 256 MiB cap, eventually pass by growing.
if (heap().length !== beforeLoop) {
  console.error(`FAIL the alloc/free stream grew the heap (${beforeLoop} -> ${heap().length})`);
  failures++;
}

// Free everything so the double-free check starts from a clean list.
for (const b of live) rt.free_(b.p);
live.length = 0;

// A second free of the same block must be reported.
let threw = false;
try {
  const q = rt.alloc(64, 8);
  rt.free_(q);
  rt.free_(q);
} catch {
  threw = true;
}
if (!threw) { console.error("FAIL double free was not reported"); failures++; }

if (failures) {
  console.error(`allocator check: FAIL (${failures})`);
  process.exit(1);
}
console.log("allocator check: PASS (200000 operations)");
