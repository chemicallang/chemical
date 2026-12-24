using std::Option;
using std::Result;
using std::string;
using std::vector;

// A pattern-bound variant payload (`var Some(id) = o`) is an alias into `o`, not a
// value that owns a drop flag of its own: whatever takes the payload must clear the
// *variant's* flag. Before aggregate initializers handled that, a payload moved into
// a struct field was freed twice — once by the field, once by the variant at scope
// exit ("free(): double free detected in tcache").
struct DestructureBox {
    var id : string
}

func destructure_long_text() : string {
    var s = string()
    s.append_view("0123456789abcdefghijklmnopqrstuvwxyz-0123456789abcdef")
    return s
}

func destructure_size_of(v : string) : size_t {
    return v.size()
}

// A pattern-bound reference payload (`Some(p)` from `Option<&T>`) must be used
// as the reference value itself. Taking the address of the payload slot passes
// `&&T` and makes the method read the pointer bytes as the struct (TCC returns
// a wrong result; LLVM can SIGSEGV). Regression for the MIR receiver lowering.
struct DestructureProbe {
    var x : int
    public func matches(&self, value : int) : bool { return self.x == value }
}

func destructure_probe_switch(o : Option<&DestructureProbe>, value : int) : bool {
    switch(o) {
        Some(p) => { return p.matches(value) }
        None() => { }
    }
    return false
}

func destructure_probe_binding(o : Option<&DestructureProbe>, value : int) : bool {
    if(o is Option.None) { return false }
    var Some(p) = o else unsafe { unreachable }
    return p.matches(value)
}

@test
public func destructure_reference_receiver_uses_the_pointer(env : &mut TestEnv) {
    var probe = DestructureProbe { x : 7 }
    var o = Option.Some<&DestructureProbe>(&mut probe)
    if(!destructure_probe_switch(o, 7)) {
        env.error("switch-bound &T receiver did not match")
    }
    if(!destructure_probe_binding(o, 7)) {
        env.error("var-bound &T receiver did not match")
    }
    if(destructure_probe_switch(o, 8) || destructure_probe_binding(o, 8)) {
        env.error("&T receiver ignored the pointed-to value")
    }
}

// A field moved out of a pattern-bound payload leaves the payload's variant
// owning the rest of the payload. The variant must not free the moved field
// too (double free), and the remaining fields must still be freed - exactly
// once, even when the move happens inside a nested block.
var destructure_field_drops = 0

struct DestructureCounted {
    var value : int
    @delete
    func delete(&mut self) {
        unsafe { destructure_field_drops = destructure_field_drops + 1 }
    }
}

struct DestructureCountedPayload {
    var items : vector<string>
    var other : DestructureCounted
}

struct DestructurePayload {
    var items : vector<string>
    var other : string
}

struct DestructureNested {
    var inner : DestructurePayload
}

// `other` is long enough to live on the heap, so reading it after the payload
// was dropped is a real heap-use-after-free (a short string would be inline).
func make_destructure_payload() : Result<DestructurePayload, string> {
    var v = vector<string>()
    v.push(string("alpha"))
    return Result.Ok(DestructurePayload { items : v, other : destructure_long_text() })
}

func make_destructure_nested() : Result<DestructureNested, string> {
    var v = vector<string>()
    v.push(string("alpha"))
    return Result.Ok(DestructureNested {
        inner : DestructurePayload { items : v, other : string("world") }
    })
}

func make_destructure_counted() : Result<DestructureCountedPayload, string> {
    var v = vector<string>()
    v.push(string("alpha"))
    return Result.Ok(DestructureCountedPayload {
        items : v,
        other : DestructureCounted { value : 7 }
    })
}

func test_destructure_move() {
    test("a field moved out of a destructured payload is freed once", () => {
        var r = make_destructure_payload()
        var Ok(h) = r else return false
        var moved = h.items
        return moved.size() == 1u
    })

    test("moving a field drops the remaining payload fields exactly once", () => {
        unsafe { destructure_field_drops = 0 }
        {
            var r = make_destructure_counted()
            var Ok(h) = r else return false
            var moved = h.items
            if(moved.size() != 1u) { return false }
        }
        var drops = unsafe(destructure_field_drops)
        return drops == 1
    })

    // The payload slots are owned by the pattern's scope, not by the `if` block
    // where the move happens: reading the other field afterwards stays valid.
    test("a destructured payload stays usable after a move in a nested block", () => {
        var r = make_destructure_payload()
        var Ok(h) = r else return false
        if(true) {
            var moved = h.items
            if(moved.size() != 1u) { return false }
        }
        return h.other.equals_view("0123456789abcdefghijklmnopqrstuvwxyz-0123456789abcdef")
    })

    test("a nested field moved out of a destructured payload is freed once", () => {
        var r = make_destructure_nested()
        var Ok(h) = r else return false
        var moved = h.inner.items
        return moved.size() == 1u
    })

    test("a field moved out of a switch payload is freed once", () => {
        var r = make_destructure_payload()
        switch(r) {
            Ok(h) => { var moved = h.items; return moved.size() == 1u }
            Err(e) => { return false }
        }
    })

    test("a destructured payload moved into a struct field stays intact", () => {
        var o = Option.Some<string>(destructure_long_text())
        var Some(id) = o else unsafe { unreachable }
        var box = DestructureBox { id : id }
        return box.id.size() == 53u
    })

    test("a destructured payload passed by value keeps its bytes", () => {
        var o = Option.Some<string>(destructure_long_text())
        var Some(id) = o else unsafe { unreachable }
        return destructure_size_of(id) == 53u
    })

    test("a destructured payload pushed into a vector keeps its bytes", () => {
        var o = Option.Some<string>(destructure_long_text())
        var Some(id) = o else unsafe { unreachable }
        var v = vector<string>()
        v.push(id)
        var first = v.get_ptr(0u)
        return v.size() == 1u && unsafe(first.size()) == 53u
    })

    test("a pattern-bound reference receiver passes the pointer itself", () => {
        var probe = DestructureProbe { x : 7 }
        var o = Option.Some<&DestructureProbe>(&mut probe)
        return destructure_probe_switch(o, 7) && destructure_probe_binding(o, 7) &&
               !destructure_probe_switch(o, 8) && !destructure_probe_binding(o, 8)
    })

    test("destructured payloads moved into structs survive allocator churn", () => {
        var idx = 0
        while(idx < 200) {
            var o = Option.Some<string>(destructure_long_text())
            var Some(id) = o else unsafe { unreachable }
            var box = DestructureBox { id : id }
            if(box.id.size() != 53u) { return false }
            idx += 1
        }
        return true
    })
}
