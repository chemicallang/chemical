// Copyright (c) Chemical Language Foundation 2025.

#include "MIRArena.h"

namespace mir {

MIRArena::MIRArena(size_t inline_bytes) {
    if (inline_bytes < 256) inline_bytes = 256;
    Chunk* c = make_chunk(inline_bytes);
    first_ = c;
    current_ = c;
}

MIRArena::~MIRArena() {
    free_all();
}

MIRArena::Chunk* MIRArena::make_chunk(size_t min_bytes) {
    size_t cap = min_bytes < 1024 ? 1024 : min_bytes;
    // One allocation for the header + payload; Chunk is alignas(max_align_t),
    // so data_of() is suitably aligned for any MIR record.
    void* mem = ::operator new(sizeof(Chunk) + cap, std::nothrow);
    if (!mem) return nullptr;
    Chunk* c = new (mem) Chunk{nullptr, cap, 0};
    cap_total_ += cap;
    return c;
}

void MIRArena::free_chunk(Chunk* c) {
    c->~Chunk();
    ::operator delete(static_cast<void*>(c));
}

void* MIRArena::allocate(size_t bytes, size_t alignment) {
    if (alignment == 0) alignment = 1;
    if (bytes == 0) bytes = 1;

    Chunk* c = current_;
    if (!c) return nullptr;

    uintptr_t base = reinterpret_cast<uintptr_t>(data_of(c)) + c->used;
    uintptr_t aligned = (base + (alignment - 1)) & ~(static_cast<uintptr_t>(alignment - 1));
    size_t padding = static_cast<size_t>(aligned - base);

    const size_t remaining = c->capacity - c->used;
    if (padding > remaining || bytes > remaining - padding) {
        // The new chunk must fit `bytes` at any alignment padding; account for
        // the worst-case padding since the new data base can differ.
        const size_t kMax = static_cast<size_t>(-1);
        const size_t max_padding = alignment - 1;
        if (bytes > kMax - max_padding || bytes + max_padding > kMax - 64) {
            return nullptr;
        }
        const size_t required = bytes + max_padding + 64;

        bool reused_retained = false;
        if (c == first_ && first_->next) {
            // After reset(), the chain is first_ -> retained reusable chunk.
            Chunk* spare = first_->next;
            if (!spare->next && spare->capacity >= required) {
                spare->used = 0;
                current_ = spare;
                c = spare;
                reused_retained = true;
            } else {
                // The retained chunk cannot fit this allocation: release the
                // whole retired chain so it does not stay reachable as a leak
                // or get skipped by growth.
                first_->next = nullptr;
                Chunk* old = spare;
                while (old) {
                    Chunk* next = old->next;
                    cap_total_ -= old->capacity;
                    free_chunk(old);
                    old = next;
                }
            }
        }

        if (!reused_retained) {
            // Grow geometrically, but always enough for this allocation.
            size_t need = c->capacity <= kMax / 2 ? c->capacity * 2 : c->capacity;
            if (need < required) need = required;

            Chunk* nc = make_chunk(need);
            if (!nc) return nullptr;
            // Never overwrite a live next chain: current_ is normally the tail,
            // and splicing at the tail keeps any existing chain intact.
            Chunk* tail = c;
            while (tail->next) tail = tail->next;
            tail->next = nc;
            current_ = nc;
            c = nc;
        }

        base = reinterpret_cast<uintptr_t>(data_of(c)) + c->used;
        aligned = (base + (alignment - 1)) & ~(static_cast<uintptr_t>(alignment - 1));
        padding = static_cast<size_t>(aligned - base);
    }

    c->used += padding + bytes;
    used_total_ += padding + bytes;
    return reinterpret_cast<void*>(aligned);
}

void MIRArena::reset() {
    if (!first_) {
        current_ = nullptr;
        used_total_ = 0;
        cap_total_ = 0;
        return;
    }
    // Detach the chain after the inline first chunk. Retain at most one extra
    // chunk (the largest within the retention cap) for reuse; free the rest so
    // memory stays bounded regardless of how many functions reuse the arena.
    Chunk* extras = first_->next;
    first_->next = nullptr;
    Chunk* keep = nullptr;
    while (extras) {
        Chunk* next = extras->next;
        extras->next = nullptr;
        if (extras->capacity <= MAX_RETAINED_EXTRA_BYTES &&
            (!keep || extras->capacity > keep->capacity)) {
            if (keep) free_chunk(keep);
            keep = extras;
        } else {
            free_chunk(extras);
        }
        extras = next;
    }

    first_->used = 0;
    used_total_ = 0;
    current_ = first_;
    if (keep) {
        keep->used = 0;
        keep->next = nullptr;
        first_->next = keep;
        cap_total_ = first_->capacity + keep->capacity;
    } else {
        cap_total_ = first_->capacity;
    }
}

void MIRArena::free_all() {
    Chunk* c = first_;
    while (c) {
        Chunk* next = c->next;
        free_chunk(c);
        c = next;
    }
    first_ = nullptr;
    current_ = nullptr;
    used_total_ = 0;
    cap_total_ = 0;
}

} // namespace mir
