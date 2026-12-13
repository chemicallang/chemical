// Integer/float casts must follow C signedness, not the LLVM bit pattern.
// Before this regression, the LLVM backend emitted SIToFP for every
// integer-to-float cast, so 128u8 became -128.0f, and FPToSI for every
// float-to-integer cast, so a positive value cast to u32 used the signed path.
// The Vulkan offscreen color path exposed the u8 case (`Color.rgba(64,128,192,255)`).

@test
public func unsigned_integer_to_float_zero_extends(env : &mut TestEnv) {
    var a : u8 = 128u8
    var b : u16 = 65535u16
    if((a as float) != 128.0f) { env.error("u8 128u8 as float must be 128.0") }
    if((b as float) != 65535.0f) { env.error("u16 65535u16 as float must be 65535.0") }
}

@test
public func signed_integer_to_float_sign_extends(env : &mut TestEnv) {
    var a : i8 = -1i8
    var b : i16 = -2i16
    if((a as float) != -1.0f) { env.error("i8 -1i8 as float must be -1.0") }
    if((b as float) != -2.0f) { env.error("i16 -2i16 as float must be -2.0") }
}

@test
public func float_to_unsigned_integer_uses_unsigned_conversion(env : &mut TestEnv) {
    var a = 200.0f as u8
    var b = 200.0f as u32
    if(a != 200u8) { env.error("200.0f as u8 must be 200") }
    if(b != 200u32) { env.error("200.0f as u32 must be 200") }
}

@test
public func float_to_signed_integer_uses_signed_conversion(env : &mut TestEnv) {
    var a = -1.0f as i8
    var b = -2.0f as i32
    if(a != -1i8) { env.error("-1.0f as i8 must be -1") }
    if(b != -2i32) { env.error("-2.0f as i32 must be -2") }
}
