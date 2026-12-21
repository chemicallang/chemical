using namespace std;
using namespace fs;

// The extern statvfs() writes the *whole* platform C `struct statvfs` into the
// Chemical fs::Statvfs object. Putting a canary immediately after it in the
// same struct turns any size mismatch into a deterministic failure: when the
// Chemical struct was 88 bytes and the C one 112, statvfs() overwrote the
// canary (and, in an optimized LLVM caller, a saved register -> SIGSEGV).
@direct_init
struct StatvfsProbe {
    var st : Statvfs
    var canary : u64
}

const STATVFS_CANARY : u64 = 0x5AFEC0DE12345678u64

@test
func test_fs_statvfs_matches_c_struct_size(env : &mut TestEnv) {
    var probe : StatvfsProbe
    probe.canary = STATVFS_CANARY
    var root : *char = "/"
    var rc = unsafe { fs::statvfs(root, &raw mut probe.st) }
    expect_true(env, rc == 0, "statvfs(\"/\") failed")
    expect_true(env, probe.st.f_bsize > 0u, "statvfs should fill f_bsize")
    expect_true(env, probe.canary == STATVFS_CANARY, "statvfs wrote past fs::Statvfs: the C struct is larger")
}
