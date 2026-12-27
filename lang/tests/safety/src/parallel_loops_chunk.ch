// A1.17 positive chunk-pattern tests: `a.chunk(i, W)` + `a.chunk_count(W)`
// over vector and mut_span, including a final short chunk and empty input.

using std::string;

@test
func parallel_loops_chunk_vector_and_mut_span(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\nfunc chunk_vec() : int {\n    var v = vector<int>()\n    v.push(1); v.push(2); v.push(3); v.push(4); v.push(5)\n    par simd for (var i : u64 = 0u64; i < v.chunk_count(2 as size_t); i++) {\n        var c = v.chunk(i as size_t, 2 as size_t)\n        var x = c[0]\n        c[0] = x * 2\n    }\n    return v.at(0) + v.at(1) + v.at(2) + v.at(3) + v.at(4)\n}\nfunc chunk_ms() : int {\n    var v = vector<int>()\n    v.push(1); v.push(2); v.push(3); v.push(4); v.push(5)\n    var ms = v.as_mut_span()\n    simd for (var i : u64 = 0u64; i < ms.chunk_count(2 as size_t); i++) {\n        var c = ms.chunk(i as size_t, 2 as size_t)\n        var x = c[0]\n        c[0] = x * 2\n    }\n    return v.at(0) + v.at(1) + v.at(2) + v.at(3) + v.at(4)\n}\nfunc empty_chunk() : int {\n    var v = vector<int>()\n    par for (var i : u64 = 0u64; i < v.chunk_count(2 as size_t); i++) {\n        var c = v.chunk(i as size_t, 2 as size_t)\n        var x = c[0]\n        c[0] = x\n    }\n    return 0\n}\npublic func main() : int {\n    if(chunk_vec() != 24) { return 1 }\n    if(chunk_ms() != 24) { return 2 }\n    if(empty_chunk() != 0) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "parallel_loops_chunk", ch, &mut out)
    if(rc != 0) {
        env.error("chunk patterns over vector/mut_span failed parity")
    }
}
