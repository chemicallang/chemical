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

        base = reinterpret_cast<uintptr_t>(data_of(c));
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
    // Retire every chunk after the inline first chunk. Leaving them linked
    // would make the next allocate() overwrite first_->next and orphan the
    // old chain, leaking one chunk per function.
    Chunk* c = first_->next;
    first_->next = nullptr;
    while (c) {
        Chunk* next = c->next;
        c->~Chunk();
        ::operator delete(static_cast<void*>(c));
        c = next;
    }
    first_->used = 0;
    current_ = first_;
    used_total_ = 0;
    cap_total_ = first_->capacity;
}

void MIRArena::free_all() {
    Chunk* c = first_;
    while (c) {
        Chunk* next = c->next;
        c->~Chunk();
        ::operator delete(static_cast<void*>(c));
        c = next;
    }
    first_ = nullptr;
    current_ = nullptr;
    used_total_ = 0;
    cap_total_ = 0;
}

} // namespace mir
