// Copyright (c) Chemical Language Foundation 2025.

#include "ASTAllocator.h"
#include <atomic>
#include <cassert>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <new>
#include <thread>
#ifdef CHEM_DEBUG_AST_POISON
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif
#include "libtcc.h"

#ifdef CHEM_DEBUG_AST_POISON
/*
 * AST arena poison mode — a *build-time* diagnostic for AST lifetime bugs, off
 * unless `CHEM_DEBUG_AST_POISON` is defined:
 *
 *     cmake -S . -B cmake-build-debug -DCHEM_DEBUG_AST_POISON=ON
 *     ./scripts/build.sh --tcc
 *
 * `clear()` normally releases every block but the first and lets the CRT reuse
 * them, so a dangling pointer into a released block usually reads
 * plausible-looking garbage: a use-after-free of AST nodes then only crashes when
 * the block happens to be unmapped or recycled, which makes the bug appear
 * intermittently (it produced random `RUNTIME ERROR: invalid memory access`
 * aborts in the lab build script).
 *
 * Here every block is a dedicated `VirtualAlloc` region, and `clear()` decommits
 * it and leaves it reserved with `PAGE_NOACCESS` instead of handing it back, and
 * the arena starts from a fresh block. A stale read then faults deterministically
 * instead of reading garbage; combine with `-DCHEM_DEBUG_FAULT_REPORT=ON` to get a
 * symbolized stack for the offending use. Costs nothing when not defined (see
 * `heap_block_sizes` in BatchAllocator.h).
 */
static char* poison_allocate_block(std::size_t size) {
    // a dedicated region per block, so retiring it can never hand the pages to
    // another allocation
    auto* block = static_cast<char*>(
            VirtualAlloc(nullptr, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    if (block == nullptr) {
        throw std::bad_alloc();
    }
    return block;
}

static void poison_retire_block(char* block, std::size_t size) {
    // keep the reservation so no later allocation can reuse the address, and
    // make every access fault
    VirtualFree(block, size, MEM_DECOMMIT);
    DWORD previous = 0;
    VirtualProtect(block, size, PAGE_NOACCESS, &previous);
}

static void poison_release_block(char* block) {
    VirtualFree(block, 0, MEM_RELEASE);
}
#endif

namespace {

/**
 * Thread-local cache of the current shard for a few recently used allocators.
 * Plain POD with static initialization, so a thread-local destructor / guard
 * is never emitted (including in -fno-exceptions builds). Entries are only
 * dereferenced after matching the allocator address, its process-unique
 * instance id, and the arena generation; clear/move bump the generation, so a
 * stale shard pointer is never followed.
 */
struct AllocatorTlsEntry {
    const BatchAllocator* owner;
    std::uint64_t instance_id;
    std::uint64_t generation;
    BatchAllocatorShard* shard;
};

struct AllocatorTlsCache {
    static constexpr unsigned int SLOTS = 8;
    AllocatorTlsEntry entries[SLOTS];
    unsigned int next;
};

thread_local AllocatorTlsCache allocator_tls_cache{};

inline void tls_store_shard(
        const BatchAllocator* owner,
        std::uint64_t instance_id,
        std::uint64_t generation,
        BatchAllocatorShard* shard
) {
    auto& cache = allocator_tls_cache;
    for (auto& entry : cache.entries) {
        if (entry.owner == owner && entry.instance_id == instance_id) {
            entry.generation = generation;
            entry.shard = shard;
            return;
        }
    }
    auto& entry = cache.entries[cache.next];
    cache.next = (cache.next + 1) % AllocatorTlsCache::SLOTS;
    entry.owner = owner;
    entry.instance_id = instance_id;
    entry.generation = generation;
    entry.shard = shard;
}

std::atomic<std::uint64_t> next_allocator_instance_id{1};

std::uint64_t allocate_allocator_instance_id() {
    return next_allocator_instance_id.fetch_add(1, std::memory_order_relaxed);
}

/**
 * Internal rollback switch. Set CHEM_DISABLE_PARALLEL_ALLOC=1 to force every
 * allocation through the single shared mutex/shared shard (the Phase 0
 * behavior) for A/B comparison. Read per allocator construction so tests can
 * exercise both modes in one process.
 */
bool parallel_alloc_disabled_by_env() {
    const char* value = std::getenv("CHEM_DISABLE_PARALLEL_ALLOC");
    if (value == nullptr || value[0] == '\0') return false;
    return std::strcmp(value, "0") != 0 && std::strcmp(value, "false") != 0;
}

} // namespace

BatchAllocator::BatchAllocator(std::size_t heapBatchSize)
        : heap_batch_size(heapBatchSize),
          initial_heap_batch_size(heapBatchSize),
          heap_offset(heapBatchSize),
          allocator_mutex(std::make_shared<std::mutex>()),
          allocator_instance_id(allocate_allocator_instance_id()),
          first_block_available(false),
          sharded_thread_arenas(!parallel_alloc_disabled_by_env()) {
    if (heapBatchSize > 0) {
        // reserving a single heap batch size allocation for usage
        // otherwise first allocation will fail
        allocate_heap_block_locked(heapBatchSize, alignof(std::max_align_t));
        first_block_available = true;
        heap_offset = 0;
    }
}

ASTAllocator::ASTAllocator(
        std::size_t heapBatchSize
) : BatchAllocator(heapBatchSize) {
}

BatchAllocator::BatchAllocator(
        BatchAllocator&& other
) noexcept
        : heap_memory(std::move(other.heap_memory)),
          heap_block_raw(std::move(other.heap_block_raw)),
#ifdef CHEM_DEBUG_AST_POISON
          heap_block_sizes(std::move(other.heap_block_sizes)),
#endif
          heap_batch_size(other.heap_batch_size),
          initial_heap_batch_size(other.initial_heap_batch_size),
          heap_offset(other.heap_offset),
          allocator_mutex(std::move(other.allocator_mutex)),
          shards(std::move(other.shards)),
          allocator_generation(0),
          allocator_instance_id(allocate_allocator_instance_id()),
          first_block_available(other.first_block_available),
          sharded_thread_arenas(other.sharded_thread_arenas) {
    if (!allocator_mutex) {
        allocator_mutex = std::make_shared<std::mutex>();
    }
    other.heap_memory.clear();
    other.heap_block_raw.clear();
#ifdef CHEM_DEBUG_AST_POISON
    other.heap_block_sizes.clear();
#endif
    other.heap_offset = 0;
    other.first_block_available = false;
    other.shards.clear();
    if (!other.allocator_mutex) {
        other.allocator_mutex = std::make_shared<std::mutex>();
    }
    other.allocator_generation.fetch_add(1, std::memory_order_release);
}

ASTAllocator::ASTAllocator(
        ASTAllocator&& other
) noexcept : BatchAllocator(std::move(other)) {
}

BatchAllocator& BatchAllocator::operator =(BatchAllocator&& other) noexcept {
    if (this == &other) {
        return *this;
    }

    destroy_memory();

    heap_memory = std::move(other.heap_memory);
    heap_block_raw = std::move(other.heap_block_raw);
#ifdef CHEM_DEBUG_AST_POISON
    heap_block_sizes = std::move(other.heap_block_sizes);
#endif
    heap_batch_size = other.heap_batch_size;
    initial_heap_batch_size = other.initial_heap_batch_size;
    heap_offset = other.heap_offset;
    allocator_mutex = std::move(other.allocator_mutex);
    if (!allocator_mutex) {
        allocator_mutex = std::make_shared<std::mutex>();
    }
    shards = std::move(other.shards);
    first_block_available = other.first_block_available;
    sharded_thread_arenas = other.sharded_thread_arenas;

    other.heap_memory.clear();
    other.heap_block_raw.clear();
#ifdef CHEM_DEBUG_AST_POISON
    other.heap_block_sizes.clear();
#endif
    other.heap_offset = 0;
    other.first_block_available = false;
    other.shards.clear();
    other.allocator_mutex = std::make_shared<std::mutex>();

    // Any cached shard pointer referring to the old destination or to the
    // moved-from source must miss before being dereferenced.
    allocator_generation.fetch_add(1, std::memory_order_release);
    other.allocator_generation.fetch_add(1, std::memory_order_release);

    return *this;
}

ASTAllocator& ASTAllocator::operator =(ASTAllocator&& other) noexcept {
    if (this == &other) {
        return *this;
    }
    // Destroy objects owned by the old destination before the base move
    // assignment releases their blocks. Use the destructor order (cleanups
    // first, then ASTAny virtual destructors).
    destruct_cleanup_storage();
    destruct_ptr_storage();
    BatchAllocator::operator=(std::move(other));
    return *this;
}

void ASTAllocator::clear() {
    std::lock_guard<std::mutex> lock(*allocator_mutex);
    destruct_ptr_storage();
    destruct_cleanup_storage();
#ifdef CHEM_DEBUG_AST_POISON
    // diagnostic build: retire every block instead of releasing it, so a dangling
    // pointer faults instead of reading recycled memory
    for (size_t i = 0; i < heap_memory.size(); i++) {
        const char* raw = i < heap_block_raw.size() ? heap_block_raw[i] : heap_memory[i];
        poison_retire_block(const_cast<char*>(raw), heap_block_sizes[i]);
    }
    heap_memory.clear();
    heap_block_raw.clear();
    heap_block_sizes.clear();
    heap_offset = heap_batch_size;
    heap_batch_size = initial_heap_batch_size;
    first_block_available = false;
#else
    if(heap_memory.empty()) {
        // force heap allocation
        heap_offset = heap_batch_size;
        first_block_available = false;
    } else {
        // delete all but the first block
        for (size_t i = 1; i < heap_memory.size(); ++i) {
            ::operator delete(heap_block_raw[i]);
        }
        // shrink vector back to size 1
        heap_memory.erase(heap_memory.begin() + 1, heap_memory.end());
        heap_block_raw.erase(heap_block_raw.begin() + 1, heap_block_raw.end());
        // reset offset so that next allocation will start fresh in that one block
        heap_offset = 0;
        // restore batch size to match the actual size of block[0],
        // which was allocated with the original batch size
        heap_batch_size = initial_heap_batch_size;
        first_block_available = true;
    }
#endif
    for (auto& shard : shards) {
        shard->block = nullptr;
        shard->block_size = 0;
        shard->offset = 0;
    }
    allocator_generation.fetch_add(1, std::memory_order_release);
}

void BatchAllocator::destroy_memory() {
    for (size_t i = 0; i < heap_memory.size(); ++i) {
        char* raw = i < heap_block_raw.size() ? heap_block_raw[i] : heap_memory[i];
#ifdef CHEM_DEBUG_AST_POISON
        poison_release_block(raw);
#else
        ::operator delete(raw);
#endif
    }
    heap_memory.clear();
    heap_block_raw.clear();
#ifdef CHEM_DEBUG_AST_POISON
    heap_block_sizes.clear();
#endif
}

BatchAllocator::~BatchAllocator() {
    destroy_memory();
    // mutex is managed by shared_ptr, no need to delete it manually
}

void ASTAllocator::destruct_ptr_storage() {
    for (auto& shard : shards) {
        for (const auto ptr : shard->ptr_storage) {
            ptr->~ASTAny();
        }
        shard->ptr_storage.clear();
    }
}

void ASTAllocator::destruct_cleanup_storage() {
    for (auto& shard : shards) {
        for (auto& ptr : shard->cleanup_fns) {
            ptr.cleanup_fn(ptr.instance_ptr);
        }
        shard->cleanup_fns.clear();
    }
}

ASTAllocator::~ASTAllocator() {
    destruct_cleanup_storage();
    destruct_ptr_storage();
}

// Ensure alignment is a power of two.
static inline bool is_power_of_two(std::size_t x) {
    return (x & (x - 1)) == 0;
}

char* BatchAllocator::allocate_heap_block_locked(std::size_t block_size, std::size_t alignment) {
    assert(is_power_of_two(alignment) && alignment > 0);
    char* raw = nullptr;
    char* block = nullptr;
#ifdef CHEM_DEBUG_AST_POISON
    // A dedicated region per block, so retiring it can never hand the pages to
    // another allocation. VirtualAlloc regions are page aligned; an alignment
    // request larger than a page gets padding inside the same reservation.
    constexpr std::size_t kPageSize = 4096;
    const std::size_t alloc_size = alignment > kPageSize
                                   ? block_size + alignment - 1
                                   : block_size;
    raw = poison_allocate_block(alloc_size);
    block = raw;
    if (alignment > kPageSize) {
        const auto raw_addr = reinterpret_cast<std::uintptr_t>(raw);
        const auto aligned_addr = (raw_addr + alignment - 1) & ~(static_cast<std::uintptr_t>(alignment) - 1);
        block = reinterpret_cast<char*>(aligned_addr);
    }
    heap_block_sizes.emplace_back(alloc_size);
#else
    // Normal blocks stay plain operator new(block_size) so the common
    // max_align_t allocations keep the baseline block shape/offset layout.
    if (alignment <= alignof(std::max_align_t)) {
        raw = static_cast<char*>(::operator new(block_size));
        block = raw;
    } else {
        raw = static_cast<char*>(::operator new(block_size + alignment - 1));
        const auto raw_addr = reinterpret_cast<std::uintptr_t>(raw);
        const auto aligned_addr = (raw_addr + alignment - 1) & ~(static_cast<std::uintptr_t>(alignment) - 1);
        block = reinterpret_cast<char*>(aligned_addr);
    }
#endif
    heap_memory.emplace_back(block);
    heap_block_raw.emplace_back(raw);
    return block;
}

BatchAllocatorShard& BatchAllocator::find_or_create_shard_locked(std::thread::id tid) {
    for (auto& shard : shards) {
        if (shard->thread_id == tid) {
            return *shard;
        }
    }
    auto shard = std::make_unique<BatchAllocatorShard>();
    shard->thread_id = tid;
    auto* raw = shard.get();
    shards.emplace_back(std::move(shard));
    return *raw;
}

BatchAllocatorShard& BatchAllocator::acquire_legacy_shard_locked() {
    if (shards.empty()) {
        auto shard = std::make_unique<BatchAllocatorShard>();
        shard->thread_id = std::this_thread::get_id();
        shards.emplace_back(std::move(shard));
    }
    return *shards.front();
}

BatchAllocatorShard& BatchAllocator::acquire_thread_shard() {
    auto& cache = allocator_tls_cache;
    const auto generation = allocator_generation.load(std::memory_order_acquire);
    for (auto& entry : cache.entries) {
        if (entry.owner == this && entry.instance_id == allocator_instance_id) {
            if (entry.generation == generation && entry.shard != nullptr) {
                return *entry.shard;
            }
            // Stale after clear()/move: refresh the entry under the lock. The
            // old shard pointer is never dereferenced before this check.
            std::lock_guard<std::mutex> lock(*allocator_mutex);
            BatchAllocatorShard& shard = find_or_create_shard_locked(std::this_thread::get_id());
            const auto fresh_generation = allocator_generation.load(std::memory_order_acquire);
            entry.generation = fresh_generation;
            entry.shard = &shard;
            return shard;
        }
    }

    std::lock_guard<std::mutex> lock(*allocator_mutex);
    BatchAllocatorShard& shard = find_or_create_shard_locked(std::this_thread::get_id());
    const auto fresh_generation = allocator_generation.load(std::memory_order_acquire);
    tls_store_shard(this, allocator_instance_id, fresh_generation, &shard);
    return shard;
}

char* BatchAllocator::try_allocate_from_shard(
        BatchAllocatorShard& shard,
        std::size_t obj_size,
        std::size_t alignment
) {
    if (shard.block == nullptr || shard.block_size == 0 || obj_size > shard.block_size) {
        return nullptr;
    }
    // Align relative to the real block address, so blocks that are not aligned
    // to an oversized request still return properly aligned pointers.
    const auto base = reinterpret_cast<std::uintptr_t>(shard.block);
    const auto current = base + shard.offset;
    const auto aligned = (current + alignment - 1) & ~(static_cast<std::uintptr_t>(alignment) - 1);
    const std::size_t padding = static_cast<std::size_t>(aligned - current);
    const std::size_t remaining = shard.block_size - shard.offset;
    if (padding > remaining || obj_size > remaining - padding) {
        return nullptr;
    }
    shard.offset += padding + obj_size;
    assert((aligned % alignment) == 0 && "Returned pointer is not properly aligned");
    return reinterpret_cast<char*>(aligned);
}

char* BatchAllocator::allocate_object_locked(
        BatchAllocatorShard& shard,
        std::size_t obj_size,
        std::size_t alignment
) {
    assert(is_power_of_two(alignment) && alignment > 0);
    if (obj_size == 0) obj_size = 1;

    if (char* ptr = try_allocate_from_shard(shard, obj_size, alignment)) {
        heap_offset = shard.offset;
        return ptr;
    }

    if (shard.block == nullptr && first_block_available && !heap_memory.empty()) {
        shard.block = heap_memory.front();
        shard.block_size = initial_heap_batch_size;
        shard.offset = 0;
        first_block_available = false;
        if (char* ptr = try_allocate_from_shard(shard, obj_size, alignment)) {
            heap_offset = shard.offset;
            return ptr;
        }
    }

    // If the object fits in a new block, reserve new heap storage.
    if (obj_size > heap_batch_size) {
        // update the heap batch size to new size
        heap_batch_size = obj_size;
    }
    if (heap_batch_size == 0) {
        heap_batch_size = obj_size;
    }
    char* new_block = allocate_heap_block_locked(heap_batch_size, alignment);
    shard.block = new_block;
    shard.block_size = heap_batch_size;
    shard.offset = 0;
    if (char* ptr = try_allocate_from_shard(shard, obj_size, alignment)) {
        heap_offset = shard.offset;
        return ptr;
    }
    assert(false && "fresh heap block could not satisfy allocation");
    return nullptr;
}

char* BatchAllocator::allocate_object_in_shard(
        BatchAllocatorShard& shard,
        std::size_t obj_size,
        std::size_t alignment
) {
    assert(is_power_of_two(alignment) && alignment > 0);
    if (obj_size == 0) obj_size = 1;

    if (char* ptr = try_allocate_from_shard(shard, obj_size, alignment)) {
        return ptr;
    }
    std::lock_guard<std::mutex> lock(*allocator_mutex);
    return allocate_object_locked(shard, obj_size, alignment);
}

char* ASTAllocator::allocate_size(std::size_t obj_size, std::size_t alignment) {
    if (!sharded_thread_arenas) {
        std::lock_guard<std::mutex> lock(*allocator_mutex);
        auto& shard = acquire_legacy_shard_locked();
        char* ptr = allocate_object_locked(shard, obj_size, alignment);
        shard.ptr_storage.emplace_back(reinterpret_cast<ASTAny*>(ptr));
        return ptr;
    }
    auto& shard = acquire_thread_shard();
    char* ptr = allocate_object_in_shard(shard, obj_size, alignment);
    shard.ptr_storage.emplace_back(reinterpret_cast<ASTAny*>(ptr));
    return ptr;
}

char* ASTAllocator::allocate_with_cleanup(std::size_t obj_size, std::size_t alignment, void* cleanup_fn) {
    if (!sharded_thread_arenas) {
        std::lock_guard<std::mutex> lock(*allocator_mutex);
        auto& shard = acquire_legacy_shard_locked();
        char* ptr = allocate_object_locked(shard, obj_size, alignment);
        shard.cleanup_fns.emplace_back(static_cast<void*>(ptr), reinterpret_cast<void(*)(void*)>(cleanup_fn));
        return ptr;
    }
    auto& shard = acquire_thread_shard();
    char* ptr = allocate_object_in_shard(shard, obj_size, alignment);
    shard.cleanup_fns.emplace_back(static_cast<void*>(ptr), reinterpret_cast<void(*)(void*)>(cleanup_fn));
    return ptr;
}

char* BatchAllocator::allocate_released_size(std::size_t obj_size, std::size_t alignment) {
    if (!sharded_thread_arenas) {
        std::lock_guard<std::mutex> lock(*allocator_mutex);
        auto& shard = acquire_legacy_shard_locked();
        return allocate_object_locked(shard, obj_size, alignment);
    }
    auto& shard = acquire_thread_shard();
    return allocate_object_in_shard(shard, obj_size, alignment);
}

char* BatchAllocator::allocate_str(const char* data, std::size_t size) {
    auto ptr = allocate_released_size(sizeof(char) * (size + 1), alignof(char));
    memcpy(ptr, data, size);
    *(ptr + size) = '\0';
    return ptr;
}

void ASTAllocator::store_ptr(ASTAny* ptr) {
    if (!sharded_thread_arenas) {
        std::lock_guard<std::mutex> lock(*allocator_mutex);
        acquire_legacy_shard_locked().ptr_storage.emplace_back(ptr);
        return;
    }
    acquire_thread_shard().ptr_storage.emplace_back(ptr);
}

void ASTAllocator::store_cleanup_fn(void* instance, void* cleanup_fn) {
    if (!sharded_thread_arenas) {
        std::lock_guard<std::mutex> lock(*allocator_mutex);
        acquire_legacy_shard_locked().cleanup_fns.emplace_back(instance, reinterpret_cast<void(*)(void*)>(cleanup_fn));
        return;
    }
    acquire_thread_shard().cleanup_fns.emplace_back(instance, reinterpret_cast<void(*)(void*)>(cleanup_fn));
}
