// Chemical JS backend runtime (ABI: lang/docs/js-backend-abi.md, Route A).
//
// Emulated linear memory: a Uint8Array heap addressed by byte offsets. Every MIR
// load/store becomes a typed DataView access here; every aggregate is bytes, not
// a JS object, so layout is identical to the native backend and sizeof/offsetof
// agree. The emitter emits calls into this module, never raw DataView code, so
// the access rules (and the arithmetic semantics) live in one place.
//
// Memory regions, in one shared address space:
//   [HEAP_START, heapBrk)     heap   — malloc/realloc, module constants, globals
//   [frameBrk, frameTop)      frames — per-call storage (alloca place slots)
// The heap grows up from the bottom and frames grow down from the top, so the
// heap may use every byte the live frames do not. Frames are released at
// function exit (the emitter brackets every function with frame_mark/
// frame_release), so a function called in a loop does not leak. The heap is a
// first-fit allocator over a coalescing free list, so freed memory is reused (a
// long-lived SPA would otherwise exhaust the heap no matter how much it freed).
//
// The backing Uint8Array grows by replacement: `HEAP` is a live binding and the
// addresses are byte offsets, so copying the old bytes into a larger array keeps
// every pointer and every frame valid. Frames grow downward because a growth can
// happen inside a call with live frames, whose addresses may already be held:
// they must never move. Once the heap outgrows the frame region it jumps above
// it (`frameTop` stays fixed), and later frames keep growing down from there.

const INITIAL_HEAP_BYTES = 16 << 20;
const MAX_HEAP_BYTES = 256 << 20;
export let HEAP = new Uint8Array(INITIAL_HEAP_BYTES);
let DV = new DataView(HEAP.buffer);

const HEAP_START = 1024; // 0 stays the null pointer

let heapBrk = HEAP_START;
/** Fixed top of the frame region; frames grow down from it. */
const frameTop = INITIAL_HEAP_BYTES;
let frameBrk = frameTop;
/** Once the heap jumps above the frames, this is the floor frames cannot cross
 *  (it is the heap's bump address at the jump, so frames never touch a heap
 *  block that was already handed out). */
let frameFloor = HEAP_START;
let heapJumped = false;

/** Grow the backing array, preserving every offset. */
function grow() {
  const oldLen = HEAP.length;
  if (oldLen >= MAX_HEAP_BYTES) {
    throw new Error(`js runtime: heap exhausted (maximum ${MAX_HEAP_BYTES} bytes)`);
  }
  const newLen = Math.min(oldLen * 2, MAX_HEAP_BYTES);
  const next = new Uint8Array(newLen);
  next.set(HEAP);
  HEAP = next;
  DV = new DataView(next.buffer);
  // The frame region sits above the heap's bump region; move the heap past it
  // once, so the newly added space is usable while the frames stay put.
  if (!heapJumped) {
    frameFloor = heapBrk;
    heapBrk = frameTop;
    heapJumped = true;
  }
}

// ── heap allocation ─────────────────────────────────────────────────────────
// Every heap block is 16-byte aligned and carries a 16-byte header:
//
//   block + 0   u32  total block size (header included, a multiple of 16)
//   block + 4   u32  state: 0 = in use, 1 = free
//   block + 8   u32  next free block (only meaningful while free)
//
// A payload pointer is always `block + HEADER`, so the header is at `p - 16`
// and a 16-aligned block makes the payload 16-aligned, which satisfies every
// alignment the MIR layout produces (the largest scalar alignment is 16).
const HEADER = 16;
const MIN_BLOCK = 32;

const rd32 = (p) => DV.getUint32(p, true);
const wr32 = (p, v) => DV.setUint32(p, v, true);

/** Payload address of the first free block, or 0. Sorted by block address so
 *  freeing can coalesce with both neighbours in one pass. */
let freeHead = 0;

export function alloc(size, align) {
  const a = align > 0 ? align : 1;
  if (a > 16) {
    throw new Error("js runtime: heap alignment above 16 is not supported (" + a + ")");
  }
  // Reject before rounding: `(need + 15) & ~15` is 32-bit arithmetic and a
  // size near 2^31 would wrap negative and slip past the exhaustion check.
  // The cap is below 2^31, so an accepted size cannot wrap.
  if (size > MAX_HEAP_BYTES) {
    throw new Error(`js runtime: heap exhausted (${size} bytes, maximum ${MAX_HEAP_BYTES})`);
  }
  let need = size + HEADER;
  need = (need + 15) & ~15;
  if (need < MIN_BLOCK) need = MIN_BLOCK;
  // Even at the cap the heap can only start at frameTop (the frame region sits
  // below it and never moves), and `need` includes the header. Reject a request
  // that can never be satisfied before growing all the way to the cap to fail.
  if (need > MAX_HEAP_BYTES - frameTop) {
    throw new Error(`js runtime: heap exhausted (${size} bytes, maximum ${MAX_HEAP_BYTES})`);
  }

  // First fit over the free list.
  let prev = 0;
  let cur = freeHead;
  while (cur) {
    const curSize = rd32(cur);
    if (curSize >= need) {
      const rest = curSize - need;
      const next = rd32(cur + 8);
      if (rest >= MIN_BLOCK) {
        // Split: the caller takes the front, the tail stays free in place of cur.
        const tail = cur + need;
        wr32(tail, rest);
        wr32(tail + 4, 1);
        wr32(tail + 8, next);
        wr32(cur, need);
        if (prev) wr32(prev + 8, tail); else freeHead = tail;
      } else {
        // The remainder is too small to split: hand out the whole block.
        if (prev) wr32(prev + 8, next); else freeHead = next;
      }
      wr32(cur + 4, 0);
      return cur + HEADER;
    }
    prev = cur;
    cur = rd32(cur + 8);
  }

  // Nothing free fits: extend the bump region, growing the backing array if
  // the frame region (or the end of the array) is in the way.
  for (;;) {
    const addr = heapBrk;
    const limit = heapJumped ? HEAP.length : frameBrk;
    if (addr + need <= limit) {
      heapBrk = addr + need;
      wr32(addr, need);
      wr32(addr + 4, 0);
      return addr + HEADER;
    }
    grow();
  }
}
export function malloc(n) { return alloc(n, 8); }
export function realloc_(p, n) {
  if (!p) return alloc(n, 8);
  const block = p - HEADER;
  const oldCap = rd32(block) - HEADER;
  if (n <= oldCap) return p;
  const q = alloc(n, 8);
  // Preserve exactly what the old block held. Copying `n` bytes (as the first
  // version did) read past the old block into whatever followed it.
  HEAP.copyWithin(q, p, p + oldCap);
  free_(p);
  return q;
}
export function free_(p) {
  if (!p) return;
  const block = p - HEADER;
  if (rd32(block + 4) !== 0) {
    throw new Error("js runtime: free of a block that is not in use (double free?)");
  }
  wr32(block + 4, 1);

  // Insert into the address-ordered free list.
  let prev = 0;
  let cur = freeHead;
  while (cur && cur < block) {
    prev = cur;
    cur = rd32(cur + 8);
  }
  wr32(block + 8, cur);
  if (prev) wr32(prev + 8, block); else freeHead = block;

  // Coalesce forward, then backward.
  if (cur && block + rd32(block) === cur) {
    wr32(block, rd32(block) + rd32(cur));
    wr32(block + 8, rd32(cur + 8));
  }
  if (prev && prev + rd32(prev) === block) {
    wr32(prev, rd32(prev) + rd32(block));
    wr32(prev + 8, rd32(block + 8));
  }
}

// ── per-call frames ─────────────────────────────────────────────────────────
/** Begin a frame; returns the mark `frame_release` restores. */
export function frame_mark() { return frameBrk; }
export function frame_release(mark) { frameBrk = mark; }
/** Allocate zeroed storage for one `alloca` place, from the top downward. */
export function frame_alloc(size, align) {
  const a = align > 0 ? align : 1;
  const addr = (frameBrk - size) & ~(a - 1);
  const floor = heapJumped ? frameFloor : heapBrk;
  if (addr < floor) throw new Error(`js runtime: frame exhausted (${size} bytes)`);
  frameBrk = addr;
  HEAP.fill(0, addr, addr + size);
  return addr;
}

// ── async: promises behind integer tokens ───────────────────────────────────
// An `async func` is emitted as an `async` arrow, and its result is a JS
// Promise. MIR values are words and aggregates are memory, so a promise cannot
// travel through a `FutureHandle<T>` slot directly: it is stored in this table
// and the slot keeps its index. `await` reads that index back.
// Tokens stay unique for the lifetime of the runtime (never reused), but the
// table drops an entry when it is awaited: `await` consumes its FutureHandle
// (see MIRLowerAsync's mark_moved), so retaining the resolved Promise after the
// await only grows the table forever. A future that is dropped without ever
// being awaited still has no drop hook in the JS host ABI, so its entry remains.
const PROMISES = new Map();
let nextPromiseToken = 1;
/** Store `promise` behind a token and write the token into a handle slot. */
export function promise_put(handle, promise) {
  const token = nextPromiseToken;
  nextPromiseToken += 1;
  PROMISES.set(token, promise);
  st(handle, 8, 0, token);
}
/** The promise a handle token names; throws on a handle this runtime did not make. */
export function promise_get(token) {
  if (typeof token !== "number" || !Number.isSafeInteger(token) || token <= 0 ||
      !PROMISES.has(token)) {
    throw new Error("js runtime: awaited value is not a promise-backed future (token " +
                    token + "; a ready future built by the async library needs the "
                    + "coroutine lowering, which a JS build does not use)");
  }
  const promise = PROMISES.get(token);
  PROMISES.delete(token);
  return promise;
}

// ── typed memory access ─────────────────────────────────────────────────────
export function ld(p, size, signed) {
  if (size === 0) return 0;
  if (size === 1) return signed ? DV.getInt8(p) : DV.getUint8(p);
  if (size === 2) return signed ? DV.getInt16(p, true) : DV.getUint16(p, true);
  if (size === 4) return signed ? DV.getInt32(p, true) : DV.getUint32(p, true);
  if (size === 8) {
    // Two 32-bit reads instead of a BigInt round trip. Each half is exact, and
    // the one addition rounds the exact 64-bit value once - the same result as
    // Number(BigInt), which also rounds once. `hi | 0` reinterprets the high
    // word as signed for i64.
    const lo = DV.getUint32(p, true);
    const hi = DV.getUint32(p + 4, true);
    return (signed ? (hi | 0) : hi) * 4294967296 + lo;
  }
  throw new Error("js runtime: load of size " + size);
}
export function st(p, size, signed, v) {
  if (size === 0) return;
  if (size === 1) { signed ? DV.setInt8(p, v) : DV.setUint8(p, v); return; }
  if (size === 2) { signed ? DV.setInt16(p, v, true) : DV.setUint16(p, v, true); return; }
  if (size === 4) { signed ? DV.setInt32(p, v, true) : DV.setUint32(p, v, true); return; }
  if (size === 8) {
    v = Math.trunc(v);
    // A Number is exact below 2^53, so the two words can be computed directly.
    // Anything larger is rounded already; BigInt still knows its exact integer
    // value, so keep that rare path exact and only it pays for BigInt.
    if (Number.isSafeInteger(v)) {
      const hi = Math.floor(v / 4294967296);
      DV.setUint32(p, v - hi * 4294967296, true);
      DV.setUint32(p + 4, hi, true);
    } else {
      signed ? DV.setBigInt64(p, BigInt(v), true) : DV.setBigUint64(p, BigInt(v), true);
    }
    return;
  }
  throw new Error("js runtime: store of size " + size);
}
export function ldF(p, size) {
  return size === 4 ? DV.getFloat32(p, true) : DV.getFloat64(p, true);
}
export function stF(p, size, v) {
  size === 4 ? DV.setFloat32(p, v, true) : DV.setFloat64(p, v, true);
}
export function memcpy(dst, src, n) {
  if (n > 0) HEAP.copyWithin(dst, src, src + n);
  return dst;
}
export function memmove(dst, src, n) {
  if (n > 0) HEAP.copyWithin(dst, src, src + n);
  return dst;
}
export function memset(dst, byte, n) {
  if (n > 0) HEAP.fill(byte, dst, dst + n);
  return dst;
}
export function fill(dst, byte, n) {
  if (n > 0) HEAP.fill(byte, dst, dst + n);
  return dst;
}

// Back-compat aliases used by the runtime's own tests and older fixtures.
export const load = ld;
export const store = st;
export const loadF = ldF;
export const storeF = stF;

// ── integers, the way C means them ──────────────────────────────────────────
// A value is a JS number (exact for |v| < 2^53). Every operation is followed by
// `norm`, which wraps it into its result type; that is what makes i8/u8/i32/u32
// arithmetic and comparisons agree with the native backend bit-for-bit. 64-bit
// values are numbers up to 2^53 and use BigInt only where a 64-bit bitwise or
// shift would otherwise be truncated to 32 bits.
const MAX_SAFE = Number.MAX_SAFE_INTEGER;

export function norm(v, bits, signed) {
  if (!Number.isFinite(v)) return 0; // C would be UB; stay deterministic
  v = Math.trunc(v);
  if (bits <= 0) return v;
  if (bits >= 64) {
    // A 64-bit value lives in a JS number, which is exact only to 2^53. Signed
    // values pass through. Unsigned values *saturate*: a guard such as
    // `x >= (size_t)-1` must stay false, and wrapping to -1 would make it fire.
    // The 2^53 bound is documented in lang/docs/js-backend-abi.md §7.
    if (signed) return v;
    if (v < 0) return MAX_SAFE;
    return v > MAX_SAFE ? MAX_SAFE : v;
  }
  const m = Math.pow(2, bits);
  v = v % m;
  if (v < 0) v += m;
  if (signed && v >= m / 2) v -= m;
  return v;
}

// C integer promotion: anything narrower than int promotes to signed int.
function promote(bits, signed) {
  return bits < 32 ? [32, true] : [bits, signed];
}

// C usual arithmetic conversions on the promoted operand types.
function usual(ab, as, bb, bs) {
  const [a1, as1] = promote(ab, as);
  const [b1, bs1] = promote(bb, bs);
  if (as1 === bs1) return a1 >= b1 ? [a1, as1] : [b1, bs1];
  const u = as1 ? [b1, bs1] : [a1, as1];
  const s = as1 ? [a1, as1] : [b1, bs1];
  return u[0] >= s[0] ? u : s;
}

function shl(x, y, bits) {
  const s = y & (bits - 1);
  if (bits <= 32) return x * Math.pow(2, s);
  return Number(BigInt.asIntN(64, BigInt(x) << BigInt(s)));
}
function shr(x, y, bits, signed) {
  const s = y & (bits - 1);
  if (bits === 32 && signed) return x >> s;
  if (bits <= 32) return Math.floor(x / Math.pow(2, s));
  const b = BigInt(x);
  return Number(BigInt.asIntN(64, signed ? b >> BigInt(s) : BigInt.asUintN(64, b) >> BigInt(s)));
}

/** Binary integer op. `op` is the MIRBinaryOp value; bits/signed describe types. */
export function binop(op, a, ab, as, b, bb, bs, rb, rs) {
  const [cb, cs] = usual(ab, as, bb, bs);
  const x = norm(a, cb, cs);
  const y = norm(b, cb, cs);
  let r = 0;
  switch (op) {
    case 0: r = x + y; break;
    case 1: r = x - y; break;
    case 2: r = x * y; break;
    case 3: r = y === 0 ? 0 : Math.trunc(x / y); break;
    case 4: r = y === 0 ? 0 : x % y; break;
    case 5: r = shl(x, y, cb); break;
    case 6: r = shr(x, y, cb, cs); break;
    // JS bitwise operators are 32-bit, so a wider operand takes BigInt.
    case 7: r = norm(cb > 32 ? Number(BigInt.asIntN(64, BigInt(x) & BigInt(y))) : (x & y), cb, cs); break;
    case 8: r = norm(cb > 32 ? Number(BigInt.asIntN(64, BigInt(x) | BigInt(y))) : (x | y), cb, cs); break;
    case 9: r = norm(cb > 32 ? Number(BigInt.asIntN(64, BigInt(x) ^ BigInt(y))) : (x ^ y), cb, cs); break;
    // comparisons are emitted through `cmp`, never here
    default: r = 0; break;
  }
  return norm(r, rb, rs);
}

/** Comparison (`Lt`..`Ne`, op 10..15); returns 1 or 0 like a MIR bool value. */
export function cmp(op, a, ab, as, b, bb, bs) {
  const [cb, cs] = usual(ab, as, bb, bs);
  const x = norm(a, cb, cs);
  const y = norm(b, cb, cs);
  switch (op) {
    case 10: return x < y ? 1 : 0;
    case 11: return x <= y ? 1 : 0;
    case 12: return x > y ? 1 : 0;
    case 13: return x >= y ? 1 : 0;
    case 14: return x === y ? 1 : 0;
    case 15: return x !== y ? 1 : 0;
    default: return 0;
  }
}

export function fbinop(op, a, b, dbl) {
  if (!dbl) { a = Math.fround(a); b = Math.fround(b); }
  let r;
  switch (op) {
    case 0: r = a + b; break;
    case 1: r = a - b; break;
    case 2: r = a * b; break;
    case 3: r = a / b; break;
    default: r = 0; break;
  }
  return dbl ? r : Math.fround(r);
}

export function fcmp(op, a, b, dbl) {
  if (!dbl) { a = Math.fround(a); b = Math.fround(b); }
  switch (op) {
    case 10: return a < b ? 1 : 0;
    case 11: return a <= b ? 1 : 0;
    case 12: return a > b ? 1 : 0;
    case 13: return a >= b ? 1 : 0;
    case 14: return a === b ? 1 : 0;
    case 15: return a !== b ? 1 : 0;
    default: return 0;
  }
}

export function unop(op, a, bits, signed, flt, dbl) {
  if (flt) {
    if (op === 0) return Math.fround(-a);   // Neg
    if (op === 2) return a === 0 ? 1 : 0;   // Not
    return Math.fround(a);                  // Plus
  }
  if (dbl) {
    if (op === 0) return -a;
    if (op === 2) return a === 0 ? 1 : 0;
    return a;
  }
  switch (op) {
    case 0: return norm(-a, bits, signed);
    case 2: return a === 0 ? 1 : 0;
    case 3: return norm(~a, bits, signed);
    default: return norm(a, bits, signed);
  }
}

/** `cast(v, fromBits, fromSigned, fromFloat, toBits, toSigned, toFloat)`. */
export function cast(v, fb, fs, ff, tb, ts, tf) {
  if (tf) return tb === 32 ? Math.fround(v) : v;
  if (ff) v = Math.trunc(fb === 32 ? Math.fround(v) : v);
  return norm(v, tb, ts);
}

// ── pointer arithmetic (C scales by the pointee size) ───────────────────────
export function padd(p, i, scale) { return p + i * scale; }
export function psub(p, i, scale) { return p - i * scale; }
export function pdiff(a, b, scale) { return Math.trunc((a - b) / scale); }

// ── C strings (bytes in the same heap) ──────────────────────────────────────
export function cstr(bytes) {
  const p = alloc(bytes.length + 1, 1);
  HEAP.set(bytes, p);
  HEAP[p + bytes.length] = 0;
  return p;
}
/** A C string from a JS literal: one byte per code unit (the emitter only puts
 *  code units <= 0xFF in it). Much smaller in the emitted bundle than a byte
 *  array, and it keeps the text readable for a human reading the output. */
export function cstr_bytes(text) {
  const p = alloc(text.length + 1, 1);
  for (let i = 0; i < text.length; i++) HEAP[p + i] = text.charCodeAt(i) & 0xff;
  HEAP[p + text.length] = 0;
  return p;
}
export function readCStr(p) {
  if (!p) return "(null)";
  let end = p;
  while (HEAP[end] !== 0) end++;
  return new TextDecoder().decode(HEAP.subarray(p, end));
}
export function strlen(p) {
  let n = 0;
  while (HEAP[p + n] !== 0) n++;
  return n;
}

// ── ctype.h ─────────────────────────────────────────────────────────────────
// Over the heap's bytes; each returns 1/0 (nonzero means "yes" in C).
export function isspace(c) { return c === 32 || (c >= 9 && c <= 13) ? 1 : 0; }
export function isdigit(c) { return c >= 48 && c <= 57 ? 1 : 0; }
export function isalpha(c) { return ((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) ? 1 : 0; }
export function isalnum(c) { return (isalpha(c) || isdigit(c)) ? 1 : 0; }
export function isxdigit(c) {
  return ((c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)) ? 1 : 0;
}
export function isupper(c) { return (c >= 65 && c <= 90) ? 1 : 0; }
export function islower(c) { return (c >= 97 && c <= 122) ? 1 : 0; }
export function isprint(c) { return (c >= 32 && c < 127) ? 1 : 0; }
export function isgraph(c) { return (c > 32 && c < 127) ? 1 : 0; }
export function iscntrl(c) { return (c < 32 || c === 127) ? 1 : 0; }
export function ispunct(c) { return (isgraph(c) && !isalnum(c)) ? 1 : 0; }
export function toupper(c) { return (c >= 97 && c <= 122) ? c - 32 : c; }
export function tolower(c) { return (c >= 65 && c <= 90) ? c + 32 : c; }

export function abs(x) { return x < 0 ? -x : x; }
export function labs(x) { return x < 0 ? -x : x; }
export function llabs(x) { return x < 0 ? -x : x; }

// ── number parsing (`<stdlib.h>`) ───────────────────────────────────────────
function digit_value(c) {
  if (c >= 48 && c <= 57) return c - 48;
  if (c >= 97 && c <= 122) return c - 97 + 10;
  if (c >= 65 && c <= 90) return c - 65 + 10;
  return 99;
}

function parse_int_at(p, base) {
  let i = p;
  while (isspace(HEAP[i])) i++;
  let sign = 1;
  if (HEAP[i] === 45) { sign = -1; i++; } else if (HEAP[i] === 43) i++;
  let b = base;
  if (b === 0) {
    b = 10;
    if (HEAP[i] === 48) {
      const n1 = HEAP[i + 1] | 32;
      if (n1 === 120) { b = 16; i += 2; } else { b = 8; i += 1; }
    }
  } else if (b === 16 && HEAP[i] === 48 && (HEAP[i + 1] | 32) === 120) {
    i += 2;
  }
  let value = 0;
  let any = false;
  for (;;) {
    const d = digit_value(HEAP[i]);
    if (d >= b) break;
    value = value * b + d;
    any = true;
    i++;
  }
  if (!any) i = p;
  return { value: sign < 0 ? -value : value, end: i, any };
}

export function strtol(p, endptr, base) {
  const r = parse_int_at(p, base);
  if (endptr) st(endptr, 8, false, r.any ? r.end : p);
  return norm(r.value, 64, true);
}
export function strtoll(p, endptr, base) { return strtol(p, endptr, base); }
export function strtoul(p, endptr, base) {
  const r = parse_int_at(p, base);
  if (endptr) st(endptr, 8, false, r.any ? r.end : p);
  return norm(r.value, 64, false);
}
export function strtoull(p, endptr, base) { return strtoul(p, endptr, base); }
export function atoi(p) { return strtol(p, 0, 10) | 0; }

/** The longest `[+-]?digits[.digits][e[+-]digits]` prefix, as a number. */
export function strtod(p, endptr) {
  let i = p;
  while (isspace(HEAP[i])) i++;
  let start = i;
  if (HEAP[i] === 45 || HEAP[i] === 43) i++;
  while (isdigit(HEAP[i])) i++;
  if (HEAP[i] === 46) {
    i++;
    while (isdigit(HEAP[i])) i++;
  }
  if (HEAP[i] === 101 || HEAP[i] === 69) {
    const save = i;
    i++;
    if (HEAP[i] === 45 || HEAP[i] === 43) i++;
    if (isdigit(HEAP[i])) {
      while (isdigit(HEAP[i])) i++;
    } else {
      i = save;
    }
  }
  if (i === start) {
    if (endptr) st(endptr, 8, false, p);
    return 0;
  }
  let text = "";
  for (let k = start; k < i; k++) text += String.fromCharCode(HEAP[k]);
  if (endptr) st(endptr, 8, false, i);
  const v = Number(text);
  return Number.isFinite(v) ? v : 0;
}
export function atof(p) { return strtod(p, 0); }

// ── string.h` beyond strlen/strcmp ──────────────────────────────────────────
export function strncmp(a, b, n) {
  for (let i = 0; i < n; i++) {
    const x = HEAP[a + i];
    const y = HEAP[b + i];
    if (x !== y) return x < y ? -1 : 1;
    if (x === 0) return 0;
  }
  return 0;
}
export function strcpy(dst, src) {
  let i = 0;
  for (;;) {
    const c = HEAP[src + i];
    HEAP[dst + i] = c;
    if (c === 0) break;
    i++;
  }
  return dst;
}
export function strncpy(dst, src, n) {
  let i = 0;
  for (; i < n; i++) {
    const c = HEAP[src + i];
    HEAP[dst + i] = c;
    if (c === 0) break;
  }
  for (; i < n; i++) HEAP[dst + i] = 0;
  return dst;
}
export function strcat(dst, src) {
  let i = strlen(dst);
  let k = 0;
  for (;;) {
    const c = HEAP[src + k];
    HEAP[dst + i + k] = c;
    if (c === 0) break;
    k++;
  }
  return dst;
}
export function strncat(dst, src, n) {
  let i = strlen(dst);
  for (let k = 0; k < n; k++) {
    const c = HEAP[src + k];
    HEAP[dst + i + k] = c;
    if (c === 0) return dst;
  }
  HEAP[dst + i + Math.min(n, strlen(src))] = 0;
  return dst;
}
export function strchr(p, ch) {
  const c = ch & 0xff;
  let i = 0;
  for (;;) {
    const x = HEAP[p + i];
    if (x === c) return p + i;
    if (x === 0) return 0;
    i++;
  }
}
export function strrchr(p, ch) {
  const c = ch & 0xff;
  let found = 0;
  let i = 0;
  for (;;) {
    const x = HEAP[p + i];
    if (x === c) found = p + i;
    if (x === 0) return found;
    i++;
  }
}
export function strstr(hay, needle) {
  const nlen = strlen(needle);
  if (nlen === 0) return hay;
  let i = 0;
  for (;;) {
    if (HEAP[hay + i] === 0) return 0;
    if (strncmp(hay + i, needle, nlen) === 0) return hay + i;
    i++;
  }
}
export function strdup(p) {
  const n = strlen(p);
  const q = alloc(n + 1, 1);
  for (let i = 0; i <= n; i++) HEAP[q + i] = HEAP[p + i];
  return q;
}
export function memcmp(a, b, n) {
  for (let i = 0; i < n; i++) {
    const x = HEAP[a + i];
    const y = HEAP[b + i];
    if (x !== y) return x < y ? -1 : 1;
  }
  return 0;
}
export function memchr(p, ch, n) {
  const c = ch & 0xff;
  for (let i = 0; i < n; i++) if (HEAP[p + i] === c) return p + i;
  return 0;
}
export function strcmp(a, b) {
  let i = 0;
  for (;;) {
    const x = HEAP[a + i];
    const y = HEAP[b + i];
    if (x !== y) return x < y ? -1 : 1;
    if (x === 0) return 0;
    i++;
  }
}

// ── printf ──────────────────────────────────────────────────────────────────
// Enough of C's printf for the programs the backend is tested on. The format is
// read from the heap (it is a `const.string`), so this takes the same code path
// a native printf would over the same bytes.
export function printf(fmtPtr, ...args) {
  let out = "";
  const fmt = readCStr(fmtPtr);
  let i = 0;
  let ai = 0;
  while (i < fmt.length) {
    const c = fmt[i++];
    if (c !== "%") { out += c; continue; }
    let spec = fmt[i++];
    if (spec === "%") { out += "%"; continue; }
    // flags
    while (spec && "-+ #0".includes(spec)) spec = fmt[i++];
    // width
    while (spec >= "0" && spec <= "9") spec = fmt[i++];
    // precision
    let precision = -1;
    if (spec === ".") {
      spec = fmt[i++];
      if (spec === "*") {
        // `%.*s` / `%.*s`-style: the precision is the next argument.
        precision = Math.trunc(args[ai++]);
        spec = fmt[i++];
      } else {
        precision = 0;
        while (spec >= "0" && spec <= "9") { precision = precision * 10 + (spec.charCodeAt(0) - 48); spec = fmt[i++]; }
      }
    }
    // length modifiers: %zu, %lu, %lld, %hhu ...
    while (spec === "z" || spec === "l" || spec === "h" || spec === "j" || spec === "t") spec = fmt[i++];
    const a = args[ai++];
    switch (spec) {
      case "d": case "i": out += String(Math.trunc(a)); break;
      case "u": out += String(Math.trunc(a)); break;
      case "x": out += Math.trunc(a).toString(16); break;
      case "X": out += Math.trunc(a).toString(16).toUpperCase(); break;
      case "o": out += Math.trunc(a).toString(8); break;
      case "c": out += String.fromCharCode(a); break;
      case "s": {
        let text = a ? readCStr(a) : "(null)";
        if (a && precision >= 0) text = text.slice(0, precision);
        out += text;
        break;
      }
      case "f": out += precision >= 0 ? a.toFixed(precision) : String(a); break;
      case "g": case "e": out += String(a); break;
      case "p": out += "0x" + Math.trunc(a).toString(16); break;
      default: out += "%" + spec; break;
    }
  }
  process.stdout.write(out);
  return out.length;
}

export function putchar(c) {
  process.stdout.write(String.fromCharCode(c));
  return c;
}
export function abort() {
  throw new Error("js runtime: abort()");
}
/**
 * The C backend instruments checked operations (division by zero, bounds,
 * null dereference) with calls into `__chc_*` runtime helpers. On this backend
 * those are traps: JS cannot fault, so the check-out throws. The first argument
 * is the helper's name, so a trap names the check that fired.
 */
export function trap(name, ...args) {
  const which = typeof name === "string" ? name : "<checked operation>";
  // `__chc_panic(message)` passes a `*char`; surfacing it makes a trap readable.
  let detail = "";
  if (name === "__chc_panic" && typeof args[0] === "number" && args[0] > 0) {
    try {
      detail = ": " + readCStr(args[0]);
    } catch (_) {
      // the pointer was not a readable heap address; keep the generic message
    }
  }
  throw new Error("js runtime: trap: " + which + detail);
}
export function exit(code) {
  throw new Error("js runtime: exit(" + code + ")");
}

// One namespace object so emitted code can import a single binding.
// ── the DOM host (`dom`, proposal 0008) ─────────────────────────────────────
// A browser object cannot live in the emulated heap, so a DOM reference is a
// **handle**: an index into `hosts`, a table of the real JS objects. `0` is null,
// and an index is never reused, so a stale handle names the object it was made
// from (the browser keeps it alive for as long as the page does) instead of
// aliasing a different element.
//
// Everything else here is marshalling: strings travel as heap `string_view`s
// (`{ptr,len}`, 16 bytes) or as C strings returned by the host, and a Chemical
// callback travels as its function address (a symbol id resolved through `$fns`,
// which the emitted module registers with `rt.register_fns`).
let fnTable = [];
let fnTableRegistered = false;

/** Give the runtime the emitted module's `$fns` table, so host callbacks can call
 * back into Chemical code. A bundle is one ES module per Chemical module and each
 * registers its own table, so this *merges*: symbol ids are unique across the
 * whole program, and overwriting would drop every other module's functions. */
export function register_fns(table) {
  fnTableRegistered = true;
  for (let i = 0; i < table.length; i++) {
    if (table[i] !== undefined) fnTable[i] = table[i];
  }
}

/** The merged table. An indirect call site must resolve through this, not through
 * its own module's table: the address it calls may have been taken in another
 * module of the bundle (a closure created there, called here). */
export const fns = fnTable;

const hosts = [null];
let locationHandle = 0;
let historyHandle = 0;

function retain(value) {
  if (value === null || value === undefined) return 0;
  hosts.push(value);
  return hosts.length - 1;
}

function resolve_handle(handle) {
  const value = hosts[handle];
  if (value === undefined) throw new Error("js runtime: invalid dom handle " + handle);
  return value;
}

const domDecoder = new TextDecoder();
const domEncoder = new TextEncoder();

/** A heap `string_view` as a JS string. */
function text_at(viewAddr) {
  if (!viewAddr) return "";
  const ptr = ld(viewAddr, 8, false);
  const len = ld(viewAddr + 8, 8, false);
  if (!ptr || !len) return "";
  return domDecoder.decode(HEAP.subarray(ptr, ptr + len));
}

/** A JS string as a heap C string (the shape a `*char` return needs). */
function cstr_of(text) {
  return cstr(domEncoder.encode(text));
}

/** A JS string as a heap `string_view`, for a Chemical callback parameter. */
function view_of(text) {
  const bytes = domEncoder.encode(text);
  const addr = alloc(16, 8);
  st(addr, 8, false, cstr(bytes));
  st(addr + 8, 8, false, bytes.length);
  return addr;
}

function call_chemical(fn, ...args) {
  if (!fnTableRegistered) throw new Error("js runtime: a dom callback fired before rt.register_fns");
  return indirect(fnTable, fn)(...args);
}

function document_object() {
  if (typeof globalThis.document === "undefined") {
    throw new Error("js runtime: no document available (dom code must run in a browser)");
  }
  return globalThis.document;
}

function element(handle) {
  const value = resolve_handle(handle);
  if (!value) throw new Error("js runtime: a dom operation used a null element");
  return value;
}

// Listeners are tracked so `removeEventListener` can find the wrapper registered
// for a Chemical function pointer. Keyed by the host object (not the handle), so
// a second lookup that yields a new handle still removes the same listener.
const domListeners = new WeakMap();
function listener_registry(target) {
  let map = domListeners.get(target);
  if (!map) {
    map = new Map();
    domListeners.set(target, map);
  }
  return map;
}

function storage() {
  if (typeof globalThis.localStorage === "undefined") {
    throw new Error("js runtime: no localStorage available");
  }
  return globalThis.localStorage;
}

function location_object() {
  const loc = globalThis.location ?? (globalThis.window && globalThis.window.location);
  if (!loc) throw new Error("js runtime: no location available");
  return loc;
}

function history_object() {
  const hist = globalThis.history ?? (globalThis.window && globalThis.window.history);
  if (!hist) throw new Error("js runtime: no history available");
  return hist;
}

export const dom = {
  document: () => retain(document_object()),
  window: () => retain(globalThis.window ?? globalThis),
  navigator: () => retain(globalThis.navigator ?? {}),
  body: (doc) => retain(element(doc).body),
  active_element: (doc) => retain(element(doc).activeElement ?? null),
  title: (doc) => cstr_of(element(doc).title ?? ""),
  document_element: (doc) => retain(element(doc).documentElement ?? null),

  get_element_by_id: (doc, id) => retain(element(doc).getElementById(text_at(id))),
  query_selector: (root, selector) => retain(element(root).querySelector(text_at(selector))),
  // A `NodeList` is retained like any other host object; `node_list_length`/`at`
  // read it without copying. The Chemical wrapper copies the handles into a
  // vector, because a `[]Element` has no length and cannot be a return type.
  query_selector_all: (root, selector) => retain(element(root).querySelectorAll(text_at(selector))),
  node_list_length: (list) => element(list).length,
  node_list_at: (list, index) => {
    const node = element(list)[Number(index)];
    return node === undefined ? 0 : retain(node);
  },
  create_element: (doc, tag) => retain(element(doc).createElement(text_at(tag))),

  // Layout and inline style. A `DOMRect` is a host object handle; the eight
  // field getters copy its CSS-pixel values into the Chemical struct.
  get_bounding_client_rect: (handle) => retain(element(handle).getBoundingClientRect()),
  rect_x: (rect) => Number(element(rect).x ?? 0),
  rect_y: (rect) => Number(element(rect).y ?? 0),
  rect_width: (rect) => Number(element(rect).width ?? 0),
  rect_height: (rect) => Number(element(rect).height ?? 0),
  rect_top: (rect) => Number(element(rect).top ?? 0),
  rect_right: (rect) => Number(element(rect).right ?? 0),
  rect_bottom: (rect) => Number(element(rect).bottom ?? 0),
  rect_left: (rect) => Number(element(rect).left ?? 0),

  style_set_property: (handle, name, value) => {
    element(handle).style.setProperty(text_at(name), text_at(value));
  },
  style_get_property_value: (handle, name) => {
    const value = element(handle).style.getPropertyValue(text_at(name));
    return value === undefined || value === null ? 0 : cstr_of(String(value));
  },
  style_remove_property: (handle, name) => {
    element(handle).style.removeProperty(text_at(name));
  },

  set_text: (handle, text) => { element(handle).textContent = text_at(text); },
  text: (handle) => cstr_of(element(handle).textContent ?? ""),
  set_html: (handle, html) => { element(handle).innerHTML = text_at(html); },

  set_attribute: (handle, name, value) => { element(handle).setAttribute(text_at(name), text_at(value)); },
  get_attribute: (handle, name) => {
    const value = element(handle).getAttribute(text_at(name));
    return value === null ? 0 : cstr_of(value);
  },
  has_attribute: (handle, name) => (element(handle).hasAttribute(text_at(name)) ? 1 : 0),
  remove_attribute: (handle, name) => { element(handle).removeAttribute(text_at(name)); },

  set_value: (handle, value) => { element(handle).value = text_at(value); },
  value: (handle) => cstr_of(element(handle).value ?? ""),

  append_child: (parent, child) => { element(parent).appendChild(element(child)); },
  remove: (handle) => {
    const node = element(handle);
    if (node.parentNode) node.parentNode.removeChild(node);
  },
  focus: (handle) => { element(handle).focus(); },

  // The class attribute as a token set. A real `DOMTokenList` has
  // add/remove/toggle/contains; the DOM harness models the same set with a `Set`
  // (add/delete/has), so each operation asks for the DOM spelling first. Reading
  // the attribute is never the fallback: splicing a class name into a string
  // breaks when another piece of code touches the same element.
  has_class: (handle, name) => {
    const list = element(handle).classList;
    const token = text_at(name);
    return ((list && (list.contains ? list.contains(token) : list.has(token))) ? 1 : 0);
  },
  add_class: (handle, name) => {
    const list = element(handle).classList;
    const token = text_at(name);
    if (list && list.add) list.add(token);
    else element(handle).className = (element(handle).className + " " + token).trim();
  },
  remove_class: (handle, name) => {
    const list = element(handle).classList;
    const token = text_at(name);
    if (!list) return;
    if (list.remove) list.remove(token);
    else list.delete(token);
  },
  toggle_class: (handle, name) => {
    const el = element(handle);
    const list = el.classList;
    const token = text_at(name);
    if (!list) return 0;
    const has = list.contains ? list.contains(token) : list.has(token);
    if (has) {
      if (list.remove) list.remove(token);
      else list.delete(token);
      return 0;
    }
    list.add(token);
    return 1;
  },

  parent: (handle) => retain(element(handle).parentElement ?? null),
  child_count: (handle) => element(handle).children.length,
  child_at: (handle, index) => {
    const kids = element(handle).children;
    const i = Number(index);
    return (i >= 0 && i < kids.length) ? retain(kids[i]) : 0;
  },
  get_context_2d: (handle) => retain(element(handle).getContext ? element(handle).getContext("2d") : null),

  canvas_fill_rect: (ctx, x, y, w, h) => { element(ctx).fillRect(Number(x), Number(y), Number(w), Number(h)); },
  canvas_clear_rect: (ctx, x, y, w, h) => { element(ctx).clearRect(Number(x), Number(y), Number(w), Number(h)); },
  canvas_begin_path: (ctx) => { element(ctx).beginPath(); },
  canvas_move_to: (ctx, x, y) => { element(ctx).moveTo(Number(x), Number(y)); },
  canvas_line_to: (ctx, x, y) => { element(ctx).lineTo(Number(x), Number(y)); },
  canvas_arc: (ctx, x, y, radius, start, end) => {
    element(ctx).arc(Number(x), Number(y), Number(radius), Number(start), Number(end));
  },
  canvas_close_path: (ctx) => { element(ctx).closePath(); },
  canvas_fill: (ctx) => { element(ctx).fill(); },
  canvas_stroke: (ctx) => { element(ctx).stroke(); },
  canvas_save: (ctx) => { element(ctx).save(); },
  canvas_restore: (ctx) => { element(ctx).restore(); },
  canvas_set_fill_style: (ctx, value) => { element(ctx).fillStyle = text_at(value); },
  canvas_set_stroke_style: (ctx, value) => { element(ctx).strokeStyle = text_at(value); },
  canvas_set_line_width: (ctx, width) => { element(ctx).lineWidth = Number(width); },
  canvas_set_font: (ctx, font) => { element(ctx).font = text_at(font); },
  canvas_fill_text: (ctx, text, x, y) => { element(ctx).fillText(text_at(text), Number(x), Number(y)); },
  canvas_translate: (ctx, x, y) => { element(ctx).translate(Number(x), Number(y)); },
  canvas_rotate: (ctx, radians) => { element(ctx).rotate(Number(radians)); },
  canvas_scale: (ctx, x, y) => { element(ctx).scale(Number(x), Number(y)); },
  canvas_set_transform: (ctx, a, b, c, d, e, f) => {
    element(ctx).setTransform(Number(a), Number(b), Number(c), Number(d), Number(e), Number(f));
  },

  request_animation_frame: (fn) => {
    if (typeof globalThis.requestAnimationFrame !== "function") {
      throw new Error("js runtime: no requestAnimationFrame available");
    }
    return globalThis.requestAnimationFrame((time) => call_chemical(fn, Number(time)));
  },
  cancel_animation_frame: (id) => {
    if (typeof globalThis.cancelAnimationFrame === "function") globalThis.cancelAnimationFrame(Number(id));
  },
  set_timeout: (fn, delay) => {
    const id = globalThis.setTimeout(() => call_chemical(fn), Number(delay));
    return Number(id) || 0;
  },
  clear_timeout: (id) => {
    globalThis.clearTimeout(Number(id));
  },

  inner_width: (win) => Number(element(win).innerWidth ?? 0),
  inner_height: (win) => Number(element(win).innerHeight ?? 0),
  scroll_x: (win) => Number(element(win).scrollX ?? element(win).pageXOffset ?? 0),
  scroll_y: (win) => Number(element(win).scrollY ?? element(win).pageYOffset ?? 0),

  event_client_x: (event) => Number(resolve_handle(event).clientX ?? 0),
  event_client_y: (event) => Number(resolve_handle(event).clientY ?? 0),
  event_button: (event) => Number((resolve_handle(event).button ?? -1)),
  event_pointer_id: (event) => Number((resolve_handle(event).pointerId ?? -1)),
  set_pointer_capture: (handle, pointer_id) => {
    const el = element(handle);
    if (el.setPointerCapture) el.setPointerCapture(Number(pointer_id));
  },
  release_pointer_capture: (handle, pointer_id) => {
    const el = element(handle);
    if (el.releasePointerCapture) el.releasePointerCapture(Number(pointer_id));
  },

  matches: (handle, selector) => (element(handle).matches(text_at(selector)) ? 1 : 0),
  closest: (handle, selector) => {
    const sel = text_at(selector);
    let node = element(handle);
    while (node) {
      if (node.matches && node.matches(sel)) return retain(node);
      node = node.parentElement ?? null;
    }
    return 0;
  },

  // A listener receives a pointer to a one-field `Event { handle }` slot: MIR passes
  // an aggregate by address, so the Chemical callback reads its handle from there.
  on: (handle, event, fn) => {
    const target = element(handle);
    const type = text_at(event);
    const registry = listener_registry(target);
    const key = type + "\u0000" + fn;
    if (registry.has(key)) return;
    const wrapper = (browserEvent) => {
      const slot = alloc(8, 8);
      st(slot, 8, false, retain(browserEvent));
      call_chemical(fn, slot);
    };
    registry.set(key, wrapper);
    target.addEventListener(type, wrapper);
  },
  off: (handle, event, fn) => {
    const target = element(handle);
    const type = text_at(event);
    const registry = listener_registry(target);
    const key = type + "\u0000" + fn;
    const wrapper = registry.get(key);
    if (!wrapper) return;
    registry.delete(key);
    if (target.removeEventListener) target.removeEventListener(type, wrapper);
  },

  prevent_default: (event) => { const e = resolve_handle(event); if (e && e.preventDefault) e.preventDefault(); },
  stop_propagation: (event) => { const e = resolve_handle(event); if (e && e.stopPropagation) e.stopPropagation(); },
  target: (event) => retain(resolve_handle(event).target),
  current_target: (event) => {
    const e = resolve_handle(event);
    return retain(e.currentTarget ?? e.target ?? null);
  },
  key: (event) => cstr_of(resolve_handle(event).key ?? ""),

  // `fetch(url, callback)`; the callback is `(status : int, body : string_view)`,
  // with status 0 for a network failure (the body is then the error message).
  fetch_text: (url, fn) => {
    globalThis.fetch(text_at(url))
      .then((response) => response.text().then((body) => call_chemical(fn, response.status, view_of(body))))
      .catch((error) => call_chemical(fn, 0, view_of(String(error && error.message ? error.message : error))));
  },

  // `fetch(url, { method, headers, body })`: the same completion path as
  // `fetch_text`, with the request shape built from the four Chemical strings.
  fetch_request: (url, method, body, content_type, fn) => {
    const init = { method: text_at(method) || "GET", headers: {} };
    const type = text_at(content_type);
    if (type) init.headers["Content-Type"] = type;
    const payload = text_at(body);
    if (payload) init.body = payload;
    globalThis.fetch(text_at(url), init)
      .then((response) => response.text().then((text) => call_chemical(fn, response.status, view_of(text))))
      .catch((error) => call_chemical(fn, 0, view_of(String(error && error.message ? error.message : error))));
  },

  // The awaitable form: the *handle* is an sret destination the emitted call
  // passes first, and the future is a real host promise stored behind a token.
  // `promise_put` is what makes `await` on the Chemical side suspend on it.
  fetch_status: (handle, url) => {
    promise_put(handle, globalThis.fetch(text_at(url))
      .then((response) => response.status)
      .catch(() => 0));
  },

  fetch_request_status: (handle, url, method, body, content_type) => {
    const init = { method: text_at(method) || "GET", headers: {} };
    const type = text_at(content_type);
    if (type) init.headers["Content-Type"] = type;
    const payload = text_at(body);
    if (payload) init.body = payload;
    promise_put(handle, globalThis.fetch(text_at(url), init)
      .then((response) => response.status)
      .catch(() => 0));
  },

  // `window.location` is a stable root object; retain it once so repeated
  // `dom::location()` calls do not consume a new handle slot every time.
  location: () => {
    if (locationHandle === 0) locationHandle = retain(location_object());
    return locationHandle;
  },
  location_href: (loc) => cstr_of(element(loc).href ?? ""),
  location_pathname: (loc) => cstr_of(element(loc).pathname ?? ""),
  location_search: (loc) => cstr_of(element(loc).search ?? ""),
  location_hash: (loc) => cstr_of(element(loc).hash ?? ""),
  location_origin: (loc) => cstr_of(element(loc).origin ?? ""),
  location_assign: (loc, url) => { element(loc).assign(text_at(url)); },
  location_replace: (loc, url) => { element(loc).replace(text_at(url)); },

  // `window.history` is likewise a stable root object.
  history: () => {
    if (historyHandle === 0) historyHandle = retain(history_object());
    return historyHandle;
  },
  history_push_state: (hist, url) => { element(hist).pushState(null, "", text_at(url)); },
  history_replace_state: (hist, url) => { element(hist).replaceState(null, "", text_at(url)); },
  history_back: (hist) => { element(hist).back(); },
  history_forward: (hist) => { element(hist).forward(); },
  history_go: (hist, delta) => { element(hist).go(Number(delta)); },
  history_length: (hist) => Number(element(hist).length ?? 0),

  storage_get: (key) => {
    const value = storage().getItem(text_at(key));
    return value === null ? 0 : cstr_of(value);
  },
  storage_set: (key, value) => { storage().setItem(text_at(key), text_at(value)); },
  storage_remove: (key) => { storage().removeItem(text_at(key)); },

  navigator_clipboard: (nav) => retain(element(nav).clipboard ?? null),
  clipboard_write_text: (clipboard, text) => {
    const result = element(clipboard).writeText(text_at(text));
    if (result && typeof result.catch === "function") result.catch(() => {});
  },

  // `new URL` throws on relative/malformed input; a host call must not let
  // that escape and kill the client entry point. Unparseable input reads as
  // "no origin/path" (""), and a missing search param as None (0).
  url_origin: (url) => {
    try { return cstr_of(new URL(text_at(url)).origin); } catch { return cstr_of(""); }
  },
  url_pathname: (url) => {
    try { return cstr_of(new URL(text_at(url)).pathname); } catch { return cstr_of(""); }
  },
  url_search_param: (url, name) => {
    try {
      const value = new URL(text_at(url)).searchParams.get(text_at(name));
      return value === null ? 0 : cstr_of(value);
    } catch { return 0; }
  },
};

export const rt = {
  alloc, malloc, realloc_, free_, frame_mark, frame_release, frame_alloc,
  ld, st, ldF, stF, load, store, loadF, storeF,
  memcpy, memmove, memset, fill,
  norm, binop, cmp, fbinop, fcmp, unop, cast, padd, psub, pdiff,
  cstr, cstr_bytes, readCStr, strlen, strcmp, strncmp, strcpy, strncpy, strcat, strncat,
  strchr, strrchr, strstr, strdup, memcmp, memchr,
  isspace, isdigit, isalpha, isalnum, isxdigit, isupper, islower, isprint,
  isgraph, iscntrl, ispunct, toupper, tolower, abs, labs, llabs,
  strtol, strtoll, strtoul, strtoull, atoi, strtod, atof,
  printf, putchar, abort, exit, trap, indirect, fns,
  // A getter, not a snapshot: `HEAP` is reassigned when the array grows, and
  // emitted code reads `rt.HEAP` at call time.
  get HEAP() { return HEAP; },
  register_fns, dom, promise_put, promise_get,
};
/** Resolve a MIR function address (a symbol id) to the emitted function. */
export function indirect(table, id) {
  const fn = table[id];
  if (typeof fn !== "function") {
    throw new Error("js runtime: indirect call through an unresolved function address (" + id + ")");
  }
  return fn;
}

export default rt;
