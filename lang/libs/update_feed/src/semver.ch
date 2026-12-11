// P8.2b version comparison.
//
// Contract (deliberately a strict subset of Semantic Versioning 2.0.0):
//   version   := core [ "-" prerelease ] [ "+" build ]
//   core      := major "." minor "." patch
//   major/minor/patch are decimal u64 with no leading zero (except "0").
//   prerelease/build are dot-separated identifiers of [0-9A-Za-z-]; an
//   identifier may not be empty.
//
// Comparison:
//   1. Compare major, minor, patch numerically.
//   2. A version without a prerelease is greater than the same core with one.
//   3. Both have prereleases: compare dot-separated identifiers left to right.
//      Numeric identifiers compare numerically; numeric sorts before
//      alphanumeric; alphanumeric identifiers compare by ASCII bytes.
//      If all shared identifiers are equal, the shorter list is smaller.
//   4. Build metadata is ignored.
//
// No range operators ("^", "~", ">=", "*") are accepted; the feed carries one
// concrete version per channel.
public namespace update_feed {

using std::Result;
using std::Unit;
using std::string;
using std::string_view;

struct SemVer {
    var major : u64
    var minor : u64
    var patch : u64
    var prerelease : string
    var has_prerelease : bool
}

func is_digit(c : char) : bool {
    return c >= '0' && c <= '9'
}

func is_identifier_char(c : char) : bool {
    if(c >= '0' && c <= '9') { return true }
    if(c >= 'a' && c <= 'z') { return true }
    if(c >= 'A' && c <= 'Z') { return true }
    return c == '-'
}

func all_digits(text : string_view) : bool {
    if(text.size() == 0u) { return false }
    var i : size_t = 0u
    while(i < text.size()) {
        if(!is_digit(text.at(i))) { return false }
        i = i + 1u
    }
    return true
}

func parse_number(text : string_view, part : string) : Result<u64, UpdateError> {
    if(!all_digits(text)) {
        return Result.Err<u64, UpdateError>(UpdateError.InvalidVersion(
            string(text), join_text(part, " is not a decimal integer")))
    }
    if(text.size() > 1u && text.at(0u) == '0') {
        return Result.Err<u64, UpdateError>(UpdateError.InvalidVersion(
            string(text), join_text(part, " must not have a leading zero")))
    }
    var parsed = text.to_u64()
    if(parsed is Result.Err) {
        return Result.Err<u64, UpdateError>(UpdateError.InvalidVersion(
            string(text), join_text(part, " is out of range")))
    }
    return Result.Ok<u64, UpdateError>(take_u64_str(parsed))
}

func validate_identifiers(text : string_view, label : string, numeric_no_leading_zero : bool) : Result<Unit, UpdateError> {
    if(text.size() == 0u) {
        return Result.Err<Unit, UpdateError>(UpdateError.InvalidVersion(
            string(text), join_text(label, " is empty")))
    }
    var start : size_t = 0u
    var i : size_t = 0u
    while(i <= text.size()) {
        if(i == text.size() || text.at(i) == '.') {
            var part = text.subview(start, i)
            if(part.size() == 0u) {
                return Result.Err<Unit, UpdateError>(UpdateError.InvalidVersion(
                    string(text), join_text(label, " has an empty identifier")))
            }
            if(numeric_no_leading_zero && all_digits(part) && part.size() > 1u && part.at(0u) == '0') {
                return Result.Err<Unit, UpdateError>(UpdateError.InvalidVersion(
                    string(text), join_text(label, " numeric identifiers must not have leading zeros")))
            }
            var j : size_t = 0u
            while(j < part.size()) {
                if(!is_identifier_char(part.at(j))) {
                    return Result.Err<Unit, UpdateError>(UpdateError.InvalidVersion(
                        string(text), join_text(label, " contains an invalid character")))
                }
                j = j + 1u
            }
            start = i + 1u
        }
        i = i + 1u
    }
    return Result.Ok<Unit, UpdateError>(Unit{})
}

func parse_semver(text : string_view) : Result<SemVer, UpdateError> {
    if(text.size() == 0u) {
        return Result.Err<SemVer, UpdateError>(UpdateError.InvalidVersion(string(text), "version is empty"))
    }
    var core_end = text.size()
    var build_start = text.size()
    var plus_mark = string_view("+")
    var plus = text.find_or_npos(&plus_mark)
    if(plus != std::NPOS) {
        core_end = plus
        build_start = plus + 1u
    }
    var pre_start = text.size()
    var dash_mark = string_view("-")
    var dash = text.subview(0u, core_end).find_or_npos(&dash_mark)
    if(dash != std::NPOS) {
        pre_start = dash + 1u
        core_end = dash
    }

    var core = text.subview(0u, core_end)
    var dot = string_view(".")
    var first = core.find_or_npos(&dot)
    if(first == std::NPOS) {
        return Result.Err<SemVer, UpdateError>(UpdateError.InvalidVersion(
            string(text), "expected MAJOR.MINOR.PATCH"))
    }
    var second_rel = core.subview(first + 1u, core.size()).find_or_npos(&dot)
    if(second_rel == std::NPOS) {
        return Result.Err<SemVer, UpdateError>(UpdateError.InvalidVersion(
            string(text), "expected MAJOR.MINOR.PATCH"))
    }
    var second = first + 1u + second_rel
    if(core.subview(second + 1u, core.size()).find_or_npos(&dot) != std::NPOS) {
        return Result.Err<SemVer, UpdateError>(UpdateError.InvalidVersion(
            string(text), "core version has more than three components"))
    }

    var major_r = parse_number(core.subview(0u, first), "major")
    if(major_r is Result.Err) { return Result.Err<SemVer, UpdateError>(err_value(major_r)) }
    var minor_r = parse_number(core.subview(first + 1u, second), "minor")
    if(minor_r is Result.Err) { return Result.Err<SemVer, UpdateError>(err_value(minor_r)) }
    var patch_r = parse_number(core.subview(second + 1u, core.size()), "patch")
    if(patch_r is Result.Err) { return Result.Err<SemVer, UpdateError>(err_value(patch_r)) }

    var major = ok_value(major_r)
    var minor = ok_value(minor_r)
    var patch = ok_value(patch_r)

    var prerelease = string()
    var has_prerelease = false
    if(pre_start != text.size()) {
        var pre = text.subview(pre_start, build_start)
        var v = validate_identifiers(pre, "prerelease", true)
        if(v is Result.Err) { return Result.Err<SemVer, UpdateError>(err_value_unit(v)) }
        prerelease = string(pre)
        has_prerelease = true
    }
    if(build_start != text.size()) {
        var build = text.subview(build_start, text.size())
        var v = validate_identifiers(build, "build metadata", false)
        if(v is Result.Err) { return Result.Err<SemVer, UpdateError>(err_value_unit(v)) }
    }

    return Result.Ok<SemVer, UpdateError>(SemVer {
        major : major, minor : minor, patch : patch,
        prerelease : prerelease, has_prerelease : has_prerelease
    })
}

// Local Result payload extraction helpers. Chemical cannot bind a generic
// `Err` payload inside a non-generic function, but these concrete helpers can.
func take_u64_str(r : Result<u64, string_view>) : u64 {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_i64_str(r : Result<i64, string_view>) : i64 {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func ok_value(r : Result<u64, UpdateError>) : u64 { return take_u64(r) }
func err_value(r : Result<u64, UpdateError>) : UpdateError { return take_error_u64(r) }
func err_value_unit(r : Result<Unit, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func empty_semver() : SemVer {
    return SemVer { major : 0u64, minor : 0u64, patch : 0u64,
                    prerelease : string(), has_prerelease : false }
}

func take_semver(r : Result<SemVer, UpdateError>) : SemVer {
    var Ok(v) = r else unsafe { unreachable }
    return v
}

func take_error_semver(r : Result<SemVer, UpdateError>) : UpdateError {
    var Err(e) = r else unsafe { unreachable }
    return e
}

func compare_prerelease(a : string_view, b : string_view) : int {
    var ai : size_t = 0u
    var bi : size_t = 0u
    var dot = string_view(".")
    while(true) {
        var a_end = a.subview(ai, a.size()).find_or_npos(&dot)
        if(a_end != std::NPOS) { a_end = ai + a_end } else { a_end = a.size() }
        var b_end = b.subview(bi, b.size()).find_or_npos(&dot)
        if(b_end != std::NPOS) { b_end = bi + b_end } else { b_end = b.size() }

        var ap = a.subview(ai, a_end)
        var bp = b.subview(bi, b_end)
        var a_num = all_digits(ap)
        var b_num = all_digits(bp)
        if(a_num && b_num) {
            var av = ap.to_u64()
            var bv = bp.to_u64()
            var a_val : u64 = 0u
            var b_val : u64 = 0u
            if(av is Result.Ok) { a_val = take_u64_str(av) }
            if(bv is Result.Ok) { b_val = take_u64_str(bv) }
            if(a_val < b_val) { return -1 }
            if(a_val > b_val) { return 1 }
        } else if(a_num != b_num) {
            if(a_num) { return -1 }
            return 1
        } else {
            var n = ap.size()
            if(bp.size() < n) { n = bp.size() }
            var i : size_t = 0u
            while(i < n) {
                var ac = ap.at(i)
                var bc = bp.at(i)
                if(ac < bc) { return -1 }
                if(ac > bc) { return 1 }
                i = i + 1u
            }
            if(ap.size() < bp.size()) { return -1 }
            if(ap.size() > bp.size()) { return 1 }
        }

        var a_done = a_end == a.size()
        var b_done = b_end == b.size()
        if(a_done && b_done) { return 0 }
        if(a_done) { return -1 }
        if(b_done) { return 1 }
        ai = a_end + 1u
        bi = b_end + 1u
    }
    return 0
}

/// Compare two valid versions: -1 if a < b, 0 if equal, 1 if a > b.
public func compare_versions(a : string_view, b : string_view) : Result<int, UpdateError> {
    var ar = parse_semver(a)
    if(ar is Result.Err) {
        return Result.Err<int, UpdateError>(take_error_semver(ar))
    }
    var br = parse_semver(b)
    if(br is Result.Err) {
        return Result.Err<int, UpdateError>(take_error_semver(br))
    }
    var av = take_semver(ar)
    var bv = take_semver(br)

    if(av.major < bv.major) { return Result.Ok<int, UpdateError>(-1) }
    if(av.major > bv.major) { return Result.Ok<int, UpdateError>(1) }
    if(av.minor < bv.minor) { return Result.Ok<int, UpdateError>(-1) }
    if(av.minor > bv.minor) { return Result.Ok<int, UpdateError>(1) }
    if(av.patch < bv.patch) { return Result.Ok<int, UpdateError>(-1) }
    if(av.patch > bv.patch) { return Result.Ok<int, UpdateError>(1) }

    if(!av.has_prerelease && !bv.has_prerelease) { return Result.Ok<int, UpdateError>(0) }
    if(!av.has_prerelease) { return Result.Ok<int, UpdateError>(1) }
    if(!bv.has_prerelease) { return Result.Ok<int, UpdateError>(-1) }
    return Result.Ok<int, UpdateError>(
        compare_prerelease(av.prerelease.to_view(), bv.prerelease.to_view()))
}

} // namespace update_feed
