// Copyright (c) Chemical Language Foundation 2026.

public namespace std {

/**
 * Generational handle into a `GenArena<T>`.
 *
 * The handle is a plain 8-byte token `{ index : u32, generation : u32 }`. The
 * generic `T` ties the token to the value type at the type level without a
 * stored `PhantomData<T>` field: keeping a zero-sized marker field out of the
 * emitted struct lets a recursive node such as `struct Node { next :
 * Handle<Node> }` compile through the current C emitter (a marker field made
 * the recursive generic specialization depend on the incomplete parent type).
 * It is `Copy` and carries no pointer, so a stale or fabricated handle can only
 * produce `None` on lookup; it can never be dereferenced into freed storage.
 */
@direct_init
public struct Handle<T> {

    internal var index_value : u32
    internal var generation_value : u32

    public func index(&self) : u32 {
        return self.index_value
    }

    public func generation(&self) : u32 {
        return self.generation_value
    }

    /**
     * Build a handle token from raw parts. This is safe because handles are
     * only meaningful to the arena that validates them: a fabricated token
     * whose index/generation is not live returns `None` from `get`/`get_mut`/
     * `remove`, exactly like a stale handle.
     */
    public func from_parts(index : u32, generation : u32) : Handle<T> {
        return Handle<T> {
            index_value : index,
            generation_value : generation
        }
    }
}

impl<T> Copy for Handle<T> {}

// Internal slot storage. `MaybeUninit<T>` suppresses field drop glue; the
// arena's own `@delete`/`clear`/`remove` drop only live values exactly once.
@no_drop
public struct gen_arena_slot<T> {
    internal var generation : u32
    internal var live : bool
    internal var retired : bool
    internal var value : MaybeUninit<T>
}

/**
 * Generational arena with stable slots and checked handles.
 *
 * `insert` returns a `Handle<T>`. Slots are reused after `remove`, and every
 * removal advances the slot's generation so old handles become stale. When a
 * slot's generation reaches the top of `u32`, removing it retires the slot
 * permanently (generation 0 / `retired = true`) instead of wrapping back to a
 * previously issued generation. `clear` drops every live value and advances
 * every non-retired slot generation so all outstanding handles are invalidated
 * while keeping storage for reuse.
 *
 * All owned values are dropped exactly once by `remove`, `clear`, `reset`, or
 * the arena destructor. No `unsafe` is exposed in the public API; the audited
 * internal blocks only move values into/out of `MaybeUninit` storage after
 * validating the handle's index/generation/live state.
 */
public struct GenArena<T> {

    internal var slots : *mut gen_arena_slot<T>
    internal var slot_len : size_t
    internal var slot_cap : size_t
    internal var live_count : size_t

    @constructor
    func make() {
        return GenArena<T> {
            slots : null,
            slot_len : 0u,
            slot_cap : 0u,
            live_count : 0u
        }
    }

    public func new() : GenArena<T> {
        return GenArena<T>()
    }

    public func with_capacity(cap : size_t) : GenArena<T> {
        var arena = GenArena<T>()
        if(cap > 0u && !arena.try_reserve(cap)) {
            unsafe(panic("GenArena allocation failed"))
        }
        return arena
    }

    func try_reserve(&mut self, new_cap : size_t) : bool {
        if(new_cap <= self.slot_cap) { return true }
        if(new_cap > (((0 as size_t) - 1u) / sizeof(gen_arena_slot<T>))) {
            return false
        }
        var grown = unsafe(realloc(self.slots as *mut void, sizeof(gen_arena_slot<T>) * new_cap)) as *mut gen_arena_slot<T>
        if(grown == null) { return false }
        self.slots = grown
        self.slot_cap = new_cap
        return true
    }

    func ensure_slot_capacity(&mut self) {
        if(self.slot_len >= self.slot_cap) {
            var next_cap : size_t = 4u
            if(self.slot_cap > 0u) {
                if(self.slot_cap > (((0 as size_t) - 1u) / 2u)) {
                    unsafe(panic("GenArena capacity overflow"))
                }
                next_cap = self.slot_cap * 2u
            }
            if(!self.try_reserve(next_cap)) {
                unsafe(panic("GenArena allocation failed"))
            }
        }
    }

    func handle_matches(&self, handle : Handle<T>) : bool {
        var idx = handle.index_value as size_t
        if(idx >= self.slot_len) { return false }
        unsafe {
            if(self.slots[idx].retired) { return false }
            if(!self.slots[idx].live) { return false }
            return self.slots[idx].generation == handle.generation_value
        }
    }

    /** Number of live entries. */
    public func len(&self) : size_t {
        return self.live_count
    }

    public func is_empty(&self) : bool {
        return self.live_count == 0u
    }

    /** Total slots currently allocated, including free and retired slots. */
    public func slot_count(&self) : size_t {
        return self.slot_len
    }

    public func capacity(&self) : size_t {
        return self.slot_cap
    }

    /**
     * Insert a value, reusing the first free non-retired slot if one exists.
     * A fresh slot starts at generation 1.
     */
    public func insert(&mut self, value : T) : Handle<T> {
        var idx : size_t = 0u
        while(idx < self.slot_len) {
            var reusable = unsafe(!self.slots[idx].live && !self.slots[idx].retired)
            if(reusable) {
                unsafe {
                    self.slots[idx].value.write(value)
                    self.slots[idx].live = true
                }
                self.live_count = self.live_count + 1u
                return Handle<T> {
                    index_value : idx as u32,
                    generation_value : unsafe(self.slots[idx].generation)
                }
            }
            idx = idx + 1u
        }
        if(self.slot_len >= (0xFFFFFFFFu32 as size_t)) {
            unsafe(panic("GenArena slot index overflow"))
        }
        self.ensure_slot_capacity()
        idx = self.slot_len
        var fresh = gen_arena_slot<T> {
            generation : 1u32,
            live : false,
            retired : false,
            value : maybe_uninit<T>()
        }
        fresh.value.write(value)
        fresh.live = true
        unsafe {
            self.slots[idx] = fresh
        }
        self.slot_len = self.slot_len + 1u
        self.live_count = self.live_count + 1u
        return Handle<T> {
            index_value : idx as u32,
            generation_value : 1u32
        }
    }

    /** Borrow the live value for a matching handle, or `None` if stale/invalid. */
    public func get(&self, handle : Handle<T>) : Option<&T> {
        if(!self.handle_matches(handle)) {
            return Option.None<&T>()
        }
        var idx = handle.index_value as size_t
        return Option.Some<&T>(unsafe(&self.slots[idx].value.value))
    }

    /** Mutably borrow the live value for a matching handle, or `Absent`. */
    public func get_mut(&mut self, handle : Handle<T>) : arena_mut<'self, T> {
        if(!self.handle_matches(handle)) {
            return arena_mut.Absent<'self, T>()
        }
        var idx = handle.index_value as size_t
        var ptr : *mut T = unsafe(&raw mut self.slots[idx].value.value)
        return arena_mut.Present<'self, T>(unsafe(&mut *ptr))
    }

    public func contains(&self, handle : Handle<T>) : bool {
        return self.handle_matches(handle)
    }

    /**
     * Remove and return the live value for `handle`. A stale, already-removed,
     * out-of-bounds, or wrong-generation handle returns `None` without
     * touching storage. Success advances the slot generation (or retires the
     * slot at generation `u32::MAX`).
     */
    public func remove(&mut self, handle : Handle<T>) : Option<T> {
        if(!self.handle_matches(handle)) {
            return Option.None<T>()
        }
        var idx = handle.index_value as size_t
        var out = unsafe(self.slots[idx].value.assume_init())
        self.live_count = self.live_count - 1u
        unsafe {
            self.slots[idx].live = false
            if(self.slots[idx].generation == 0xFFFFFFFFu32) {
                // Never wrap a previously issued generation back into use.
                self.slots[idx].generation = 0u32
                self.slots[idx].retired = true
            } else {
                self.slots[idx].generation = self.slots[idx].generation + 1u32
            }
        }
        return Option.Some<T>(out)
    }

    /**
     * Drop every live value and advance every non-retired slot generation so
     * all outstanding handles (including handles to previously removed slots)
     * are stale. Slot storage/capacity is retained for reuse.
     */
    public func clear(&mut self) {
        var i : size_t = 0u
        while(i < self.slot_len) {
            unsafe {
                if(self.slots[i].live) {
                    self.slots[i].value.assume_init_drop()
                    self.slots[i].live = false
                }
                if(!self.slots[i].retired) {
                    if(self.slots[i].generation == 0xFFFFFFFFu32) {
                        self.slots[i].generation = 0u32
                        self.slots[i].retired = true
                    } else {
                        self.slots[i].generation = self.slots[i].generation + 1u32
                    }
                }
            }
            i = i + 1u
        }
        self.live_count = 0u
    }

    /** Alias for `clear`; both invalidate all outstanding handles. */
    public func reset(&mut self) {
        self.clear()
    }

    /**
     * Return two exclusive references to distinct live slots. Equal indices
     * (including two copies of the same handle), stale handles, wrong
     * generations, and out-of-bounds handles yield `Absent`. Distinct slot
     * indices point at distinct `T` objects inside the slot array.
     */
    public func get_disjoint_mut(&mut self, first : Handle<T>, second : Handle<T>) : mut_pair<'self, T> {
        if(first.index_value == second.index_value) {
            return mut_pair.Absent<'self, T>()
        }
        if(!self.handle_matches(first) || !self.handle_matches(second)) {
            return mut_pair.Absent<'self, T>()
        }
        var i = first.index_value as size_t
        var j = second.index_value as size_t
        return mut_pair.Present<'self, T>(
            unsafe(&mut self.slots[i].value.value),
            unsafe(&mut self.slots[j].value.value)
        )
    }

    /**
     * Test hook: set the generation of a currently free, non-retired slot.
     * Used to exercise generation-wrap retirement without 2^32 removals. It
     * cannot create an alias: lookups still require a matching live handle and
     * a retired slot is never reusable.
     */
    public func debug_set_slot_generation(&mut self, index : u32, generation : u32) : bool {
        if(generation == 0u32) { return false }
        var idx = index as size_t
        if(idx >= self.slot_len) { return false }
        unsafe {
            if(self.slots[idx].live || self.slots[idx].retired) { return false }
            self.slots[idx].generation = generation
            return true
        }
    }

    @delete
    func delete(&mut self) {
        var i : size_t = 0u
        while(i < self.slot_len) {
            unsafe {
                if(self.slots[i].live) {
                    self.slots[i].value.assume_init_drop()
                    self.slots[i].live = false
                }
            }
            i = i + 1u
        }
        self.live_count = 0u
        if(self.slots != null) {
            unsafe { free(self.slots as *mut void) }
            self.slots = null
        }
        self.slot_len = 0u
        self.slot_cap = 0u
    }
}

}
