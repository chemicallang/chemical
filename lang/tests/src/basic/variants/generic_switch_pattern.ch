// Regression: a switch over a variant inside a generic function must bind its
// pattern variables positionally. Pattern names are local bindings (or `_`),
// not payload parameter names, so looking them up by name in the instantiated
// member failed for `Err(_)` and for `Err(code)` (the payload is `error`).
using std::Result;

public interface PatternStore {
    func read(&mut self) : Result<int, int>
}

public struct PatternOk {
    var value : int

    @make func make() : PatternOk { return PatternOk { value : 7 } }
}

impl PatternStore for PatternOk {
    func read(&mut self) : Result<int, int> {
        return Result.Ok<int, int>(self.value)
    }
}

public struct PatternErr {
    var code : int

    @make func make() : PatternErr { return PatternErr { code : 3 } }
}

impl PatternStore for PatternErr {
    func read(&mut self) : Result<int, int> {
        return Result.Err<int, int>(self.code)
    }
}

func <T : PatternStore> pattern_wildcard(t : &mut T) : int {
    var answer = t.read()
    switch(answer) {
        Ok(value) => { return value }
        Err(_) => { return -1 }
    }
    return 0
}

func <T : PatternStore> pattern_named_binding(t : &mut T) : int {
    var answer = t.read()
    switch(answer) {
        Ok(found) => { return found }
        Err(code) => { return code }
    }
    return 0
}

@test
public func generic_switch_patterns_bind_positionally(env : &mut TestEnv) {
    var ok = PatternOk.make()
    var err = PatternErr.make()
    if(pattern_wildcard<PatternOk>(&mut ok) != 7) {
        env.error("Ok(value) must bind the payload")
    }
    if(pattern_wildcard<PatternErr>(&mut err) != -1) {
        env.error("Err(_) must match the wildcard")
    }
    if(pattern_named_binding<PatternOk>(&mut ok) != 7) {
        env.error("Ok(found) must bind the payload")
    }
    if(pattern_named_binding<PatternErr>(&mut err) != 3) {
        env.error("Err(code) must bind the payload")
    }
}
