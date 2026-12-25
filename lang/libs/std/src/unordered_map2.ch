public namespace std {

public struct unordered_map_node<Key : Hashable + Eq, Value> {
    var key : Key;
    var value : Value;
    var next : *mut unordered_map_node<Key, Value>; // Pointer to next node in the chain
};

public comptime const LOAD_FACTOR_THRESHOLD2 : float = 0.75f

// The bucket count the first `resize` allocates. It has to be a power of two, because
// every bucket index is `hash & (capacity - 1)`.
public comptime const INITIAL_CAPACITY : size_t = 16u

public struct unordered_map<Key : Hashable + Eq, Value> {

    // The bucket table and its size fields are the map invariant.
    internal var table : *mut *mut unordered_map_node<Key, Value>; // Array of buckets (pointers to linked lists)
    internal var capacity : size_t;
    internal var _size : size_t;

    func hash_now(&self, key : &Key) : size_t {
        return key.hash()
    }

    func hash_with_capacity(&self, key : &Key) : size_t {
        return (hash_now(key) & (capacity - 1));
    }

    func compare_now(key : &Key, key2 : &Key) : bool {
        return key.equals(key2)
    }

    // Fallible resize: leaves the map untouched and returns false on overflow
    // or allocation failure.
    func try_resize(&mut self) : bool {
        // SAFETY: capacity overflow is rejected, the allocation is null-checked,
        // and the old table is freed only after every node is rehashed.
        unsafe {
            if(capacity > ((0 as size_t) - 1) / 2) {
                return false
            }
            var newCapacity = capacity * 2;
            if(newCapacity == 0) {
                newCapacity = INITIAL_CAPACITY;
            }
            if(newCapacity > ((0 as size_t) - 1) / sizeof(*mut unordered_map_node<Key, Value>)) {
                return false
            }
            var newTable = unsafe(malloc(newCapacity * sizeof(*mut unordered_map_node<Key, Value>))) as *mut *mut unordered_map_node<Key, Value>;
            if(newTable == null) {
                return false
            }
            unsafe { memset(newTable, 0, newCapacity * sizeof(*mut unordered_map_node<Key, Value>)) };
            for (var i = 0; i < capacity; i++) {
                var currentNode = table[i];
                while (currentNode != null) {
                    var nextNode = currentNode.next;
                    var index = hash_now(&currentNode.key) & (newCapacity - 1);
                    currentNode.next = newTable[index];
                    newTable[index] = currentNode;
                    currentNode = nextNode;
                }
            }
            dealloc table;
            table = newTable;
            capacity = newCapacity;
            return true
        }
    }

    // Resize and rehash
    func resize(&mut self) : void {
        unsafe {
            if(capacity > ((0 as size_t) - 1) / 2) {
                panic("unordered_map capacity overflow")
            }
            var newCapacity = capacity * 2;
            // The FIRST resize of an empty map doubles zero, which is still zero, so the
            // new table was a `malloc(0)` and `capacity` stayed 0. Every bucket index is
            // `hash & (capacity - 1)`, and at capacity 0 that mask is SIZE_MAX -- so the
            // index became the whole hash and `table[index]` read one hash out of bounds.
            //
            // Seeding the first allocation is the fix. It must be a power of two, for the
            // same mask.
            if(newCapacity == 0) {
                newCapacity = INITIAL_CAPACITY;
            }
            if(newCapacity > ((0 as size_t) - 1) / sizeof(*mut unordered_map_node<Key, Value>)) {
                panic("unordered_map capacity overflow")
            }
            var newTable = unsafe(malloc(newCapacity * sizeof(*mut unordered_map_node<Key, Value>))) as *mut *mut unordered_map_node<Key, Value>;
            if(newTable == null) {
                panic("failed to allocate unordered_map table")
            }

            // Initialize new table to nullptr (empty buckets)
            unsafe { memset(newTable, 0, newCapacity * sizeof(*mut unordered_map_node<Key, Value>)) };

            // Rehash all elements into the new table
            for (var i = 0; i < capacity; i++) {
                var currentNode = table[i];
                while (currentNode != null) {
                    var nextNode = currentNode.next; // Save next pointer before re-linking

                    var index = hash_now(&currentNode.key) & (newCapacity - 1);
                    // Reinsert the node into the new table's bucket chain
                    currentNode.next = newTable[index];
                    newTable[index] = currentNode;

                    currentNode = nextNode;
                }
            }

            // Free old table
            dealloc table;
            table = newTable;
            capacity = newCapacity;

        }
    }

    @make
    func make() {
        const cap = 16u
        const allocated = unsafe(malloc(cap * sizeof(*mut unordered_map_node<Key, Value>))) as *mut *mut unordered_map_node<Key, Value>;
        if(allocated == null) {
            unsafe(panic("failed to allocate unordered_map table"))
        }
        unsafe { memset(allocated, 0, cap * sizeof(*mut unordered_map_node<Key, Value>)) };
        return unordered_map<Key, Value> {
            table : allocated,
            capacity : cap,
            _size : 0
        }
    }

    @delete
    func delete(&self) {
        unsafe {
            // Free all nodes in the chains
            for (var i = 0; i < capacity; i++) {
                var currentNode = table[i];
                while (currentNode != null) {
                    var nextNode = currentNode.next;
                    // Run the node's generated destructor (key/value fields), then free it.
                    destruct currentNode
                    dealloc currentNode;
                    currentNode = nextNode;
                }
            }
            dealloc table;

        }
    }

    // Fallible insert. Returns false on allocation/capacity failure; the map
    // is left unchanged and the passed key/value are dropped by the caller
    // frame (no leak).
    func try_insert(&mut self, key : Key, value : Value) : bool {
        // SAFETY: the table has room after try_resize; the node allocation is
        // null-checked before placement, and an existing key drops the old
        // value before taking ownership of the new one.
        unsafe {
            if ((_size as float) / capacity > LOAD_FACTOR_THRESHOLD2) {
                if(!try_resize()) { return false }
            }

            var index = hash_with_capacity(&key);
            var currentNode = table[index];

            while (currentNode != null) {
                if (compare_now(&currentNode.key, &key)) {
                    destruct &mut currentNode.value
                    currentNode.value = value;
                    return true;
                }
                currentNode = currentNode.next;
            }

            const newNode = unsafe(malloc(sizeof(unordered_map_node<Key, Value>))) as *mut unordered_map_node<Key, Value>;
            if(newNode == null) {
                return false
            }
            new (newNode) unordered_map_node<Key, Value> {
                key : key,
                value : value,
                next : table[index]
            }
            table[index] = newNode;
            _size++;
            return true
        }
    }

    // Insert or update a key-value pair
    func insert(&mut self, key : Key, value : Value) {
        unsafe {

            if ((_size as float) / capacity > LOAD_FACTOR_THRESHOLD2) {
                resize();
            }

            var index = hash_with_capacity(&key);
            var currentNode = table[index];

            // Check if the key already exists in the chain, and update if so
            while (currentNode != null) {
                if (compare_now(&currentNode.key, &key)) {
                    destruct &mut currentNode.value
                    currentNode.value = value; // Update value
                    return;
                }
                currentNode = currentNode.next;
            }

            // Insert the new node at the front of the chain
            const newNode = unsafe(malloc(sizeof(unordered_map_node<Key, Value>))) as *mut unordered_map_node<Key, Value>;
            if(newNode == null) {
                panic("failed to allocate unordered_map node")
            }
            new (newNode) unordered_map_node<Key, Value> {
                key : key,
                value : value,
                next : table[index]
            }
            table[index] = newNode;
            _size++;

        }
    }

    func get_ptr(&self, key : &Key) : *mut Value {
        unsafe {
            var index : size_t = hash_with_capacity(key);
            var currentNode = table[index];
            while (currentNode != null) {
                if (compare_now(&currentNode.key, key)) {
                    return &raw mut currentNode.value;
                }
                currentNode = currentNode.next;
            }
            return null;

        }
    }

    /** Safe lookup: missing keys return `None` instead of a null pointer. */
    public func get(&self, key : &Key) : Option<&Value> {
        const ptr = get_ptr(key)
        if(ptr == null) { return Option.None<&Value>() }
        return Option.Some<&Value>(unsafe(&*ptr))
    }

    public func get_mut(&mut self, key : &Key) : Option<&mut Value> {
        const ptr = get_ptr(key)
        if(ptr == null) { return Option.None<&mut Value>() }
        return Option.Some<&mut Value>(unsafe(&mut *ptr))
    }

    // Returns exclusive references to two values under distinct keys. Equal
    // keys, missing keys and the defensive same-node case return Absent;
    // distinct keys in a map always resolve to distinct nodes, so the
    // references cannot alias.
    public func get_disjoint_mut(&mut self, key1 : &Key, key2 : &Key) : mut_pair<'self, Value> {
        if(compare_now(key1, key2)) {
            return mut_pair.Absent<'self, Value>()
        }
        const p1 = get_ptr(key1)
        const p2 = get_ptr(key2)
        if(p1 == null || p2 == null || p1 == p2) {
            return mut_pair.Absent<'self, Value>()
        }
        return mut_pair.Present<'self, Value>(
            unsafe(&mut *p1),
            unsafe(&mut *p2)
        )
    }

    public func at_mut(&mut self, key : &Key) : &mut Value {
        const ptr = get_ptr(key)
        if(ptr == null) { unsafe(panic("map key not found")) }
        return unsafe(&mut *ptr)
    }

    func at(&self, key : &Key) : &Value {
        const ptr = get_ptr(key)
        if(ptr == null) { unsafe(panic("map key not found")) }
        return unsafe(&*ptr)
    }

    // The node address is stable across later inserts/resizes; callers may keep
    // the returned key pointer for the map's lifetime. Used by page-owned
    // parameter storage, which needs a key view that outlives the caller.
    func get_key_ptr(&self, key : &Key) : *mut Key {
        unsafe {
            var index : size_t = hash_with_capacity(key);
            var currentNode = table[index];
            while (currentNode != null) {
                if (compare_now(&currentNode.key, key)) {
                    return &raw mut currentNode.key;
                }
                currentNode = currentNode.next;
            }
            return null;

        }
    }

    // Find a value by key
    // `find` copies the stored value into the caller slot. Restrict it to
    // Copy values: a bitwise copy of an owning value would be destroyed twice.
    func find(&self, key : &Key, value : &mut Value) : bool where Value : Copy {
        const ptr = get_ptr(key)
        if(ptr != null) {
            unsafe { *value = *ptr; }
            return true;
        } else {
            return false;
        }
    }

    func contains(&self, key : &Key) : bool {
        return get_ptr(key) != null
    }

    // Remove a key-value pair
    func erase(&mut self, key : &Key) : bool {
        unsafe {
            var index : size_t = hash_with_capacity(key);
            var currentNode = table[index];
            var previousNode : *mut unordered_map_node<Key, Value> = null;

            while (currentNode != null) {
                if (compare_now(&currentNode.key, key)) {
                    if (previousNode != null) {
                        previousNode.next = currentNode.next; // Unlink the node
                    } else {
                        table[index] = currentNode.next; // Remove from the front of the chain
                    }
                    // Run the node's generated destructor, then free it.
                    destruct currentNode
                    dealloc currentNode;
                    _size--;
                    return true;
                }
                previousNode = currentNode;
                currentNode = currentNode.next;
            }
            return false;

        }
    }

    // Remove all key-value pairs
    func clear(&mut self) : void {
        unsafe {
            for (var i = 0; i < capacity; i++) {
                var currentNode = table[i];
                while (currentNode != null) {
                    var nextNode = currentNode.next;
                    // Run the node's generated destructor, then free it.
                    destruct currentNode
                    dealloc currentNode;
                    currentNode = nextNode;
                }
                table[i] = null;
            }
            _size = 0;

        }
    }

    // Get the size of the map
    func size(&self) : size_t {
        return _size;
    }

    // check if the map is empty
    func empty(&self) : bool {
        return _size == 0;
    }

    // Check if the map is empty
    func isEmpty(&self) : bool {
        return _size == 0;
    }

    func iterator(&self) : unordered_map_iterator<Key, Value> {
        unsafe {
            var it = unordered_map_iterator<Key, Value> {
                map : &raw self,
                bucket : 0,
                node : null
            }
            // find first non-empty bucket
            while (it.bucket < capacity && table[it.bucket] == null) {
                it.bucket += 1;
            }
            if (it.bucket < capacity) {
                it.node = table[it.bucket];
            } else {
                it.node = null; // end
            }
            return it;

        }
    }

    impl core::iterable::Iterable<unordered_map_node<Key, Value>, unordered_map_iterator<Key, Value>> for unordered_map<Key, Value> {

        func begin(&self) : unordered_map_iterator<Key, Value> {
            return iterator()
        }

        func valid(&self, c : unordered_map_iterator<Key, Value>) : bool {
            return c.valid()
        }

        func current(&self, c : unordered_map_iterator<Key, Value>) : &unordered_map_node<Key, Value> {
            return unsafe(&*c.node)
        }

        func next(&self, c : unordered_map_iterator<Key, Value>) : unordered_map_iterator<Key, Value> {
            // TODO: without explicit type it doesn't work
            var next_cursor : unordered_map_iterator<Key, Value> = c
            next_cursor.next()
            return next_cursor
        }

    }

    impl core::iterable::ReversibleIterable<unordered_map_node<Key, Value>, unordered_map_iterator<Key, Value>> for unordered_map<Key, Value> {
        func rbegin(&self) : unordered_map_iterator<Key, Value> {
            var it = iterator()
            var prev : unordered_map_iterator<Key, Value> = it
            while (it.valid()) {
                prev = it
                it.next()
            }
            return prev
        }

        func previous(&self, c : unordered_map_iterator<Key, Value>) : unordered_map_iterator<Key, Value> {
            var it = iterator()
            var prev : unordered_map_iterator<Key, Value> = unordered_map_iterator<Key, Value> {
                map : &raw self,
                bucket : 0,
                node : null
            }
            while (it.valid()) {
                if (it.bucket == c.bucket && it.node == c.node) {
                    return prev
                }
                prev = it
                it.next()
            }
            return prev
        }

        func count(&self) : size_t {
            return size()
        }
    }

};

public struct unordered_map_iterator<Key, Value> {

    internal var map : *unordered_map<Key, Value>;
    internal var bucket : size_t;
    internal var node : *mut unordered_map_node<Key, Value>;

    func next(&mut self) {
        if (node == null) {
            return;
        }
        unsafe {
            // if there is a next node in chain, go there
            if (node.next != null) {
                node = node.next;
                return;
            }

            // otherwise scan forward for next non-empty bucket
            bucket += 1;
            while (bucket < map.capacity && map.table[bucket] == null) {
                bucket += 1;
            }

            if (bucket < map.capacity) {
                node = map.table[bucket];
            } else {
                node = null; // reached end
            }
        }
    }

    // accessors
    public func key(&self) : &Key {
        return unsafe(&node.key);
    }
    public func value(&self) : &Value {
        return unsafe(&node.value);
    }
    public func valid(&self) : bool {
        return node != null;
    }
    public func size(&self) : size_t {
        return unsafe(map.size())
    }

};


unsafe impl<Key, Value> Send for unordered_map<Key, Value> where Key: Send, Value: Send { }
unsafe impl<Key, Value> Sync for unordered_map<Key, Value> where Key: Sync, Value: Sync { }
}
