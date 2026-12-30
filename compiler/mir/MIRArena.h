// Copyright (c) Chemical Language Foundation 2025.
//
// Per-worker bump arena for MIR function-local data. Deliberately NOT
// ASTAllocator: no mutex, no destructor tracking, trivial records only.
// See mir-implementation-plan.md §2.1 and §14.6.

#pragma once

#include "MIRTypes.h"

#include <cstddef>
#include <new>
#include <utility>

namespace mir {

/**
 * A small thread-owned bump allocator.
 *
 * The first chunk is allocated inline (one heap allocation for the whole
 * arena), so small functions never grow the chunk list. `reset()` rewinds the
 * first chunk and keeps at most one extra chunk (the largest within a fixed
 * retention cap) for reuse across resets; every additional chunk is freed and
 * links/accounting are reset. Retention is therefore bounded independently of
 * how many functions reuse the arena, while avoiding a malloc/free pair on the
 * common one-extra-chunk function.
 */
class MIRArena {
public:
    static constexpr size_t DEFAULT_INLINE_BYTES = 32 * 1024;
    // Largest extra chunk retained across reset(). Bounds idle memory per arena
    // while covering the normal 2x inline growth; unusually huge allocations
    // are released on reset instead of pinning memory for the arena's lifetime.
    static constexpr size_t MAX_RETAINED_EXTRA_BYTES = 1024 * 1024;

    explicit MIRArena(size_t inline_bytes = DEFAULT_INLINE_BYTES);
    ~MIRArena();

    MIRArena(const MIRArena&) = delete;
    MIRArena& operator=(const MIRArena&) = delete;

    /**
     * Allocate `bytes` with the given alignment. Returns nullptr only on
     * out-of-memory; callers (the builder/emitter) must treat that as a
     * compilation failure, never dereference it.
     */
    void* allocate(size_t bytes, size_t alignment = MIR_DEFAULT_ALIGN);

    template<typename T>
    T* allocate_array(size_t count) {
        if (count == 0) return nullptr;
        return static_cast<T*>(allocate(sizeof(T) * count, alignof(T)));
    }

    template<typename T, typename... Args>
    T* create(Args&&... args) {
        void* mem = allocate(sizeof(T), alignof(T));
        if (!mem) return nullptr;
        return new (mem) T(std::forward<Args>(args)...);
    }

    /**
     * Rewind the first chunk to empty and make it current again. At most one
     * extra chunk (the largest one no bigger than MAX_RETAINED_EXTRA_BYTES) is
     * retained for reuse; every other chunk is freed. Capacity drops back to
     * the first chunk plus the optional retained chunk.
     */
    void reset();

    size_t bytes_used() const { return used_total_; }
    size_t capacity() const { return cap_total_; }

private:
    struct alignas(std::max_align_t) Chunk {
        Chunk* next;
        size_t capacity;
        size_t used;
    };

    static char* data_of(Chunk* c) {
        return reinterpret_cast<char*>(c) + sizeof(Chunk);
    }

    Chunk* make_chunk(size_t min_bytes);
    static void free_chunk(Chunk* c);
    void free_all();

    Chunk* first_ = nullptr;
    Chunk* current_ = nullptr;
    size_t used_total_ = 0;
    size_t cap_total_ = 0;
};

} // namespace mir
