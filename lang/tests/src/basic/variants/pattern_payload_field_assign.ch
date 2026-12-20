// Regression: assigning a pattern-bound payload into a struct field is a move.
// `var Some(id) = o` aliases o's payload; `box.id = id` used to copy the bytes
// without clearing o's drop flag, so the field and the Option both freed the
// string at scope exit ("free(): double free detected in tcache 2").
using std::Option;
using std::string;

struct PatternPayloadBox {
    var id : string
}

func pattern_payload_long_text() : string {
    var s = string()
    s.append_view("0123456789abcdefghijklmnopqrstuvwxyz-0123456789abcdef")
    return s
}

func pattern_payload_fill(box : &mut PatternPayloadBox) {
    var o = Option.Some<string>(pattern_payload_long_text())
    var Some(id) = o else unsafe { unreachable }
    box.id = id
}

@test
public func pattern_payload_assigned_to_field_is_owned_once(env : &mut TestEnv) {
    var box = PatternPayloadBox { id : string() }
    pattern_payload_fill(&mut box)
    if(box.id.size() != 53u) {
        env.error("the assigned payload lost its bytes")
    }
}
