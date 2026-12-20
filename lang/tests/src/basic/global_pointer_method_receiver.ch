// A method call whose receiver is a module-level pointer global must pass the
// pointer *value*, not the address of the variable holding it.
//
// Before this regression, `global_vec.size()` lowered the receiver to
// `&global_vec` (`**vector`), so the callee read the pointer slot as a vector:
// TCC printed a garbage size and LLVM printed 0. The mutating form
// (`global_vec.push_back(...)`) aborted with `realloc(): invalid pointer`.

using std::vector;

var global_vec : *mut vector<int> = null

@test
func method_call_on_global_pointer_uses_the_pointer_value(env : &mut TestEnv) {
    unsafe {
        global_vec = new vector<int>()
        global_vec.push_back(1)
        global_vec.push_back(2)
        global_vec.push_back(3)
        var size = global_vec.size()
        if(size != 3u) {
            env.error("global_vec.size() must see the vector, not the pointer slot")
        }
        delete global_vec
        global_vec = null
    }
}
