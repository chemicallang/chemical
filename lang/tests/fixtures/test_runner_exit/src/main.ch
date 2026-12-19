// End-to-end fixture for `scripts/test-runner-exit.sh`.
//
// The @test runner must turn a failing suite into a non-zero process exit so CI
// can see it. This app has one test that always passes and one that fails only
// when EXPECT_TEST_FAILURE is set, so the script can assert both exit codes from
// the same binary.

using std::Option;

@test
public func always_passes(env : &mut TestEnv) {
    if(1 + 1 != 2) {
        env.error("arithmetic is broken")
    }
}

@test
public func fails_when_requested(env : &mut TestEnv) {
    var value = environment::get("EXPECT_TEST_FAILURE")
    if(value is Option.Some) {
        env.error("EXPECT_TEST_FAILURE is set, so this test must fail")
    }
}

public func main(argc : int, argv : **char) : int {
    return unsafe(test_runner(argc, argv))
}
