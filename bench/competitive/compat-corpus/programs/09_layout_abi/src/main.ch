using std::Option;
using std::string;
using std::vector;

@repr("C") struct CRepr {
    var a : char
    var b : int
    var c : char
}

enum Color {
    Red,
    Green,
    Blue
}

public func main() : int {
    var opt_sz = sizeof(Option<&int>)
    var opt_al = alignof(Option<&int>)
    var str_sz = sizeof(std::string)
    var str_al = alignof(std::string)
    var fn_sz = sizeof(std::function<() => int>)
    var fn_al = alignof(std::function<() => int>)
    var enum_sz = sizeof(Color)
    var enum_al = alignof(Color)
    var c_sz = sizeof(CRepr)
    var c_al = alignof(CRepr)
    var c_off_b = offsetof(CRepr, b)
    var c_off_c = offsetof(CRepr, c)
    var vec_sz = sizeof(vector<int>)
    var vec_al = alignof(vector<int>)
    var opt_str_sz = sizeof(Option<std::string>)

    if(opt_sz != 16 || opt_al != 8) { return 1 }
    if(str_sz != 32 || str_al != 8) { return 2 }
    if(fn_sz != 80 || fn_al != 16) { return 3 }
    if(enum_sz != 4 || enum_al != 4) { return 4 }
    if(c_sz != 12 || c_al != 4 || c_off_b != 4 || c_off_c != 8) { return 5 }
    if(vec_sz != 24 || vec_al != 8) { return 6 }
    if(opt_str_sz != 40) { return 7 }

    println(`layout option_ref=${opt_sz}/${opt_al} string=${str_sz}/${str_al} function=${fn_sz}/${fn_al} enum=${enum_sz}/${enum_al} crepr=${c_sz}/${c_al} off_b=${c_off_b} off_c=${c_off_c} vector=${vec_sz}/${vec_al} option_string=${opt_str_sz}`)
    return 0
}
