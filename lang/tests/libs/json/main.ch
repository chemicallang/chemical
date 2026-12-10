@test
func test_minimal_json_decodes_fine(env : &mut TestEnv) {
    // Note: the parser stringifies to compact JSON; object keys follow insertion order.
    var input = std::string_view("{\"name\": \"Alice Bob\", \"age\": 30, \"active\": true, \"tags\": [null, false, 1e-2]}");
    var output = std::string_view("{\"name\":\"Alice Bob\",\"age\":30,\"active\":true,\"tags\":[null,false,1e-2]}");
    test_parsed_json_equals(env, &input, &output)
}

@test
func test_array_value_decodes_fine(env : &mut TestEnv) {
    var input = std::string_view("[\"Hendrix Lua\", 29, false]");
    var output = std::string_view("[\"Hendrix Lua\",29,false]");
    test_parsed_json_equals(env, &input, &output)
}

@test
func test_escaped_strings(env : &mut TestEnv) {
    var input = std::string_view("{\"escapes\": \"\\n\\t\\\"\\\\\\/\\b\\f\\r\"}");
    var output = std::string_view("{\"escapes\":\"\\n\\t\\\"\\\\/\\b\\f\\r\"}");
    test_parsed_json_equals(env, &input, &output)
}

@test
func test_unicode_surrogates(env : &mut TestEnv) {
    var input = std::string_view("{\"emoji\": \"\\uD83D\\uDE00\"}");
    var output = std::string_view("{\"emoji\":\"\xf0\x9f\x98\x80\"}");
    test_parsed_json_equals(env, &input, &output)
}

@test
func test_complex_nesting(env : &mut TestEnv) {
    var input = std::string_view("[null,true,{\"a\":[1.0,2.0]},[[]],{}]");
    test_parsed_json_equals(env, &input, &input)
}

@test
func test_large_number(env : &mut TestEnv) {
    var input = std::string_view("123456789012345678901234567890");
    test_parsed_json_equals(env, &input, &input)
}

@test
func test_invalid_trailing_comma(env : &mut TestEnv) {
    var ph = ASTJsonHandler();
    var parser = JsonParser(256, 8192);
    var doc = std::string_view("{\"a\":1,}");
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph));
    if (r.ok) {
        env.error("Expected error for trailing comma");
    }
}

@test
func test_object_in_array_succeeds(env : &mut TestEnv) {
    var input = std::string_view("[{ \"name\" : \"Criminal Joe\" }, 999, true]");
    var output = std::string_view("[{\"name\":\"Criminal Joe\"},999,true]");
    test_parsed_json_equals(env, &input, &output)
}

@test
func test_number_formats(env : &mut TestEnv) {
    const tests = [
        "0",
        "-0",
        "123",
        "-123",
        "1.23",
        "-1.23",
        "1.23e4",
        "1.23E4",
        "1.23e+4",
        "1.23E-4",
        "-1.23e-4"
    ];
    const tests_view = std::span<*char>(tests)
    for (var i = 0; i < tests_view.size(); i++) {
        var input = unsafe(std::string_view(tests[i]));
        test_parsed_json_equals(env, &input, &input);
    }
}

@test
func test_empty_containers(env : &mut TestEnv) {
    test_parsed_json_equals(env, std::string_view("{}"), std::string_view("{}"));
    test_parsed_json_equals(env, std::string_view("[]"), std::string_view("[]"));
}

@test
func test_whitespace_tolerance(env : &mut TestEnv) {
    var input = std::string_view("  {  \"key\"  :  [  1  ,  2  ]  }  ");
    var output = std::string_view("{\"key\":[1,2]}");
    test_parsed_json_equals(env, &input, &output);
}

@test
func test_invalid_trailing_data(env : &mut TestEnv) {
    var ph = ASTJsonHandler();
    var parser = JsonParser(128, 4096);
    var doc = std::string_view("{\"a\":1} trailing");
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph));
    if (r.ok) {
        env.error("Expected error for trailing data");
    }
}

@test
func test_invalid_missing_value(env : &mut TestEnv) {
    var ph = ASTJsonHandler();
    var parser = JsonParser(128, 4096);
    var doc = std::string_view("[1, , 2]");
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph));
    if (r.ok) {
        env.error("Expected error for missing value in array");
    }
}

@test
func test_form_urlencoded_fails_gracefully(env : &mut TestEnv) {
    var ph = ASTJsonHandler();
    var parser = JsonParser(128, 4096);
    var doc = std::string_view("name=howla&username=howla&email=howla%40gmail.com&password=howla&confirm_password=howla");
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph));
    if (r.ok) {
        env.error("Expected error for form-urlencoded data being parsed as JSON");
    } else {
        const msg_view = unsafe(std::string_view(r.msg))
        if (!msg_view.equals("invalid literal")) {
             unsafe(test_env::ffi::log_cstr(env, LogType.Error, r.msg, 0, 0));
        }
    }
}

// ===== High-Level API Tests (json::parse / json::stringify) =====

@test
func test_high_level_parse_stringify(env : &mut TestEnv) {
    var text = std::string_view(" {\"a\": 1, \"b\": [true, null]} ")
    var r = json::parse(text)
    if(r is std::Result.Err) { env.error("json::parse failed"); return }
    var Ok(v) = r else unsafe { unreachable }
    var compact = json::stringify(&v)
    if(!compact.to_view().equals(std::string_view("{\"a\":1,\"b\":[true,null]}"))) {
        env.error("json::stringify mismatch")
        return
    }
    var pretty = json::stringify_pretty(&v)
    var expected = std::string_view("{\n  \"a\": 1,\n  \"b\": [\n    true,\n    null\n  ]\n}")
    if(!pretty.to_view().equals(&expected)) {
        env.error("json::stringify_pretty mismatch")
    }
}

@test
func test_high_level_parse_error(env : &mut TestEnv) {
    var text = std::string_view("{\"a\":}")
    var r = json::parse(text)
    if(r is std::Result.Ok) { env.error("json::parse should fail on invalid json"); return }
    var Err(e) = r else unsafe { unreachable }
    if(e.pos == 0) { env.error("json::parse error should carry a position"); return }
    if(e.message.size() == 0) { env.error("json::parse error should carry a message") }
}

// ===== Encoding Tests (json::stringify) =====

@test
func test_encode_json_null(env : &mut TestEnv) {
    var value = JsonValue.Null()
    var result = json::stringify(&value)
    if(!result.to_view().equals(std::string_view("null"))) {
        env.error("json::stringify(Null) failed")
    }
}

@test
func test_encode_json_bool(env : &mut TestEnv) {
    var t = JsonValue.Bool(true)
    var result_t = json::stringify(&t)
    if(!result_t.to_view().equals(std::string_view("true"))) {
        env.error("json::stringify(true) failed")
    }
    var f = JsonValue.Bool(false)
    var result_f = json::stringify(&f)
    if(!result_f.to_view().equals(std::string_view("false"))) {
        env.error("json::stringify(false) failed")
    }
}

@test
func test_encode_json_number(env : &mut TestEnv) {
    var n = JsonValue.Number(std::string("42"))
    var result = json::stringify(&n)
    if(!result.to_view().equals(std::string_view("42"))) {
        env.error("json::stringify(Number 42) failed")
    }
    var neg = JsonValue.Number(std::string("-7"))
    var result_neg = json::stringify(&neg)
    if(!result_neg.to_view().equals(std::string_view("-7"))) {
        env.error("json::stringify(Number -7) failed")
    }
    var flt = JsonValue.Number(std::string("3.14"))
    var result_flt = json::stringify(&flt)
    if(!result_flt.to_view().equals(std::string_view("3.14"))) {
        env.error("json::stringify(Number 3.14) failed")
    }
}

@test
func test_encode_json_string(env : &mut TestEnv) {
    var s = JsonValue.String(std::string("hello"))
    var result = json::stringify(&s)
    if(!result.to_view().equals(std::string_view("\"hello\""))) {
        env.error("json::stringify(\"hello\") failed")
    }
}

@test
func test_encode_json_string_escaped(env : &mut TestEnv) {
    var s = JsonValue.String(std::string("a\"b\\c"))
    var result = json::stringify(&s)
    if(!result.to_view().equals(std::string_view("\"a\\\"b\\\\c\""))) {
        env.error("json::stringify(escaped string) failed")
    }
}

@test
func test_encode_json_array(env : &mut TestEnv) {
    var arr = std::vector<JsonValue>()
    arr.push(JsonValue.Null())
    arr.push(JsonValue.Bool(true))
    arr.push(JsonValue.Number(std::string("123")))
    var v = JsonValue.Array(arr)
    var result = json::stringify(&v)
    if(!result.to_view().equals(std::string_view("[null,true,123]"))) {
        env.error("json::stringify([null,true,123]) failed")
    }
}

@test
func test_encode_json_empty_array(env : &mut TestEnv) {
    var arr = std::vector<JsonValue>()
    var v = JsonValue.Array(arr)
    var result = json::stringify(&v)
    if(!result.to_view().equals(std::string_view("[]"))) {
        env.error("json::stringify([]) failed")
    }
}

@test
func test_encode_json_object(env : &mut TestEnv) {
    var map = std::ordered_map<std::string, JsonValue>()
    map.insert(std::string("a"), JsonValue.Number(std::string("1")))
    map.insert(std::string("b"), JsonValue.String(std::string("two")))
    var v = JsonValue.Object(map)
    var result = json::stringify(&v)
    var view = result.to_view()
    if(!view.equals(std::string_view("{\"a\":1,\"b\":\"two\"}"))) {
        env.error("json::stringify(object) failed")
    }
}

@test
func test_encode_json_empty_object(env : &mut TestEnv) {
    var map = std::ordered_map<std::string, JsonValue>()
    var v = JsonValue.Object(map)
    var result = json::stringify(&v)
    if(!result.to_view().equals(std::string_view("{}"))) {
        env.error("json::stringify({}) failed")
    }
}

@test
func test_encode_json_nested(env : &mut TestEnv) {
    var inner_arr = std::vector<JsonValue>()
    inner_arr.push(JsonValue.Bool(false))
    inner_arr.push(JsonValue.Null())
    var inner = JsonValue.Array(inner_arr)

    var map = std::ordered_map<std::string, JsonValue>()
    map.insert(std::string("data"), inner)
    map.insert(std::string("count"), JsonValue.Number(std::string("3")))

    var v = JsonValue.Object(map)
    var result = json::stringify(&v)
    var view = result.to_view()
    if(!view.equals(std::string_view("{\"data\":[false,null],\"count\":3}"))) {
        env.error("json::stringify(nested) failed")
    }
}

// ===== Direct Encoder Method Tests =====

@test
func test_encoder_encode_null(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_null()
    if(!(r is std::Result.Ok)) { env.error("encode_null returned error"); return }
    if(!output.to_view().equals(std::string_view("null"))) {
        env.error("encoder.encode_null() failed")
    }
}

@test
func test_encoder_encode_bool(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_bool(true)
    if(!(r is std::Result.Ok)) { env.error("encode_bool returned error"); return }
    if(!output.to_view().equals(std::string_view("true"))) {
        env.error("encoder.encode_bool(true) failed")
    }
}

@test
func test_encoder_encode_u64(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_u64(42u64)
    if(!(r is std::Result.Ok)) { env.error("encode_u64 returned error"); return }
    if(!output.to_view().equals(std::string_view("42"))) {
        env.error("encoder.encode_u64(42) failed")
    }
}

@test
func test_encoder_encode_u64_zero(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_u64(0u64)
    if(!(r is std::Result.Ok)) { env.error("encode_u64 returned error"); return }
    if(!output.to_view().equals(std::string_view("0"))) {
        env.error("encoder.encode_u64(0) failed")
    }
}

@test
func test_encoder_encode_i64(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_i64(-42i64)
    if(!(r is std::Result.Ok)) { env.error("encode_i64 returned error"); return }
    if(!output.to_view().equals(std::string_view("-42"))) {
        env.error("encoder.encode_i64(-42) failed")
    }
}

@test
func test_encoder_encode_i64_negative_zero(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_i64(0i64)
    if(!(r is std::Result.Ok)) { env.error("encode_i64 returned error"); return }
    if(!output.to_view().equals(std::string_view("0"))) {
        env.error("encoder.encode_i64(0) failed")
    }
}

@test
func test_encoder_encode_i64_min(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_i64(-9223372036854775807i64 - 1i64)
    if(!(r is std::Result.Ok)) { env.error("encode_i64 returned error"); return }
    if(!output.to_view().equals(std::string_view("-9223372036854775808"))) {
        env.error("encoder.encode_i64(INT64_MIN) failed")
    }
}

@test
func test_encoder_encode_char(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_char('A')
    if(!(r is std::Result.Ok)) { env.error("encode_char returned error"); return }
    if(!output.to_view().equals(std::string_view("\"A\""))) {
        env.error("encoder.encode_char('A') failed")
    }
}

@test
func test_encoder_encode_str(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_str("hello world")
    if(!(r is std::Result.Ok)) { env.error("encode_str returned error"); return }
    if(!output.to_view().equals(std::string_view("\"hello world\""))) {
        env.error("encoder.encode_str(\"hello world\") failed")
    }
}

@test
func test_encoder_encode_str_escaped(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_str("a\"b\\c\nd")
    if(!(r is std::Result.Ok)) { env.error("encode_str returned error"); return }
    if(!output.to_view().equals(std::string_view("\"a\\\"b\\\\c\\nd\""))) {
        env.error("encoder.encode_str(escaped) failed")
    }
}

@test
func test_encoder_encode_str_of_len(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode_str_of_len("abc", 3u64)
    if(!(r is std::Result.Ok)) { env.error("encode_str_of_len returned error"); return }
    if(!output.to_view().equals(std::string_view("\"abc\""))) {
        env.error("encoder.encode_str_of_len(\"abc\", 3) failed")
    }
}

// ===== Generic Encoder Method Tests =====

@test
func test_encoder_encode_generic_bool(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode<bool>(true)
    if(!(r is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    if(!output.to_view().equals(std::string_view("true"))) {
        env.error("encoder.encode(true) failed")
    }
}

@test
func test_encoder_encode_generic_uint(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode<uint>(42u)
    if(!(r is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    if(!output.to_view().equals(std::string_view("42"))) {
        env.error("encoder.encode(42) failed")
    }
}

@test
func test_encoder_encode_generic_float(env : &mut TestEnv) {
    // floats must round-trip exactly: the emitted text is %.9g, which is the
    // precision required to reproduce the exact float value on decode
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode<float>(3.14f)
    if(!(r is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var pr = unsafe(json::raw::parse(&mut parser, output.data(), output.size(), &mut ph))
    if(!pr.ok) { env.error("float re-parse failed"); return }
    var dec = JsonDecoder { value : &ph.root }
    var res = dec.decode<float>()
    if(res is std::Result.Err) { env.error("float re-decode failed"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(v != 3.14f) {
        env.error("float 3.14f did not round-trip exactly")
    }
}

@test
func test_encoder_encode_generic_double(env : &mut TestEnv) {
    // doubles must round-trip exactly: %.17g preserves the exact binary value,
    // so a value like 0.1+0.2 (0.30000000000000004) is NOT truncated to 0.3
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode<double>(0.1 + 0.2)
    if(!(r is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    if(!output.to_view().equals(std::string_view("0.30000000000000004"))) {
        env.error("double 0.1+0.2 must emit full precision")
        return
    }
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var pr = unsafe(json::raw::parse(&mut parser, output.data(), output.size(), &mut ph))
    if(!pr.ok) { env.error("double re-parse failed"); return }
    var dec = JsonDecoder { value : &ph.root }
    var res = dec.decode<double>()
    if(res is std::Result.Err) { env.error("double re-decode failed"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(v != 0.30000000000000004) {
        env.error("double 0.1+0.2 did not round-trip exactly")
    }
}

@test
func test_encoder_encode_generic_string_view(env : &mut TestEnv) {
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    var r = encoder.encode<std::string_view>(std::string_view("hello world"))
    if(!(r is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    if(!output.to_view().equals(std::string_view("\"hello world\""))) {
        env.error("encoder.encode(\"hello world\") failed")
    }
}

// ===== Direct Decoder Method Tests =====

@test
func test_decoder_decode_bool(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("true")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_bool()
    if(!(val is std::Result.Ok)) { env.error("decode_bool error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(!v) { env.error("expected true") }
}

@test
func test_decoder_decode_i64(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("42")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_i64()
    if(!(val is std::Result.Ok)) { env.error("decode_i64 error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(v != 42i64) { env.error("expected 42") }
}

@test
func test_decoder_decode_i64_negative(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("-7")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_i64()
    if(!(val is std::Result.Ok)) { env.error("decode_i64 error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(v != -7i64) { env.error("expected -7") }
}

@test
func test_decoder_decode_u64(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("99")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_u64()
    if(!(val is std::Result.Ok)) { env.error("decode_u64 error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(v != 99u64) { env.error("expected 99") }
}

@test
func test_decoder_decode_double(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("3.14")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_double()
    if(!(val is std::Result.Ok)) { env.error("decode_double error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(v < 3.13 || v > 3.15) { env.error("expected ~3.14") }
}

@test
func test_decoder_decode_float(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("2.5")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_float()
    if(!(val is std::Result.Ok)) { env.error("decode_float error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(v < 2.49f || v > 2.51f) { env.error("expected ~2.5") }
}

@test
func test_decoder_decode_char(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("\"A\"")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_char()
    if(!(val is std::Result.Ok)) { env.error("decode_char error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(v != 'A') { env.error("expected 'A'") }
}

@test
func test_decoder_decode_str(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("\"hello\"")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_str()
    if(!(val is std::Result.Ok)) { env.error("decode_str error"); return }
    var Ok(v) = val else unsafe { unreachable }
    if(!v.equals(std::string_view("hello"))) { env.error("expected hello") }
}

@test
func test_decoder_decode_null(env : &mut TestEnv) {
    var ph = ASTJsonHandler()

    // ryan (my son), added 'cc' before 4096 here (by smashing keyboard, he is 1.5 years old)
    // which compiler thought was an unresolved identifier
    // i'm leaving this comment to note that my son caused the build to break
    // he also seemed so captivated by the caps lock button, because it has a light on it, when its on
    // if he ever reads this, look son -> you have played a part in the development of chemical programming language
    // "cc4096" we'll use this identifier somewhere, like a very unique project name
    // is this kidlang 😁?

    var parser = JsonParser(128, 4096)
    var doc = std::string_view("null")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var val = d.decode_null()
    if(!(val is std::Result.Ok)) { env.error("decode_null error") }
}

// ===== Generic Decoder Method Tests =====

@test
func test_decoder_decode_generic_bool(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("true")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var res = d.decode<bool>()
    if(!(res is std::Result.Ok)) { env.error("encoder.decode returned error"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(!v) {
        env.error("encoder.decode<bool>() failed")
    }
}

@test
func test_decoder_decode_generic_uint(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("42")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var res = d.decode<uint>()
    if(!(res is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(v != 42) {
        env.error("encoder.decode<uint>() failed")
    }
}

@test
func test_decoder_decode_generic_float(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("3.14")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var res = d.decode<float>()
    if(!(res is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(v < 3.13f || v > 3.15f) {
        env.error("encoder.decode<float>() failed")
    }
}

@test
func test_decoder_decode_generic_double(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("3.14")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var res = d.decode<double>()
    if(!(res is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(v != 3.14) {
        env.error("encoder.decode<double>() failed")
    }
}

@test
func test_decoder_decode_generic_string_view(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("\"hello world\"")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var d = JsonDecoder { value : &ph.root }
    var res = d.decode<std::string_view>()
    if(!(res is std::Result.Ok)) { env.error("encoder.encode returned error"); return }
    var Ok(v) = res else unsafe { unreachable }
    if(!v.equals(std::string_view("hello world"))) {
        env.error("encoder.decode<std::string_view>() failed")
    }
}

// ===== Roundtrip Tests =====

@test
func test_encode_json_roundtrip_simple(env : &mut TestEnv) {
    var input = std::string_view("{\"name\":\"Alice\",\"age\":30,\"tags\":[1,2,3]}")
    var ph = ASTJsonHandler()
    var parser = JsonParser(256, 8192)
    var r = unsafe(json::raw::parse(&mut parser, input.data(), input.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var encoded = json::stringify(&ph.root)
    var ph2 = ASTJsonHandler()
    var parser2 = JsonParser(256, 8192)
    var r2 = unsafe(json::raw::parse(&mut parser2, encoded.data(), encoded.size(), &mut ph2))
    if(!r2.ok) { env.error("roundtrip re-parse failed"); return }
    var encoded2 = json::stringify(&ph2.root)
    if(!encoded.to_view().equals(encoded2.to_view())) {
        env.error("roundtrip mismatch")
    }
}

@test
func test_encode_json_roundtrip_nested(env : &mut TestEnv) {
    var input = std::string_view("{\"a\":[1,null,{\"b\":false}],\"c\":\"d\"}")
    var ph = ASTJsonHandler()
    var parser = JsonParser(256, 8192)
    var r = unsafe(json::raw::parse(&mut parser, input.data(), input.size(), &mut ph))
    if(!r.ok) { env.error("parse failed"); return }
    var encoded = json::stringify(&ph.root)
    var ph2 = ASTJsonHandler()
    var parser2 = JsonParser(256, 8192)
    var r2 = unsafe(json::raw::parse(&mut parser2, encoded.data(), encoded.size(), &mut ph2))
    if(!r2.ok) { env.error("roundtrip re-parse failed"); return }
    var encoded2 = json::stringify(&ph2.root)
    if(!encoded.to_view().equals(encoded2.to_view())) {
        env.error("roundtrip mismatch for nested")
    }
}

@test
func test_double_encode_decode_number(env : &mut TestEnv) {
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var doc = std::string_view("42")
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if(!r.ok) { env.error("parse 42 failed"); return }
    if(!(ph.root is JsonValue.Number)) { env.error("expected Number variant"); return }
    var encoded = json::stringify(&ph.root)

    // also check via direct encoder
    var output = std::string()
    var counts = std::vector<u64>()
    var encoder = JsonEncoder::from_parts(&mut output, &mut counts)
    encoder.encode_i64(42i64)
    if(!output.to_view().equals(std::string_view("42"))) {
        env.error("encode_i64(42) via encoder failed")
    }
}

// ===== Regression: strings longer than the old 4096 scratch limit (YouTube format urls) =====

@test
func test_long_string_over_old_4096_limit(env : &mut TestEnv) { unsafe {
    // YouTube "url" fields are often 5K-15K chars; the parser must not reject them.
    var val = std::string()
    for (var i = 0u; i < 5000u; i++) { val.append('a') }
    var doc = std::string()
    doc.append_view(std::string_view("{\"url\":\""))
    doc.append_string(&val)
    doc.append_view(std::string_view("\"}"))
    var ph = ASTJsonHandler()
    var parser = JsonParser(256, 1048576)
    var r = json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph)
    if (!r.ok) { test_env::ffi::log_cstr(env, LogType.Error, r.msg, 0, 0); return }
    if (!(ph.root is JsonValue.Object)) { env.error("expected object"); return }
    var Object(map) = ph.root else unsafe { unreachable }
    var vp = map.get_ptr(std::string("url"))
    if (vp == null) { env.error("missing url field"); return }
    if (!(vp is JsonValue.String)) { env.error("expected string value"); return }
    var String(s) = *vp else unsafe { unreachable }
    if (s.size() != 5000u) { env.error("long string length mismatch"); return }
 }}

@test
func test_long_escaped_string_over_old_4096_limit(env : &mut TestEnv) { unsafe {
    // 5000 unicode escapes, each decoding to a single char -> 5000 char string.
    var esc = std::string()
    for (var i = 0u; i < 5000u; i++) { esc.append_view(std::string_view("\\u0041")) }
    var doc = std::string()
    doc.append_view(std::string_view("{\"k\":\""))
    doc.append_string(&esc)
    doc.append_view(std::string_view("\"}"))
    var ph = ASTJsonHandler()
    var parser = JsonParser(256, 1048576)
    var r = json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph)
    if (!r.ok) { test_env::ffi::log_cstr(env, LogType.Error, r.msg, 0, 0); return }
    if (!(ph.root is JsonValue.Object)) { env.error("expected object"); return }
    var Object(map) = ph.root else unsafe { unreachable }
    var vp = map.get_ptr(std::string("k"))
    if (vp == null) { env.error("missing k field"); return }
    if (!(vp is JsonValue.String)) { env.error("expected string value"); return }
    var String(s) = *vp else unsafe { unreachable }
    if (s.size() != 5000u) { env.error("decoded long escaped string length mismatch"); return }
 }}

@test
func test_long_string_roundtrip(env : &mut TestEnv) {
    var val = std::string()
    for (var i = 0u; i < 8000u; i++) { val.append('b') }
    var doc = std::string()
    doc.append_view(std::string_view("{\"big\":\""))
    doc.append_string(&val)
    doc.append_view(std::string_view("\"}"))
    var ph = ASTJsonHandler()
    var parser = JsonParser(256, 1048576)
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if (!r.ok) { unsafe(test_env::ffi::log_cstr(env, LogType.Error, r.msg, 0, 0)); return }
    var encoded = json::stringify(&ph.root)
    var ph2 = ASTJsonHandler()
    var parser2 = JsonParser(256, 1048576)
    var r2 = unsafe(json::raw::parse(&mut parser2, encoded.data(), encoded.size(), &mut ph2))
    if (!r2.ok) { env.error("roundtrip re-parse failed"); return }
    var encoded2 = json::stringify(&ph2.root)
    if (!encoded.to_view().equals(encoded2.to_view())) { env.error("long string roundtrip mismatch") }
}
// A string long enough to make the heap buffer GROW more than once.
//
// ensure_buf hands the handler `str_buf`, and it must follow every realloc: the
// previous block is freed on the way. Without that assignment this value was
// read out of freed memory for every string past the first 8 KiB block - which
// is every string past 8192 bytes, as soon as max_string lets one get that far.
// The two tests above (5000 and 8000 chars) cannot see it: 8192 is the initial
// heap capacity, so neither of them reallocates.
//
// 3 MiB is chosen over a size just over 8192 because the failure mode is a
// use-after-free, not a wrong return value: at a few reallocs the freed block
// may still hold the right bytes, and only a longer string forces the allocator
// to hand the block out again. This is the shape that crashed with
// "invalid memory access" in on_string.
@test
func test_string_that_outgrows_the_heap_buffer_stays_intact(env : &mut TestEnv) { unsafe {
    const BIG = 3u * 1024u * 1024u
    var doc = std::string()
    doc.append_view(std::string_view("{\"k\":\""))
    for (var i = 0u; i < BIG; i++) { doc.append('x') }
    doc.append_view(std::string_view("\"}"))

    var ph = ASTJsonHandler()
    var parser = JsonParser(256, 8u * 1024u * 1024u)
    var r = json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph)
    if (!r.ok) { test_env::ffi::log_cstr(env, LogType.Error, r.msg, 0, 0); return }
    if (!(ph.root is JsonValue.Object)) { env.error("expected object"); return }
    var Object(map) = ph.root else unsafe { unreachable }
    var vp = map.get_ptr(std::string("k"))
    if (vp == null) { env.error("missing k field"); return }
    if (!(vp is JsonValue.String)) { env.error("expected string value"); return }
    var String(s) = *vp else unsafe { unreachable }
    if (s.size() != BIG) { env.error("length mismatch after the buffer grew"); return }
    // Content, not just length: sample every realloc boundary and both ends.
    var i = 0u
    while (i < s.size()) {
        if (s.at(i) != 'x') { env.error("byte mismatch past a buffer growth"); return }
        i += 997u
    }
    if (s.at(s.size() - 1u) != 'x') { env.error("last byte mismatch"); return }
 }}

// The default ceiling is part of the contract, not an accident: a caller that
// wants a longer single string has to ask for it. This is also what used to
// hide the grow-path bug above - every long string was refused before it could
// reach the realloc.
@test
func test_the_default_ceiling_still_refuses_a_long_string(env : &mut TestEnv) {
    var doc = std::string()
    doc.append_view(std::string_view("{\"k\":\""))
    for (var i = 0u; i < 5000u; i++) { doc.append('x') }
    doc.append_view(std::string_view("\"}"))
    var ph = ASTJsonHandler()
    var parser = JsonParser(128, 4096)
    var r = unsafe(json::raw::parse(&mut parser, doc.data(), doc.size(), &mut ph))
    if (r.ok) { env.error("a 5000 char string must not pass the default 4096 ceiling"); return }
}

// A JSON bool is not an integer: decoding `true` into an i64 field must be a
// type error, not the number 1. (decode_u64/decode_double already refuse it.)
@test
func test_decoder_rejects_bool_for_i64(env : &mut TestEnv) {
    var stored = JsonValue.Bool(true)
    var dec = JsonDecoder { value : &stored }
    var r = dec.decode_i64()
    if(r is std::Result.Ok) {
        env.error("a bool must not decode as i64 1")
    }
}

// Integer decoding must be exact or an error, never a silent reinterpretation
// of the raw digit prefix: "1e3" is 1000 (not 1), "3.99" does not truncate to
// 3, "-5" is not u64 0, and an out-of-range integer does not wrap.
@test
func test_decoder_integer_numbers_are_exact(env : &mut TestEnv) {
    var plain = JsonValue.Number(std::string("42"))
    var d_plain = JsonDecoder { value : &plain }
    var r_plain = d_plain.decode_i64()
    if(r_plain is std::Result.Ok) {
        var Ok(v) = r_plain else unsafe { unreachable }
        if(v != 42i64) { env.error("42 must decode as 42") }
    } else {
        env.error("42 must decode as i64")
    }

    var sci = JsonValue.Number(std::string("1e3"))
    var d_sci = JsonDecoder { value : &sci }
    var r_sci = d_sci.decode_i64()
    if(r_sci is std::Result.Ok) {
        var Ok(v) = r_sci else unsafe { unreachable }
        if(v != 1000i64) { env.error("1e3 must decode as 1000 (or be refused), never as 1") }
    }

    var frac = JsonValue.Number(std::string("3.99"))
    var d_frac = JsonDecoder { value : &frac }
    var r_frac = d_frac.decode_i64()
    if(r_frac is std::Result.Ok) {
        env.error("3.99 must not silently truncate to an integer")
    }

    var neg = JsonValue.Number(std::string("-5"))
    var d_neg = JsonDecoder { value : &neg }
    var r_neg = d_neg.decode_u64()
    if(r_neg is std::Result.Ok) {
        env.error("-5 must not decode as u64 0")
    }

    var big = JsonValue.Number(std::string("99999999999999999999"))
    var d_big = JsonDecoder { value : &big }
    var r_big = d_big.decode_i64()
    if(r_big is std::Result.Ok) {
        env.error("an i64-overflowing integer must be refused, not wrapped")
    }
    var d_big_u = JsonDecoder { value : &big }
    var r_big_u = d_big_u.decode_u64()
    if(r_big_u is std::Result.Ok) {
        env.error("a u64-overflowing integer must be refused, not wrapped")
    }
}

// Subnormal doubles are values, not zero: the smallest positive double must
// survive a round trip through the parser instead of flushing to 0.0 (the
// naive multiply-by-10^324 overflows to infinity and divides it away).
@test
func test_parse_double_keeps_subnormals(env : &mut TestEnv) {
    var tiny = JsonValue.Number(std::string("5e-324"))
    var dec = JsonDecoder { value : &tiny }
    var r = dec.decode_double()
    if(r is std::Result.Ok) {
        var Ok(v) = r else unsafe { unreachable }
        if(!(v > 0.0)) { env.error("5e-324 must not flush to zero") }
    }
    var also_tiny = JsonValue.Number(std::string("1e-320"))
    var dec2 = JsonDecoder { value : &also_tiny }
    var r2 = dec2.decode_double()
    if(r2 is std::Result.Ok) {
        var Ok(v2) = r2 else unsafe { unreachable }
        if(!(v2 > 0.0)) { env.error("1e-320 must not flush to zero") }
    }
    var normal = JsonValue.Number(std::string("1.5"))
    var dec3 = JsonDecoder { value : &normal }
    var r3 = dec3.decode_double()
    if(r3 is std::Result.Ok) {
        var Ok(v3) = r3 else unsafe { unreachable }
        if(v3 != 1.5) { env.error("1.5 must decode as 1.5") }
    } else {
        env.error("1.5 must decode as double")
    }
}

// A lone LOW surrogate is as unpaired as a lone high one (which is already a
// parse error): accepting it emits invalid UTF-8 (ED B0 80) into strings the
// rest of the system treats as UTF-8 text.
@test
func test_parse_lone_low_surrogate_is_an_error(env : &mut TestEnv) {
    var parsed = json::parse(std::string_view("\"\\udc00\""))
    if(parsed is std::Result.Ok) {
        env.error("a lone low surrogate must be a parse error like a lone high one")
        return
    }
    var paired = json::parse(std::string_view("\"\\ud83d\\ude00\""))
    if(paired is std::Result.Err) {
        env.error("a well-formed surrogate pair must still parse")
    }
}