// JS backend: heap reuse and coalescing.
//
// The JS runtime's `malloc` is a bump allocator and `free` used to be a no-op,
// so a long-lived program (an SPA) exhausted its fixed heap no matter how much
// it freed. This fixture allocates and frees far more than the heap holds, in
// total, and requires both runs to agree:
//
//   1. a reuse loop: 10,000 x 4 KiB allocated and freed (40 MB total) must not
//      exhaust the heap;
//   2. a live block allocated before the loop still holds its bytes after it;
//   3. two adjacent blocks freed and then merged into one larger request;
//   4. `realloc` keeps the first bytes of a block;
//   5. 12 MiB stays live at once, each block checked against its own pattern
//      before anything is freed (the heap must span more than the old 8 MiB).
//
// The native backend is the reference; scripts/js-backend-test.sh diffs the two.

unsafe func fill(p : *mut char, n : int, seed : int) {
    unsafe {
        var i : int = 0
        while(i < n) {
            p[i] = (i + seed) as char
            i = i + 1
        }
    }
}

unsafe func check(p : *mut char, n : int, seed : int) : int {
    unsafe {
        var i : int = 0
        while(i < n) {
            if(p[i] != (i + seed) as char) {
                return i
            }
            i = i + 1
        }
        return -1
    }
}

public func main() : int {
    unsafe {
        // A block that must survive every allocation below.
        var live = malloc(1024) as *mut char
        if(live == null) { printf("live allocation failed\n"); return 1 }
        fill(live, 1024, 7)

        // 1. Reuse: 40 MB of traffic through the heap. Every round asks for
        // the same 4 KiB and frees it again, so the allocator must hand back
        // the same block; a no-op `free` would instead walk the bump region
        // forward (and, with growth, eventually pass by growing).
        var round : int = 0
        var prev : *mut char = null
        while(round < 10000) {
            var p = malloc(4096) as *mut char
            if(p == null) { printf("reuse allocation failed at %d\n", round); return 1 }
            if(round > 0 && p != prev) { printf("reuse did not recycle at %d\n", round); return 1 }
            prev = p
            p[0] = round as char
            p[4095] = (round + 1) as char
            free(p as *mut void)
            round = round + 1
        }
        printf("reuse_ok=%d\n", round)

        // 2. The live block was not handed out again while it was live.
        var bad = check(live, 1024, 7)
        if(bad >= 0) { printf("live block corrupted at %d\n", bad); return 1 }
        printf("live_ok\n")

        // 3. Coalescing: fill the bump region so a 1 MiB request cannot be
        // satisfied by fresh space below the frame region, free two adjacent
        // 512 KiB blocks, then request 1 MiB. Only the merged block fits
        // without growing. (allocator_check.mjs asserts the merge strictly;
        // here success alone is not proof, since the heap can grow as a last
        // resort.)
        var hold = malloc((14848 * 1024) as size_t) as *mut char
        var a = malloc((512 * 1024) as size_t) as *mut char
        var b = malloc((512 * 1024) as size_t) as *mut char
        if(hold == null || a == null || b == null) { printf("coalesce setup failed\n"); return 1 }
        free(a as *mut void)
        free(b as *mut void)
        var big = malloc((1024 * 1024) as size_t) as *mut char
        if(big == null) { printf("coalesced allocation failed\n"); return 1 }
        big[0] = 'x'
        big[(1024 * 1024) - 1] = 'y'
        printf("coalesce_ok=%d%d\n", big[0] as int, big[(1024 * 1024) - 1] as int)
        free(big as *mut void)
        // `hold` stays live through case 5, so the 12 MiB below cannot fit in
        // the initial array and the heap has to grow with a live frame.

        // 4. realloc keeps the leading bytes.
        var r = malloc(64) as *mut char
        if(r == null) { printf("realloc setup failed\n"); return 1 }
        fill(r, 64, 3)
        r = realloc(r as *mut void, 4096) as *mut char
        if(r == null) { printf("realloc failed\n"); return 1 }
        var rbad = check(r, 64, 3)
        if(rbad >= 0) { printf("realloc lost data at %d\n", rbad); return 1 }
        printf("realloc_ok\n")
        free(r as *mut void)

        // 5. More than 8 MiB live at once. Every block carries its own
        // pattern, and all of them are checked while the whole set is live,
        // so a heap that cannot hold them (or that hands one block's bytes
        // to another) is caught.
        var blocks : [12]*mut char
        var bi : int = 0
        while(bi < 12) {
            blocks[bi] = malloc((1024 * 1024) as size_t) as *mut char
            if(blocks[bi] == null) { printf("large allocation failed at %d\n", bi); return 1 }
            fill(blocks[bi], 1024 * 1024, bi + 1)
            bi = bi + 1
        }
        bi = 0
        while(bi < 12) {
            var lbad = check(blocks[bi], 1024 * 1024, bi + 1)
            if(lbad >= 0) { printf("large block %d corrupted at %d\n", bi, lbad); return 1 }
            bi = bi + 1
        }
        printf("large_live_ok=%d\n", bi)
        bi = 0
        while(bi < 12) {
            free(blocks[bi] as *mut void)
            bi = bi + 1
        }
        free(hold as *mut void)

        free(live as *mut void)
        printf("heap_fixture_done\n")
    }
    return 0
}
