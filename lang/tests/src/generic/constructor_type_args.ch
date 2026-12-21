// Regression: the type of `Type<Arg>.make(...)` must carry `Arg`. It used to be
// a bare `Type<>`, which still resolved member calls through the concrete linked
// container but made generic inference through `&mut Type<T>` impossible.
public interface InferenceTransport {
    func send(&mut self, out : &mut int) : bool
}

public struct InferenceFake {
    var calls : int

    @make func make() : InferenceFake { return InferenceFake { calls : 0 } }
}

impl InferenceTransport for InferenceFake {
    func send(&mut self, out : &mut int) : bool {
        self.calls = self.calls + 1
        *out = self.calls
        return true
    }
}

public struct InferenceClient<T : InferenceTransport> {
    var transport : T

    @make func make(transport_ : T) : InferenceClient<T> {
        return InferenceClient<T> { transport : transport_ }
    }

    public func ping(&mut self) : int {
        var out = 0
        if(self.transport.send(&mut out)) { return out }
        return -1
    }
}

func <T : InferenceTransport> drive(c : &mut InferenceClient<T>) : int {
    return c.ping()
}

@test
public func constructor_type_keeps_receiver_generic_args(env : &mut TestEnv) {
    var fake = InferenceFake.make()
    var client = InferenceClient<InferenceFake>.make(fake)
    if(drive(&mut client) != 1) {
        env.error("generic inference through &mut InferenceClient<T> must work")
    }
}
