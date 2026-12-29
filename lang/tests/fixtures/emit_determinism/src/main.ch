// Determinism fixture entry.
using namespace std;

public func main() : int {
    var acc = 0
    acc = acc + a_fn00(5)
    acc = acc + a_fn01(1)
    acc = acc + a_fn02(2)
    acc = acc + a_fn03(3)
    acc = acc + a_fn04(4)
    acc = acc + a_fn05(5)
    acc = acc + a_fn06(1)
    acc = acc + a_fn07(2)
    acc = acc + b_fn08(3)
    acc = acc + b_fn09(4)
    acc = acc + b_fn10(5)
    acc = acc + b_fn11(1)
    acc = acc + b_fn12(2)
    acc = acc + b_fn13(3)
    acc = acc + b_fn14(4)
    acc = acc + b_fn15(5)
    acc = acc + c_fn16(1)
    acc = acc + c_fn17(2)
    acc = acc + c_fn18(3)
    acc = acc + c_fn19(4)
    acc = acc + c_fn20(5)
    acc = acc + c_fn21(1)
    acc = acc + c_fn22(2)
    acc = acc + c_fn23(3)
    acc = acc + d_fn24(4)
    acc = acc + d_fn25(5)
    acc = acc + d_fn26(1)
    acc = acc + d_fn27(2)
    acc = acc + d_fn28(3)
    acc = acc + d_fn29(4)
    acc = acc + d_fn30(5)
    acc = acc + d_fn31(1)
    if(acc < 0) { return 1 }
    return 0
}
