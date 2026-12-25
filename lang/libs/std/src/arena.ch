// Copyright (c) Chemical Language Foundation 2026.

public namespace std {

/**
 * Stable index/handle into an `Arena<T>`.
 *
 * The token is `{ index : u32, epoch : u32 }` (8 bytes). `epoch` is the
 * arena reset epoch: `reset` drops all live values, clears the slot length
 * (retaining capacity), and advances the epoch so every index from before the
 * reset fails validation instead of aliasing a new allocation at the same
 * slot index.
 */
@direct_init
public struct ArenaIndex {

    internal var index_value : u32
    internal var epoch_value : u32

    public func index(&self) : u32 {
        return self.index_value
    }

    public func epoch(&self) : u32 {
        return self.epoch_value
    }

    /**
     * Build an index token from raw parts. Safe because every access validates
     * the index/epoch/live bit and returns `None` when they do not match.
     */
    public func from_parts(index : u32, epoch : u32) : ArenaIndex {
        return ArenaIndex {
            index_value : index,
            epoch_value : epoch
        }
    }
}

impl Copy for ArenaIndex {}

// Direct-reference result for mutable access. A nested `Option<&mut T>` from
// an imported generic std method loses its mutable-reference marker when
// destructured in current Chemical (the payload binding is treated as
// immutable), and `mut_pair` already showed that a variant with direct `&mut`
// reference fields keeps both mutability and the receiver loan. `get_mut`
// returns this shape so callers can write through the payload with the borrow
// checker still enforcing exclusivity.
public variant arena_mut<'a, T> {
    Present(value : &'a mut T)
    Absent()

    public func is_present(&self) : bool [no_panic] {
        return self is arena_mut.Present
    }

    public func is_absent(&self) : bool [no_panic] {
        return self is arena_mut.Absent
    }
}


// Internal slot storage. `MaybeUninit<T>` suppresses field drop glue; the
// arena drops only live values in `remove`/`clear`/`reset`/destructor.
@no_drop
public struct arena_slot<T> {
    internal var live : bool
    internal var value : MaybeUninit<T>
}

/**
 * Stable-storage arena with an index/handle API.
 *
 * This is the sound index-API design for `Arena<T>`: `alloc` returns an
 * `ArenaIndex` rather than a reference tied to `&mut self`, so multiple
 * allocations can be live and linked together safely. References come from
 * `get`/`get_mut`, which borrow the arena and are checked by the borrow
 * checker like any other container accessor.
 *
 * Slots are append-only within an epoch (`alloc` never reuses an index after
 * `remove`, and `remove` leaves a dead slot), so a removed index can never
 * match a later allocation. `reset` drops all live values, clears the slot
 * length while retaining capacity, and advances the epoch; old indices are
 * rejected by the epoch check and never access new storage. `clear` drops all
 * live values while keeping slot storage and the epoch; old indices remain
 * dead. Both paths run
 * destructors exactly once for every live value (no `T: TriviallyDrop`
 * requirement in this additive phase; bulk O(1) no-drop reset can be layered
 * on a marker trait later once one exists in std).
 *
 * No `unsafe` is exposed in the public API; internal blocks move values into
 * or out of `MaybeUninit` after validating the index.
 */
public struct Arena<T> {

    internal var slots : *mut arena_slot<T>
    internal var slot_len : size_t
    internal var slot_cap : size_t
    internal var live_count : size_t
    internal var reset_epoch : u32
    internal var exhausted : bool

    @constructor
    func make() {
        return Arena<T> {
            slots : null,
            slot_len : 0u,
            slot_cap : 0u,
            live_count : 0u,
            reset_epoch : 1u32,
            exhausted : false
        }
    }

    public func new() : Arena<T> {
        return Arena<T>()
    }

    public func with_capacity(cap : size_t) : Arena<T> {
        var arena = Arena<T>()
        if(cap > 0u && !arena.try_reserve(cap)) {
            unsafe(panic("Arena allocation failed"))
        }
        return arena
    }

    func try_reserve(&mut self, new_cap : size_t) : bool {
        if(new_cap <= self.slot_cap) { return true }
        if(new_cap > (((0 as size_t) - 1u) / sizeof(arena_slot<T>))) {
            return false
        }
        var grown = unsafe(realloc(self.slots as *mut void, sizeof(arena_slot<T>) * new_cap)) as *mut arena_slot<T>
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
                    unsafe(panic("Arena capacity overflow"))
                }
                next_cap = self.slot_cap * 2u
            }
            if(!self.try_reserve(next_cap)) {
                unsafe(panic("Arena allocation failed"))
            }
        }
    }

    func index_matches(&self, index : ArenaIndex) : bool {
        if(self.exhausted) { return false }
        if(index.epoch_value != self.reset_epoch) { return false }
        var idx = index.index_value as size_t
        if(idx >= self.slot_len) { return false }
        return unsafe(self.slots[idx].live)
    }

    /** Number of live entries (removed/cleared slots are not counted). */
    public func len(&self) : size_t {
        return self.live_count
    }

    public func is_empty(&self) : bool {
        return self.live_count == 0u
    }

    /** Total slots allocated in the current epoch (live + dead). */
    public func slot_count(&self) : size_t {
        return self.slot_len
    }

    public func capacity(&self) : size_t {
        return self.slot_cap
    }

    public func epoch(&self) : u32 {
        return self.reset_epoch
    }

    /** Allocate `value` in the next stable slot and return its index. */
    public func alloc(&mut self, value : T) : ArenaIndex {
        if(self.exhausted) {
            unsafe(panic("Arena epoch exhausted after reset wrap"))
        }
        if(self.slot_len >= (0xFFFFFFFFu32 as size_t)) {
            unsafe(panic("Arena slot index overflow"))
        }
        self.ensure_slot_capacity()
        var idx = self.slot_len
        var slot = arena_slot<T> {
            live : false,
            value : maybe_uninit<T>()
        }
        slot.value.write(value)
        slot.live = true
        unsafe {
            self.slots[idx] = slot
        }
        self.slot_len = self.slot_len + 1u
        self.live_count = self.live_count + 1u
        return ArenaIndex {
            index_value : idx as u32,
            epoch_value : self.reset_epoch
        }
    }

    public func get(&self, index : ArenaIndex) : Option<&T> {
        if(!self.index_matches(index)) {
            return Option.None<&T>()
        }
        var idx = index.index_value as size_t
        return Option.Some<&T>(unsafe(&self.slots[idx].value.value))
    }

    public func get_mut(&mut self, index : ArenaIndex) : arena_mut<'self, T> {
        if(!self.index_matches(index)) {
            return arena_mut.Absent<'self, T>()
        }
        var idx = index.index_value as size_t
        var ptr : *mut T = unsafe(&raw mut self.slots[idx].value.value)
        return arena_mut.Present<'self, T>(unsafe(&mut *ptr))
    }

    public func contains(&self, index : ArenaIndex) : bool {
        return self.index_matches(index)
    }

    /**
     * Remove and return the live value. The slot stays dead for the rest of
     * the epoch, so the returned index can never alias a future allocation.
     */
    public func remove(&mut self, index : ArenaIndex) : Option<T> {
        if(!self.index_matches(index)) {
            return Option.None<T>()
        }
        var idx = index.index_value as size_t
        var out = unsafe(self.slots[idx].value.assume_init())
        unsafe {
            self.slots[idx].live = false
        }
        self.live_count = self.live_count - 1u
        return Option.Some<T>(out)
    }

    /**
     * Overwrite a live slot and return the previous value. Invalid/stale
     * indices return `None` and drop `value` (the parameter is owned by the
     * callee, so it is not leaked).
     */
    public func replace(&mut self, index : ArenaIndex, value : T) : Option<T> {
        if(!self.index_matches(index)) {
            return Option.None<T>()
        }
        var idx = index.index_value as size_t
        var old = unsafe(self.slots[idx].value.assume_init())
        unsafe {
            self.slots[idx].value.write(value)
        }
        return Option.Some<T>(old)
    }

    /**
     * Overwrite a live slot in place, dropping the old value exactly once.
     * Returns false for a stale/invalid index (and drops `value`).
     */
    public func set(&mut self, index : ArenaIndex, value : T) : bool {
        if(!self.index_matches(index)) {
            return false
        }
        var idx = index.index_value as size_t
        unsafe {
            self.slots[idx].value.assume_init_drop()
            self.slots[idx].value.write(value)
        }
        return true
    }

    /**
     * Drop all live values and mark every slot dead while keeping slot storage
     * and the reset epoch. Existing indices stay stale (indices are never
     * reused before `reset`), and `live_count` becomes zero.
     */
    public func clear(&mut self) {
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
    }

    /**
     * Bulk free: drop all live values, reset slot length to zero while
     * retaining capacity, and advance the epoch so every old index becomes
     * stale.
     */
    public func reset(&mut self) {
        self.clear()
        self.slot_len = 0u
        if(self.reset_epoch == 0xFFFFFFFFu32) {
            // Retire the arena rather than reusing epoch 1 (ABA).
            self.reset_epoch = 0u32
            self.exhausted = true
        } else {
            self.reset_epoch = self.reset_epoch + 1u32
        }
    }

    public func get_disjoint_mut(&mut self, first : ArenaIndex, second : ArenaIndex) : mut_pair<'self, T> {
        if(first.index_value == second.index_value) {
            return mut_pair.Absent<'self, T>()
        }
        if(!self.index_matches(first) || !self.index_matches(second)) {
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
     * Test hook: set the epoch while the arena is empty. Used to exercise
     * reset epoch-wrap exhaustion without 2^32 resets.
     */
    public func debug_set_epoch(&mut self, epoch : u32) : bool {
        if(epoch == 0u32) { return false }
        if(self.exhausted) { return false }
        if(self.live_count != 0u || self.slot_len != 0u) { return false }
        self.reset_epoch = epoch
        return true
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
