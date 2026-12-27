// JSON DOM workload — safe-tier Chemical parse + canonical compact print.
// 0 unsafe tokens in benchmark source; std json owns the DOM/parser internals.
using std::string;

public func main() : int {
    var text = string(intrinsics::embed_file("fixture.json"))
    var parsed = json::parse_with_limit(text.to_view(), 1048576u)
    if(parsed is std::Result.Err) {
        return 1
    }
    var Ok(value) = parsed else return 2
    var out = json::stringify(&value)
    out.append('\n')
    var w = write_stdout(&out)
    if(w is std::Result.Err) {
        return 3
    }
    return 0
}
