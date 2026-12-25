public namespace std {

public struct ordered_map_node<Key : Hashable + Eq, Value> {
    var key : Key;
    var value : Value;
    var hash_next : *mut ordered_map_node<Key, Value>;
    var order_prev : *mut ordered_map_node<Key, Value>;
    var order_next : *mut ordered_map_node<Key, Value>;
};

public comptime const ORDERED_LOAD_FACTOR_THRESHOLD : float = 0.75f

public struct ordered_map<Key : Hashable + Eq, Value> {

    // The bucket table, size and insertion-order links are the map invariant.
    internal var table : *mut *mut ordered_map_node<Key, Value>;
    internal var capacity : size_t;
    internal var _size : size_t;
    internal var head : *mut ordered_map_node<Key, Value>;
    internal var tail : *mut ordered_map_node<Key, Value>;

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
                newCapacity = 16
            }
            if(newCapacity > ((0 as size_t) - 1) / sizeof(*mut ordered_map_node<Key, Value>)) {
                return false
            }
            var newTable = unsafe(malloc(newCapacity * sizeof(*mut ordered_map_node<Key, Value>))) as *mut *mut ordered_map_node<Key, Value>;
            if(newTable == null) {
                return false
            }
            unsafe { memset(newTable, 0, newCapacity * sizeof(*mut ordered_map_node<Key, Value>)) };

            var node = head;
            while (node != null) {
                var nextNode = node.order_next;
                var index = hash_now(&node.key) & (newCapacity - 1);
                node.hash_next = newTable[index];
                newTable[index] = node;
                node = nextNode;
            }

            dealloc table;
            table = newTable;
            capacity = newCapacity;
            return true
        }
    }

    func resize(&mut self) : void {
        unsafe {
            if(capacity > ((0 as size_t) - 1) / 2) {
                panic("ordered_map capacity overflow")
            }
            var newCapacity = capacity * 2;
            if(newCapacity == 0) {
                newCapacity = 16
            }
            if(newCapacity > ((0 as size_t) - 1) / sizeof(*mut ordered_map_node<Key, Value>)) {
                panic("ordered_map capacity overflow")
            }
            var newTable = unsafe(malloc(newCapacity * sizeof(*mut ordered_map_node<Key, Value>))) as *mut *mut ordered_map_node<Key, Value>;
            if(newTable == null) {
                panic("failed to allocate ordered_map table")
            }
            unsafe { memset(newTable, 0, newCapacity * sizeof(*mut ordered_map_node<Key, Value>)) };

            var node = head;
            while (node != null) {
                var nextNode = node.order_next;
                var index = hash_now(&node.key) & (newCapacity - 1);
                node.hash_next = newTable[index];
                newTable[index] = node;
                node = nextNode;
            }

            dealloc table;
            table = newTable;
            capacity = newCapacity;
    
        }
    }

    @make
    func make() {
        const cap = 16u
        const allocated = unsafe(malloc(cap * sizeof(*mut ordered_map_node<Key, Value>))) as *mut *mut ordered_map_node<Key, Value>;
        if(allocated == null) {
            unsafe(panic("failed to allocate ordered_map table"))
        }
        unsafe { memset(allocated, 0, cap * sizeof(*mut ordered_map_node<Key, Value>)) };
        return ordered_map<Key, Value> {
            table : allocated,
            capacity : cap,
            _size : 0,
            head : null,
            tail : null
        }
    }

    @delete
    func delete(&self) {
        unsafe {
            var node = head;
            while (node != null) {
                var nextNode = node.order_next;
                destruct node
                dealloc node;
                node = nextNode;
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
            if ((_size as float) / capacity > ORDERED_LOAD_FACTOR_THRESHOLD) {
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
                currentNode = currentNode.hash_next;
            }

            const newNode = unsafe(malloc(sizeof(ordered_map_node<Key, Value>))) as *mut ordered_map_node<Key, Value>;
            if(newNode == null) {
                return false
            }
            new (newNode) ordered_map_node<Key, Value> {
                key : key,
                value : value,
                hash_next : table[index],
                order_prev : tail,
                order_next : null
            }
            table[index] = newNode;
            if (tail != null) {
                tail.order_next = newNode;
            } else {
                head = newNode;
            }
            tail = newNode;
            _size++;
            return true
        }
    }

    func insert(&mut self, key : Key, value : Value) {
        unsafe {
            if ((_size as float) / capacity > ORDERED_LOAD_FACTOR_THRESHOLD) {
                resize();
            }

            var index = hash_with_capacity(&key);
            var currentNode = table[index];

            while (currentNode != null) {
                if (compare_now(&currentNode.key, &key)) {
                    destruct &mut currentNode.value
                    currentNode.value = value;
                    return;
                }
                currentNode = currentNode.hash_next;
            }

            const newNode = unsafe(malloc(sizeof(ordered_map_node<Key, Value>))) as *mut ordered_map_node<Key, Value>;
            if(newNode == null) {
                panic("failed to allocate ordered_map node")
            }
            new (newNode) ordered_map_node<Key, Value> {
                key : key,
                value : value,
                hash_next : table[index],
                order_prev : tail,
                order_next : null
            }
            table[index] = newNode;
            if (tail != null) {
                tail.order_next = newNode;
            } else {
                head = newNode;
            }
            tail = newNode;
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
                currentNode = currentNode.hash_next;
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

    func erase(&mut self, key : &Key) : bool {
        unsafe {
        var index : size_t = hash_with_capacity(key);
        var currentNode = table[index];
        var previousNode : *mut ordered_map_node<Key, Value> = null;

        while (currentNode != null) {
            if (compare_now(&currentNode.key, key)) {
                if (previousNode != null) {
                    previousNode.hash_next = currentNode.hash_next;
                } else {
                    table[index] = currentNode.hash_next;
                }

                var prev = currentNode.order_prev;
                var next = currentNode.order_next;
                if (prev != null) {
                    prev.order_next = next;
                } else {
                    head = next;
                }
                if (next != null) {
                    next.order_prev = prev;
                } else {
                    tail = prev;
                }

                destruct currentNode
                dealloc currentNode;
                _size--;
                return true;
            }
            previousNode = currentNode;
            currentNode = currentNode.hash_next;
        }
        return false;
        }
    }

    func clear(&mut self) : void {
        unsafe {
        var node = head;
        while (node != null) {
            var nextNode = node.order_next;
            destruct node
            dealloc node;
            node = nextNode;
        }
        for (var i = 0; i < capacity; i++) {
            table[i] = null;
        }
        head = null;
        tail = null;
        _size = 0;
        }
    }

    func size(&self) : size_t {
        return _size;
    }

    func empty(&self) : bool {
        return _size == 0;
    }

    func isEmpty(&self) : bool {
        return _size == 0;
    }

    func iterator(&self) : ordered_map_iterator<Key, Value> {
        return ordered_map_iterator<Key, Value> {
            node : head
        }
    }

    impl core::iterable::Iterable<ordered_map_node<Key, Value>, ordered_map_iterator<Key, Value>> for ordered_map<Key, Value> {

        func begin(&self) : ordered_map_iterator<Key, Value> {
            return iterator()
        }

        func valid(&self, c : ordered_map_iterator<Key, Value>) : bool {
            return c.valid()
        }

        func current(&self, c : ordered_map_iterator<Key, Value>) : &ordered_map_node<Key, Value> {
            return unsafe(&*c.node)
        }

        func next(&self, c : ordered_map_iterator<Key, Value>) : ordered_map_iterator<Key, Value> {
            var next_cursor : ordered_map_iterator<Key, Value> = c
            next_cursor.next()
            return next_cursor
        }

    }

    impl core::iterable::ReversibleIterable<ordered_map_node<Key, Value>, ordered_map_iterator<Key, Value>> for ordered_map<Key, Value> {
        func rbegin(&self) : ordered_map_iterator<Key, Value> {
            return ordered_map_iterator<Key, Value> {
                node : tail
            }
        }

        func previous(&self, c : ordered_map_iterator<Key, Value>) : ordered_map_iterator<Key, Value> {
            var prev_cursor : ordered_map_iterator<Key, Value> = c
            prev_cursor.prev()
            return prev_cursor
        }

        func count(&self) : size_t {
            return size()
        }
    }

};

public struct ordered_map_iterator<Key, Value> {

    internal var node : *mut ordered_map_node<Key, Value>;

    func next(&mut self) {
        if (node == null) return;
        unsafe { node = node.order_next; }
    }

    func prev(&mut self) {
        if (node == null) return;
        unsafe { node = node.order_prev; }
    }

    public func key(&self) : &Key {
        return unsafe(&node.key);
    }
    public func value(&self) : &Value {
        return unsafe(&node.value);
    }
    public func valid(&self) : bool {
        return node != null;
    }

};


unsafe impl<Key, Value> Send for ordered_map<Key, Value> where Key: Send, Value: Send { }
unsafe impl<Key, Value> Sync for ordered_map<Key, Value> where Key: Sync, Value: Sync { }
}
