func has_flag(argc : int, argv : **char, flag : *char) : bool {
    var i = 1
    while(i < argc) {
        if(unsafe(strcmp(argv[i], flag)) == 0) { return true }
        i += 1
    }
    return false
}

func run_executable_tests() {

    // ---------------------------------
    // Basic language that should work
    // Constructs that are mostly C like
    // ----------------------------------
    run_common_tests();
    run_native_common_tests();
    test_char_ptr_strings();
    test_sizeof_variables();
    test_language_features();
    test_downloaded_module()
    test_deref_pass_func_call()
    // C++ interop needs the native linker; the interpreter cannot call into it
    test_external_cpp_function();
    test_variadic_default_promotions();


    test_variant_native();
    test_destructure_move();
    test_move_through_pointer();
    test_static_external();
    // -------------------------------------------
    // Extended Syntax
    // this syntax is mostly present in languages like C++ and Rust
    // -------------------------------------------
    test_temp_view_lifetime()
    test_temp_arg_destruct()
    test_temp_member_destruct()
    test_native_generic_specifics();
    test_native_generic_fn_field();
    test_native_generic_fn_reference();
    test_native_generic_composite_field();
    test_native_generic_nested_fn_type();
    test_native_generic_static_fn();
    // the generic/impl-dispatch regressions (loop expressions, impl-only method
    // calls, by-value generic structs, loop cleanup) are pure language tests and
    // live in ./common, so every backend covers them
    // async/await is tested by the dedicated suite
    // (lang/tests/async, run via ./scripts/test.sh --async), because both
    // lowering backends need their own build.
    test_imported_modules();
    test_modules_import();
    test_external_interfaces();
    test_capturing_lambda();

    // --------------------------------------
    // Comptime and Compiler Intrinsics Stuff
    // --------------------------------------
    // test_macros() lives in ./common (pure comptime test, covered on all backends)
    test_comptime_intrinsics()

    // --------------------------------------
    // Language Helpers
    // may or may not be part of the standard library
    // --------------------------------------
    test_atomics();

    // --------------------------------------
    // Standard Library and Complicated stuff
    // --------------------------------------
    test_for_in()
    test_strings();
    test_slices();
    test_clone_impls();
    test_hashing();
    test_vectors();
    test_array_refs();
    test_phantom_data();
    test_array_assignment();
    test_large_array_partial_init();
    test_large_array_nested_templates();
    test_large_array_nested_above_64();
    test_large_array_flat_inner();
    test_array_field_element_assignment();
    test_nested_array_element_assignment();
    test_pointer_to_array();
    test_optional_type();
    test_result_type();
    test_unordered_map();
    test_ordered_map();
    test_mem();
    test_deque();
    test_conversions();
    test_conversion_overflow();
    test_thread_pool()
    test_time_types();
    test_allocator();
    test_recursive_mutex();
    test_string_expr();
    test_unsafe_value_semantics();

}

public func main(argc : int, argv : **char) : int {

    var skip_seq = has_flag(argc, argv, "--skip-sequential") || has_flag(argc, argv, "-skip-sequential")

    if(!skip_seq && argc <= 1) {
        run_executable_tests()
        // print a separator
        unsafe { printf("\n") };
    }
    // this will trigger tests with @test annotation
    unsafe(test_runner(argc, argv))
    if(argc <= 1 && !skip_seq) {
        // this will print the test stats
        print_test_stats();
    }
    return 0;
}
