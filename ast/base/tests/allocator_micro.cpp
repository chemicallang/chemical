// Copyright (c) Chemical Language Foundation 2025.
//
// Allocator hot-loop micro benchmark (exploratory; not a market claim).
// Compares the default per-thread sharded bump path against the internal
// rollback path selected by CHEM_DISABLE_PARALLEL_ALLOC=1.
//
// Build (standalone, no LLVM/parser):
//   g++ -std=c++20 -O2 -I. -Iinclude -Ilib/tsl-ordered-map -Ilib/ctpl \
//       -Ilib/rang -Ilib/libtcc/include ast/base/ASTAllocator.cpp \
//       ast/base/tests/allocator_micro.cpp -o allocator_micro -pthread

#include "ast/base/ASTAllocator.h"
#include "ast/base/BatchAllocator.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <new>
#include <thread>
#include <vector>

ASTAny::~ASTAny() = default;

namespace {

class BenchNode : public ASTAny {
public:
    ASTAnyKind any_kind() override { return ASTAnyKind::Node; }
    unsigned long long a = 0;
    unsigned long long b = 0;
};

struct BenchCleanup {
    unsigned long long v;
};

std::atomic<int> g_cleanup_calls{0};

void bench_cleanup(void* p) {
    auto* c = static_cast<BenchCleanup*>(p);
    g_cleanup_calls.fetch_add(static_cast<int>(c->v & 1u), std::memory_order_relaxed);
}

class Barrier {
public:
    explicit Barrier(int n) : n_(n), waiting_(0), gen_(0) {}
    void wait() {
        std::unique_lock<std::mutex> lk(m_);
        int g = gen_;
        if (++waiting_ == n_) {
            waiting_ = 0;
            gen_++;
            cv_.notify_all();
        } else {
            cv_.wait(lk, [&] { return gen_ != g; });
        }
    }
private:
    int n_, waiting_, gen_;
    std::mutex m_;
    std::condition_variable cv_;
};

using Clock = std::chrono::steady_clock;

double ns_per(Clock::duration d, long long ops) {
    return std::chrono::duration<double, std::nano>(d).count() / static_cast<double>(ops);
}

void run_single(int cycles, int per_cycle) {
    ASTAllocator alloc(100000);
    std::vector<double> alloc_ns, clear_ns;
    alloc_ns.reserve(cycles);
    clear_ns.reserve(cycles);
    for (int c = 0; c < cycles; ++c) {
        auto t0 = Clock::now();
        for (int i = 0; i < per_cycle; ++i) {
            char* mem = alloc.allocate_size(sizeof(BenchNode), alignof(BenchNode));
            auto* n = new (mem) BenchNode();
            n->a = static_cast<unsigned long long>(i);
            n->b = static_cast<unsigned long long>(c);
        }
        auto t1 = Clock::now();
        alloc.clear();
        auto t2 = Clock::now();
        alloc_ns.push_back(ns_per(t1 - t0, per_cycle));
        clear_ns.push_back(ns_per(t2 - t1, per_cycle));
    }
    std::printf("single_alloc_ns_per_op %.3f\n", alloc_ns[alloc_ns.size() / 2]);
    std::printf("single_clear_ns_per_op %.3f\n", clear_ns[clear_ns.size() / 2]);
}

void run_cleanup(int cycles, int per_cycle) {
    ASTAllocator alloc(100000);
    std::vector<double> ns;
    for (int c = 0; c < cycles; ++c) {
        auto t0 = Clock::now();
        for (int i = 0; i < per_cycle; ++i) {
            char* mem = alloc.allocate_with_cleanup(sizeof(BenchCleanup), alignof(BenchCleanup),
                                                   reinterpret_cast<void*>(bench_cleanup));
            auto* b = new (mem) BenchCleanup{static_cast<unsigned long long>(i)};
            b->v ^= static_cast<unsigned long long>(c);
        }
        auto t1 = Clock::now();
        alloc.clear();
        auto t2 = Clock::now();
        ns.push_back(ns_per(t2 - t0, per_cycle));
    }
    std::printf("cleanup_alloc_clear_ns_per_op %.3f\n", ns[ns.size() / 2]);
}

void run_str(int cycles, int per_cycle) {
    ASTAllocator alloc(100000);
    std::vector<double> ns;
    for (int c = 0; c < cycles; ++c) {
        auto t0 = Clock::now();
        for (int i = 0; i < per_cycle; ++i) {
            char* p = alloc.allocate_str("identifier", 10);
            if (p[0] != 'i') std::abort();
        }
        auto t1 = Clock::now();
        alloc.clear();
        ns.push_back(ns_per(t1 - t0, per_cycle));
    }
    std::printf("str_alloc_ns_per_op %.3f\n", ns[ns.size() / 2]);
}

void run_parallel(int nthreads, int cycles, int per_thread) {
    ASTAllocator alloc(100000);
    Barrier barrier(nthreads + 1);
    std::vector<std::thread> threads;
    std::vector<std::vector<double>> alloc_samples(nthreads);
    std::vector<double> clear_samples;
    std::atomic<long long> checksum{0};

    for (int t = 0; t < nthreads; ++t) {
        threads.emplace_back([&, t]() {
            for (int c = 0; c < cycles; ++c) {
                barrier.wait(); // main ready
                auto t0 = Clock::now();
                unsigned long long local = 0;
                for (int i = 0; i < per_thread; ++i) {
                    char* mem = alloc.allocate_size(sizeof(BenchNode), alignof(BenchNode));
                    auto* n = new (mem) BenchNode();
                    n->a = static_cast<unsigned long long>(i);
                    n->b = static_cast<unsigned long long>(t + c);
                    local += n->a ^ n->b;
                }
                auto t1 = Clock::now();
                checksum.fetch_add(static_cast<long long>(local), std::memory_order_relaxed);
                alloc_samples[t].push_back(std::chrono::duration<double, std::nano>(t1 - t0).count());
                barrier.wait(); // allocation done
                barrier.wait(); // main clear done
            }
        });
    }

    for (int c = 0; c < cycles; ++c) {
        barrier.wait();
        barrier.wait(); // wait for all threads allocation timed
        auto t0 = Clock::now();
        alloc.clear();
        auto t1 = Clock::now();
        clear_samples.push_back(std::chrono::duration<double, std::nano>(t1 - t0).count());
        barrier.wait();
    }
    for (auto& th : threads) th.join();

    double max_median_thread_ns = 0.0;
    for (auto& s : alloc_samples) {
        std::vector<double> sorted = s;
        std::sort(sorted.begin(), sorted.end());
        const double med = sorted[sorted.size() / 2];
        if (med > max_median_thread_ns) max_median_thread_ns = med;
    }
    // The wall allocation phase is bounded by the slowest thread's time here
    // because all threads start/stop together at the barrier.
    std::printf("parallel_threads %d\n", nthreads);
    std::printf("parallel_slowest_thread_alloc_ns_per_op %.3f\n",
                max_median_thread_ns / static_cast<double>(per_thread));
    std::printf("parallel_clear_median_ms %.3f\n",
                clear_samples[clear_samples.size() / 2] / 1e6);
    std::printf("parallel_checksum_nonzero %d\n", checksum.load() != 0 ? 1 : 0);
    std::printf("cleanup_calls_nonzero %d\n", g_cleanup_calls.load() != 0 ? 1 : 0);
}

} // namespace

int main() {
    const bool disabled = std::getenv("CHEM_DISABLE_PARALLEL_ALLOC") != nullptr &&
                          std::getenv("CHEM_DISABLE_PARALLEL_ALLOC")[0] != '\0' &&
                          std::strcmp(std::getenv("CHEM_DISABLE_PARALLEL_ALLOC"), "0") != 0;
    std::printf("mode %s\n", disabled ? "rollback_single_mutex" : "sharded_thread_arenas");
    run_single(7, 200000);
    run_cleanup(5, 100000);
    run_str(5, 100000);
    run_parallel(8, 5, 100000);
    return 0;
}
