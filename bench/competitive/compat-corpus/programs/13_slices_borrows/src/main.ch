using namespace std;

func slice_sum(values : &[int]) : int {
    var total = 0
    for(var i = 0u; i < values.size(); i++) {
        total += values[i]
    }
    return total
}

func fill_mut(values : &mut [int], value : int) {
    for(var i = 0u; i < values.size(); i++) {
        values[i] = value
    }
}

func bump(ptr : &mut int, delta : int) {
    *ptr = *ptr + delta
}

public func main() : int {
    var arr : [4]int = [1, 2, 3, 4]
    if(slice_sum(arr) != 10) { return 1 }
    fill_mut(&mut arr, 7)
    if(arr[0] != 7 || arr[3] != 7) { return 2 }
    arr[1] = 5
    var view : &[int] = arr
    if(view.size() != 4 || view[1] != 5) { return 3 }
    var mut_view : &mut [int] = &mut arr
    mut_view[2] = 9
    if(arr[2] != 9) { return 4 }
    var x = 40
    bump(&mut x, 2)
    var r = &x
    if(*r != 42) { return 5 }
    var vec = vector<int>()
    vec.push(3)
    vec.push(4)
    vec.push(5)
    var vec_view : [int] = &vec
    if(vec_view.size() != 3 || vec_view[2] != 5) { return 6 }
    var sub = vec_view.subview(0, 2)
    if(sub.size() != 2 || sub[0] != 3 || sub[1] != 4) { return 7 }
    println(`slice sum=${slice_sum(arr)} arr=${arr[0]},${arr[1]},${arr[2]},${arr[3]} x=${*r} vec=${vec_view[2]}`)
    return 0
}
