// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include "ASTAny.h"
#include "utils/inline_attr.h"
#include "BatchAllocator.h"

/**
 * ASTAllocator is supposed to be the simplest class that allows
 * to allocate different AST classes, It stores pointers to the allocated
 * memory to auto destruct them when the allocator dies, when the allocator
 * dies, everything allocated with it dies automatically
 */
class ASTAllocator final : public BatchAllocator {
public:

    /**
     * constructor
     */
    ASTAllocator(
        std::size_t heapBatchSize
    );

    /**
     * move constructor
     */
    ASTAllocator(
        ASTAllocator&& other
    ) noexcept;

    /**
     * move assignment
     */
    ASTAllocator& operator =(ASTAllocator&& other) noexcept;

    /**
     * the method to use to allocate a type
     */
    template<typename T>
    FORCE_INLINE T* allocate() {
        static_assert(std::is_base_of<ASTAny, T>::value, "T must derived from ASTAny");
        return (T*) (void*) allocate_size(sizeof(T), alignof(T));
    }

    /**
     * allocate a pointer with given object size and store the pointer
     * the pointer is considered pointing to ASTAny object, which is virtually destructed
     * at the destruction of this ASTAllocator
     */
    char* allocate_size(std::size_t obj_size, std::size_t alignment);

    /**
     * allocates a pointer with given object size and store the cleanup function
     * the pointer is considered an instance for the given cleanup function, this cleanup
     * function will be called at destruction of this Allocator with the allocated pointer as
     * an argument
     */
    char* allocate_with_cleanup(std::size_t obj_size, std::size_t alignment, void* cleanup_fn);

    /**
     * will store the given pointer to destruct when the allocator dies
     */
    void store_ptr(ASTAny* ptr);

    /**
     * stores the cleanup function to be called at destruction
     */
    void store_cleanup_fn(void* instance, void* cleanup_fn);

    /**
     * when called, will free everything, and make this allocator available
     * for more allocations, basically reusing previously allocated memory
     */
    void clear();

    /**
      * destructor
      */
    ~ASTAllocator();

protected:

    /**
     * pointer vector size, default 1000 pointers are allocated
     */
    static constexpr unsigned int PTR_VEC_SIZE = 1000;

    /**
     * destructs the pointer storage across every shard (creation order, then
     * insertion order within each shard)
     */
    void destruct_ptr_storage();

    /**
     * destructs clean up functions across every shard
     */
    void destruct_cleanup_storage();

};
