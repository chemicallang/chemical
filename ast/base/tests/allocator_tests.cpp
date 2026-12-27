// Copyright (c) Chemical Language Foundation 2025.
//
// Standalone unit/thread tests for BatchAllocator/ASTAllocator.
// Build: cmake --build <build-dir> --target AllocatorTests
// Run:   <build-dir>/AllocatorTests
//
// Also compiled with -fsanitize=thread / address,undefined (see
// docs/memory-safety-a1.16-parallel-allocator.md).

#include "ast/base/ASTAllocator.h"
#include "ast/base/BatchAllocator.h"

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <new>
#include <string>
#include <thread>
#include <vector>

// The production build links ASTAny.cpp; this dependency-light test only needs
// the base virtual destructor symbol.
ASTAny::~ASTAny() = default;

namespace {

int failures = 0;

#define CHECK(cond) do { \
    if (!(cond)) { \
        std::fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        ++failures; \
    } \
} while (0)

std::atomic<int> g_node_destroyed{0};
std::atomic<int> g_cleanup_called{0};
std::atomic<int> g_cleanup_magic_ok{0};
std::atomic<int> g_order_counter{0};

std::vector<std::string> g_events;

class TestNode : public ASTAny {
public:
    explicit TestNode(int id) : id_(id), magic_(0x5a5a0000u + static_cast<unsigned>(id)) {}
    ASTAnyKind any_kind() override { return ASTAnyKind::Node; }
    ~TestNode() override {
        magic_ = 0;
        g_node_destroyed.fetch_add(1, std::memory_order_relaxed);
    }
    bool valid() const { return magic_ == (0x5a5a0000u + static_cast<unsigned>(id_)); }
    int id_;
    unsigned magic_;
};

struct OrderedNode : public ASTAny {
    explicit OrderedNode(int id) : id_(id) {}
    ASTAnyKind any_kind() override { return ASTAnyKind::Node; }
    ~OrderedNode() override { g_events.push_back("node:" + std::to_string(id_)); }
    int id_;
};

struct CleanupThing {
    explicit CleanupThing(int id) : id_(id) {}
    int id_;
};

void cleanup_thing(void* p) {
    auto* t = static_cast<CleanupThing*>(p);
    if (t->id_ < 100000) g_order_counter.fetch_add(1, std::memory_order_relaxed);
    g_events.push_back("cleanup:" + std::to_string(t->id_));
    g_cleanup_called.fetch_add(1, std::memory_order_relaxed);
}

void cleanup_thing_checked(void* p) {
    auto* t = static_cast<CleanupThing*>(p);
    if (t->id_ == 77) g_cleanup_magic_ok.fetch_add(1, std::memory_order_relaxed);
    g_cleanup_called.fetch_add(1, std::memory_order_relaxed);
}

void cleanup_count_only(void*) {
    g_cleanup_called.fetch_add(1, std::memory_order_relaxed);
}

bool is_aligned(const void* p, std::size_t alignment) {
    return (reinterpret_cast<std::uintptr_t>(p) % alignment) == 0;
}

void reset_counters() {
    g_node_destroyed.store(0, std::memory_order_relaxed);
    g_cleanup_called.store(0, std::memory_order_relaxed);
    g_cleanup_magic_ok.store(0, std::memory_order_relaxed);
    g_order_counter.store(0, std::memory_order_relaxed);
    g_events.clear();
}

void test_basic_contract() {
    reset_counters();
    {
        ASTAllocator alloc(128);
        for (int i = 0; i < 20; ++i) {
            auto* n = new (alloc.allocate<TestNode>()) TestNode(i);
            CHECK(n != nullptr);
            CHECK(n->valid());
            CHECK(is_aligned(n, alignof(TestNode)));
        }
        // released allocations are not registered for destruction
        auto* released = new (alloc.allocate_released<TestNode>()) TestNode(999);
        CHECK(released->valid());
        auto* raw = alloc.allocate_released_size(17, 8);
        CHECK(is_aligned(raw, 8));
        std::memset(raw, 0x7, 17);

        char* str = alloc.allocate_str("hello", 5);
        CHECK(std::strcmp(str, "hello") == 0);
        CHECK(str[5] == '\0');

        auto* cleaned = new (alloc.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing_checked))) CleanupThing(77);
        CHECK(cleaned->id_ == 77);
        CHECK(is_aligned(cleaned, alignof(CleanupThing)));

        auto* extra_mem = alloc.allocate_released_size(sizeof(TestNode), alignof(TestNode));
        CHECK(is_aligned(extra_mem, alignof(TestNode)));
        auto* extra = new (extra_mem) TestNode(500);
        CHECK(extra->valid());
        alloc.store_ptr(extra);

        auto* cleanup_mem = alloc.allocate_released_size(sizeof(CleanupThing), alignof(CleanupThing));
        CHECK(is_aligned(cleanup_mem, alignof(CleanupThing)));
        auto* stored_cleanup = new (cleanup_mem) CleanupThing(500);
        CHECK(stored_cleanup->id_ == 500);
        alloc.store_cleanup_fn(stored_cleanup, reinterpret_cast<void*>(cleanup_count_only));

        // Clear runs ptr destructors first, then cleanup callbacks.
        alloc.clear();
        // 20 allocated via allocate_size + 1 stored via store_ptr; the released
        // TestNode is not destroyed. Both cleanup registrations run.
        CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 21);
        CHECK(g_cleanup_magic_ok.load(std::memory_order_relaxed) == 1);
        CHECK(g_cleanup_called.load(std::memory_order_relaxed) == 2);
        // After clear, allocator is reusable and old shard caches are refreshed.
        auto* after = new (alloc.allocate<TestNode>()) TestNode(3);
        CHECK(after->valid());
        CHECK(is_aligned(after, alignof(TestNode)));
    }
    // Destructor destroys objects allocated after clear.
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 22);
    CHECK(g_cleanup_called.load(std::memory_order_relaxed) == 2);
}

void test_clear_and_destruct_order() {
    reset_counters();
    {
        ASTAllocator alloc(256);
        auto* c0 = new (alloc.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing))) CleanupThing(10);
        CHECK(c0->id_ == 10);
        auto* n0 = new (alloc.allocate<OrderedNode>()) OrderedNode(1);
        CHECK(n0 != nullptr);
        auto* c1 = new (alloc.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing))) CleanupThing(11);
        CHECK(c1->id_ == 11);
        auto* n1 = new (alloc.allocate<OrderedNode>()) OrderedNode(2);
        CHECK(n1 != nullptr);

        alloc.clear();
        // First clear() run: allocate_with_cleanup only pushes into cleanup_fns,
        // while clear() destroys ptr_storage then cleanup_fns.
        CHECK(g_events.size() == 4);
        CHECK(g_events[0] == "node:1");
        CHECK(g_events[1] == "node:2");
        CHECK(g_events[2] == "cleanup:10");
        CHECK(g_events[3] == "cleanup:11");

        g_events.clear();
        // Destructor order is cleanups first, then ASTAny pointers.
        new (alloc.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing))) CleanupThing(20);
        new (alloc.allocate<OrderedNode>()) OrderedNode(3);
    }
    CHECK(g_events.size() == 2);
    CHECK(g_events[0] == "cleanup:20");
    CHECK(g_events[1] == "node:3");
}

void test_alignment_and_oversize() {
    reset_counters();
    ASTAllocator alloc(64); // tiny batch forces block transitions/oversize
    std::vector<TestNode*> nodes;
    for (int i = 0; i < 40; ++i) {
        const std::size_t align = (i % 4 == 0) ? 64 : ((i % 3 == 0) ? 32 : 16);
        char* mem = alloc.allocate_size(sizeof(TestNode), align);
        CHECK(mem != nullptr);
        CHECK(is_aligned(mem, align));
        nodes.push_back(new (mem) TestNode(i));
    }
    // Oversized relative to both batch size (64) and any base block.
    char* big = alloc.allocate_released_size(4096 + 13, 64);
    CHECK(big != nullptr);
    CHECK(is_aligned(big, 64));
    std::memset(big, 0xab, 4096 + 13);
    char* big32 = alloc.allocate_released_size(300, 32);
    CHECK(big32 != nullptr);
    CHECK(is_aligned(big32, 32));
    std::memset(big32, 0xcd, 300);
    for (auto* n : nodes) CHECK(n->valid());
    // clear retires all oversized blocks and restores the initial batch size
    alloc.clear();
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 40);
    char* small = alloc.allocate_released_size(8, 8);
    CHECK(small != nullptr);
    CHECK(is_aligned(small, 8));
    // released memory must not register destructors
    auto* released = new (alloc.allocate_released<TestNode>()) TestNode(1234);
    CHECK(released->valid());
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 40);
}

void test_move_semantics() {
    reset_counters();
    ASTAllocator* src_ptr = nullptr;
    alignas(ASTAllocator) unsigned char src_storage[sizeof(ASTAllocator)];
    src_ptr = new (src_storage) ASTAllocator(256);
    {
        ASTAllocator dst(32);
        auto* old_node = new (dst.allocate<TestNode>()) TestNode(1);
        CHECK(old_node->valid());
        new (dst.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing))) CleanupThing(1);

        auto* n2 = new (src_ptr->allocate<TestNode>()) TestNode(2);
        new (src_ptr->allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing))) CleanupThing(2);

        // Move assignment destroys the destination's existing objects, then
        // takes over the source's objects/blocks.
        dst = std::move(*src_ptr);
        CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 1);
        CHECK(g_cleanup_called.load(std::memory_order_relaxed) == 1);
        CHECK(n2->valid());

        // Reusing moved-from source allocates fresh blocks safely.
        auto* n3 = new (src_ptr->allocate<TestNode>()) TestNode(3);
        CHECK(n3->valid());
    }
    // ~dst destroyed n2; n3 belongs to the source (src_ptr), still alive until
    // the move below.
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 2);
    CHECK(g_cleanup_called.load(std::memory_order_relaxed) == 2);

    // Move construction transfers remaining ownership (n3); source destructor
    // is a no-op for moved objects.
    {
        ASTAllocator moved(std::move(*src_ptr));
        auto* n4 = new (moved.allocate<TestNode>()) TestNode(4);
        CHECK(n4->valid());
    }
    // ~moved destroyed n3 and n4.
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 4);
    src_ptr->~ASTAllocator();
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 4);
}

void test_tls_stale_after_clear_and_address_reuse() {
    reset_counters();
    // Placement-new reuse of the same address must not hit a stale TLS shard
    // from the destroyed allocator instance.
    alignas(ASTAllocator) unsigned char storage[sizeof(ASTAllocator)];
    auto* a = new (storage) ASTAllocator(128);
    auto* n1 = new (a->allocate<TestNode>()) TestNode(1);
    CHECK(n1->valid());
    a->~ASTAllocator();
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 1);
    auto* b = new (storage) ASTAllocator(64);
    auto* n2 = new (b->allocate<TestNode>()) TestNode(2);
    CHECK(n2->valid());
    b->clear();
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 2);
    auto* n3 = new (b->allocate<TestNode>()) TestNode(3);
    CHECK(n3->valid());
    b->~ASTAllocator();
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 3);
}

class Barrier {
public:
    explicit Barrier(int threads) : threads_(threads), waiting_(0), generation_(0) {}
    void wait() {
        std::unique_lock<std::mutex> lock(mutex_);
        const int gen = generation_;
        if (++waiting_ == threads_) {
            waiting_ = 0;
            ++generation_;
            cv_.notify_all();
        } else {
            cv_.wait(lock, [&] { return generation_ != gen; });
        }
    }
private:
    int threads_;
    int waiting_;
    int generation_;
    std::mutex mutex_;
    std::condition_variable cv_;
};

struct SharedPointerRecord {
    std::uintptr_t begin;
    std::size_t size;
    std::size_t alignment;
};

void run_parallel_alloc_cycles(int nthreads, int cycles, int per_thread) {
    ASTAllocator alloc(256); // tiny batch: many block reservations
    Barrier barrier(nthreads + 1);

    std::vector<std::thread> threads;
    threads.reserve(nthreads);
    std::vector<std::vector<SharedPointerRecord>> records(nthreads);
    std::atomic<int> bad_alignment{0};
    std::atomic<int> bad_magic{0};
    std::atomic<int> allocated_total{0};

    for (int t = 0; t < nthreads; ++t) {
        threads.emplace_back([&, t]() {
            for (int c = 0; c < cycles; ++c) {
                auto& recs = records[t];
                recs.clear();
                recs.reserve(per_thread + 4);
                std::vector<TestNode*> nodes;
                nodes.reserve(per_thread);
                for (int i = 0; i < per_thread; ++i) {
                    const int id = t * 100000 + c * 1000 + i;
                    std::size_t align = (i % 7 == 0) ? 64 : ((i % 3 == 0) ? 32 : alignof(TestNode));
                    char* mem = alloc.allocate_size(sizeof(TestNode), align);
                    if (!is_aligned(mem, align)) bad_alignment.fetch_add(1, std::memory_order_relaxed);
                    auto* n = new (mem) TestNode(id);
                    nodes.push_back(n);
                    recs.push_back({reinterpret_cast<std::uintptr_t>(mem), sizeof(TestNode), align});
                }
                // oversized allocations from half the threads
                if (t % 2 == 0) {
                    char* big = alloc.allocate_released_size(2048 + t, 64);
                    if (!is_aligned(big, 64)) bad_alignment.fetch_add(1, std::memory_order_relaxed);
                    std::memset(big, 0x3c, 2048 + t);
                    recs.push_back({reinterpret_cast<std::uintptr_t>(big), 2048 + static_cast<std::size_t>(t), 64});
                }
                // cleanup registered from each thread
                auto* cleaned = new (alloc.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing_checked))) CleanupThing(77);
                if (!is_aligned(cleaned, alignof(CleanupThing))) bad_alignment.fetch_add(1, std::memory_order_relaxed);
                allocated_total.fetch_add(per_thread + (t % 2 == 0 ? 1 : 0), std::memory_order_relaxed);

                for (auto* n : nodes) {
                    if (!n->valid()) bad_magic.fetch_add(1, std::memory_order_relaxed);
                }

                // Wait for all threads to finish allocating, then main verifies
                // disjointness and clears before the next cycle starts.
                barrier.wait(); // allocation done
                barrier.wait(); // clear done
            }
        });
    }

    for (int c = 0; c < cycles; ++c) {
        barrier.wait(); // all threads allocated
        // Check disjointness/alignment of all live allocations for this cycle.
        std::vector<SharedPointerRecord> all;
        for (auto& recs : records) all.insert(all.end(), recs.begin(), recs.end());
        std::sort(all.begin(), all.end(), [](const SharedPointerRecord& a, const SharedPointerRecord& b) {
            return a.begin < b.begin;
        });
        for (std::size_t i = 0; i < all.size(); ++i) {
            CHECK(all[i].alignment == 0 || (all[i].begin % all[i].alignment) == 0);
            if (i > 0) {
                const auto prev_end = all[i - 1].begin + all[i - 1].size;
                CHECK(prev_end <= all[i].begin);
            }
        }
        // Every thread's allocate_with_cleanup registered one cleanup per cycle.
        alloc.clear();
        CHECK(g_cleanup_magic_ok.load(std::memory_order_relaxed) == (c + 1) * nthreads);
        CHECK(g_cleanup_called.load(std::memory_order_relaxed) == (c + 1) * nthreads);
        // Destructors for this cycle ran exactly once (released oversize nodes
        // were not registered).
        const int expected_nodes = (c + 1) * nthreads * per_thread;
        CHECK(g_node_destroyed.load(std::memory_order_relaxed) == expected_nodes);
        barrier.wait(); // allow threads to continue next cycle
    }

    for (auto& th : threads) th.join();
    CHECK(bad_alignment.load(std::memory_order_relaxed) == 0);
    CHECK(bad_magic.load(std::memory_order_relaxed) == 0);
    CHECK(allocated_total.load(std::memory_order_relaxed) == cycles * nthreads * per_thread + cycles * ((nthreads + 1) / 2));
    // Final destructor must not destroy release-cycle nodes again.
    const int before = g_node_destroyed.load(std::memory_order_relaxed);
    // allocate one more and let scope destructor destroy it
    auto* final_node = new (alloc.allocate<TestNode>()) TestNode(424242);
    CHECK(final_node->valid());
    (void) before;
}

void test_parallel_shared_allocator() {
    reset_counters();
    const int nthreads = 8;
    const int cycles = 3;
    const int per_thread = 120;
    run_parallel_alloc_cycles(nthreads, cycles, per_thread);
    CHECK(g_cleanup_magic_ok.load(std::memory_order_relaxed) == cycles * nthreads);
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == cycles * nthreads * per_thread + 1);
}

void test_parallel_worker_merge_and_move() {
    reset_counters();
    ASTAllocator* alloc = new ASTAllocator(512);
    const int nthreads = 6;
    const int per_thread = 200;
    Barrier barrier(nthreads + 1);
    std::vector<std::thread> threads;
    for (int t = 0; t < nthreads; ++t) {
        threads.emplace_back([&, t]() {
            for (int i = 0; i < per_thread; ++i) {
                const int id = t * 10000 + i;
                auto* n = new (alloc->allocate<TestNode>()) TestNode(id);
                if (!n->valid()) g_cleanup_magic_ok.fetch_add(1000, std::memory_order_relaxed);
                if (i % 50 == 0) {
                    auto* c = new (alloc->allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing_checked))) CleanupThing(77);
                    CHECK(is_aligned(c, alignof(CleanupThing)));
                }
            }
            barrier.wait();
        });
    }
    barrier.wait();
    for (auto& th : threads) th.join();

    // Merge worker-local bump shards into a new owning ASTAllocator via move,
    // leaving the origin empty/shutdown-safe.
    std::unique_ptr<ASTAllocator> merged(new ASTAllocator(std::move(*alloc)));
    delete alloc; // moved-from destructor must not run worker destructors
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 0);
    merged->clear();
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == nthreads * per_thread);
    CHECK(g_cleanup_magic_ok.load(std::memory_order_relaxed) == nthreads * (per_thread / 50));
    CHECK(g_cleanup_called.load(std::memory_order_relaxed) == nthreads * (per_thread / 50));
}

void test_rollback_mode() {
    reset_counters();
    setenv("CHEM_DISABLE_PARALLEL_ALLOC", "1", 1);
    {
        ASTAllocator alloc(128);
        const int nthreads = 4;
        const int per_thread = 80;
        Barrier barrier(nthreads + 1);
        std::vector<std::thread> threads;
        for (int t = 0; t < nthreads; ++t) {
            threads.emplace_back([&, t]() {
                for (int i = 0; i < per_thread; ++i) {
                    auto* n = new (alloc.allocate<TestNode>()) TestNode(t * 1000 + i);
                    CHECK(n->valid());
                    CHECK(is_aligned(n, alignof(TestNode)));
                    if (i % 40 == 0) {
                        auto* c = new (alloc.allocate_with_cleanup(sizeof(CleanupThing), alignof(CleanupThing), reinterpret_cast<void*>(cleanup_thing_checked))) CleanupThing(77);
                        CHECK(c->id_ == 77);
                    }
                }
                barrier.wait();
            });
        }
        barrier.wait();
        for (auto& th : threads) th.join();
        CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 0);
        alloc.clear();
        CHECK(g_node_destroyed.load(std::memory_order_relaxed) == nthreads * per_thread);
        CHECK(g_cleanup_magic_ok.load(std::memory_order_relaxed) == nthreads * 2);
        auto* after = new (alloc.allocate<TestNode>()) TestNode(5);
        CHECK(after->valid());
    }
    CHECK(g_node_destroyed.load(std::memory_order_relaxed) == 4 * 80 + 1);
    unsetenv("CHEM_DISABLE_PARALLEL_ALLOC");
}

} // namespace

int main() {
    std::printf("allocator_tests: start\n");
    test_basic_contract();
    test_clear_and_destruct_order();
    test_alignment_and_oversize();
    test_move_semantics();
    test_tls_stale_after_clear_and_address_reuse();
    test_parallel_shared_allocator();
    test_parallel_worker_merge_and_move();
    test_rollback_mode();
    if (failures != 0) {
        std::fprintf(stderr, "allocator_tests: FAILED (%d checks)\n", failures);
        return 1;
    }
    std::printf("allocator_tests: OK\n");
    return 0;
}
