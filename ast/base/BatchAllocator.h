// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include "ASTAny.h"
#include "utils/inline_attr.h"
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

/**
 * A cleanup callback registered with an ASTAllocator.
 */
struct ASTCleanupFunction {
    void* instance_ptr;
    void(*cleanup_fn)(void*);
};

/**
 * One bump-allocation region owned by a BatchAllocator.
 *
 * Threads with their own shard allocate from `block` without touching the
 * allocator's global mutex; the mutex is only taken to reserve a new block.
 * The shard (and therefore its `ptr_storage` / `cleanup_fns`) is owned by the
 * parent allocator, so clear/destruction can visit every shard without relying
 * on thread-local storage surviving or running a destructor.
 *
 * In the legacy rollback mode (CHEM_DISABLE_PARALLEL_ALLOC=1) all threads share
 * shards[0] and every allocation is serialized by `allocator_mutex`, matching
 * the old single-mutex behavior.
 */
struct BatchAllocatorShard {
    std::thread::id thread_id{};
    char* block = nullptr;
    std::size_t block_size = 0;
    std::size_t offset = 0;
    std::vector<ASTAny*> ptr_storage;
    std::vector<ASTCleanupFunction> cleanup_fns;
};

/**
 * ASTAllocator is supposed to be the simplest class that allows
 * to allocate different AST classes, it allocates a pre-allocated size on
 * stack for faster allocation
 * It always manages memory for you, meaning when it dies, all the memory it allocated dies !
 */
class BatchAllocator {
public:

    /**
     * constructor
     */
    BatchAllocator(std::size_t heapBatchSize);

    /**
     * move constructor - transfers ownership of blocks, shards and cleanup state
     */
    BatchAllocator(
            BatchAllocator&& other
    ) noexcept;

    /**
     * move assignment - destroys the destination's blocks and transfers ownership
     */
    BatchAllocator& operator =(BatchAllocator&& other) noexcept;

    /**
     * allocate a type and release it from allocator, the type must
     * be destructed by the caller, not freed, just destructed
     */
    template<typename T>
    FORCE_INLINE T* allocate_released() {
        return (T*) (void*) allocate_released_size(sizeof(T), alignof(T));
    }

    /**
     * allocate a pointer with given object size, you must destruct the allocated pointer
     * otherwise there'll be a memory leak
     */
    char* allocate_released_size(std::size_t obj_size, std::size_t alignment);

    /**
     * allocate the given string on the allocator and get a c string
     */
    char* allocate_str(const char* data, std::size_t size);

    /**
      * destructor
      */
    ~BatchAllocator();

protected:

    /**
     * heap memory is a vector of bytes (multiple), with the vector we batch heap allocations
     * after initialize StackSize allocated on stack ends, we allocate another StackSize memory
     * but on heap, and we keep using it for objects until that ends, we allocate another StackSize
     * memory, this way we batch heap calls
     *
     * heap_block_raw is parallel to heap_memory and holds the pointer that
     * must be passed to operator delete (it differs from heap_memory[i] when an
     * oversized alignment required padding).
     */
    std::vector<char*> heap_memory;
    std::vector<char*> heap_block_raw;
#ifdef CHEM_DEBUG_AST_POISON
    /**
     * Exact size of each block in `heap_memory`, needed to make a retired block
     * unreadable. The batch size can grow over the life of an allocator (a
     * single oversized object raises it), so the current batch size is not the
     * size of blocks reserved earlier. Compiled in only for the diagnostic build
     * below; release builds do not pay for it.
     */
    std::vector<std::size_t> heap_block_sizes;
#endif
    /**
     * heap batch size is the memory allocated on the heap when stack memory ends
     */
    std::size_t heap_batch_size;

    /**
     * the original heap batch size, used to restore after clear() which keeps only block[0]
     */
    std::size_t initial_heap_batch_size;

    /**
     * current heap offset (kept for diagnostics / legacy compatibility; live
     * offsets are in each BatchAllocatorShard)
     */
    std::size_t heap_offset;

    /**
     * shared pointer to mutex - protects block reservation, the shard registry,
     * and (in rollback mode) every allocation. It is never taken on the
     * per-allocation fast path in sharded mode.
     */
    std::shared_ptr<std::mutex> allocator_mutex;

    /**
     * per-thread allocation shards owned by this allocator (shards[0] is the
     * shared shard in rollback mode)
     */
    std::vector<std::unique_ptr<BatchAllocatorShard>> shards;

    /**
     * bumped by clear()/move so thread-local shard caches never dereference a
     * block/shard that belonged to an earlier arena epoch
     */
    std::atomic<std::uint64_t> allocator_generation{0};

    /**
     * process-unique id; guards thread-local caches against address reuse after
     * an allocator is destroyed
     */
    std::uint64_t allocator_instance_id;

    /**
     * whether heap_memory[0] is still unclaimed after construction/clear()
     */
    bool first_block_available = false;

    /**
     * false only when CHEM_DISABLE_PARALLEL_ALLOC is set (rollback path)
     */
    bool sharded_thread_arenas = true;

    /**
     * frees every heap block owned by this allocator (does not clear shards)
     */
    void destroy_memory();

    /**
     * allocates a raw heap block and registers it in heap_memory/heap_block_raw
     * (caller holds allocator_mutex)
     */
    char* allocate_heap_block_locked(std::size_t block_size, std::size_t alignment);

    /**
     * finds/creates a shard for the given thread (caller holds allocator_mutex)
     */
    BatchAllocatorShard& find_or_create_shard_locked(std::thread::id tid);

    /**
     * returns the shared shard used by rollback mode (caller holds allocator_mutex)
     */
    BatchAllocatorShard& acquire_legacy_shard_locked();

    /**
     * returns this thread's shard, consulting the lock-free TLS cache first
     */
    BatchAllocatorShard& acquire_thread_shard();

    /**
     * bump allocation in an existing shard; returns nullptr when it does not fit
     */
    static char* try_allocate_from_shard(
            BatchAllocatorShard& shard,
            std::size_t obj_size,
            std::size_t alignment
    );

    /**
     * allocates an object assuming allocator_mutex is already held
     */
    char* allocate_object_locked(
            BatchAllocatorShard& shard,
            std::size_t obj_size,
            std::size_t alignment
    );

    /**
     * fast path for sharded mode; takes allocator_mutex only when a new block
     * must be reserved
     */
    char* allocate_object_in_shard(
            BatchAllocatorShard& shard,
            std::size_t obj_size,
            std::size_t alignment
    );

};

#if defined(CHEM_DEBUG_AST_POISON) && !defined(_WIN32)
#error "CHEM_DEBUG_AST_POISON needs VirtualAlloc/VirtualProtect; it is a Windows-only diagnostic"
#endif
