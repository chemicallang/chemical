// Determinism fixture module source file e (async closures/functions).
using namespace std;

async func e_afn0(x : int) : int {
    var k = x % 5
    var f = async |k|(y : int) => {
        return y + k
    }
    var r = await f(2)
    return r + 1
}

async func e_afn1(x : int) : int {
    var k = x % 5
    var f = async |k|(y : int) => {
        return y + k
    }
    var r = await f(2)
    return r + 1
}

async func e_afn2(x : int) : int {
    var k = x % 5
    var f = async |k|(y : int) => {
        return y + k
    }
    var r = await f(2)
    return r + 1
}

async func e_afn3(x : int) : int {
    var k = x % 5
    var f = async |k|(y : int) => {
        return y + k
    }
    var r = await f(2)
    return r + 1
}

func e_fn32(x : int) : int {
    var k = (x + 0) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn0(x))
    return a + b + c
}

func e_fn33(x : int) : int {
    var k = (x + 1) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn1(x))
    return a + b + c
}

func e_fn34(x : int) : int {
    var k = (x + 2) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn2(x))
    return a + b + c
}

func e_fn35(x : int) : int {
    var k = (x + 3) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn3(x))
    return a + b + c
}

func e_fn36(x : int) : int {
    var k = (x + 4) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn0(x))
    return a + b + c
}

func e_fn37(x : int) : int {
    var k = (x + 0) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn1(x))
    return a + b + c
}

func e_fn38(x : int) : int {
    var k = (x + 1) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn2(x))
    return a + b + c
}

func e_fn39(x : int) : int {
    var k = (x + 2) % 6
    var f = async |k|(y : int) => {
        return y + k
    }
    var a = async::block_on<int>(f(2))
    var g = async ||(y : int) => {
        return y + 3
    }
    var b = async::block_on<int>(g(4))
    var c = async::block_on<int>(e_afn3(x))
    return a + b + c
}
