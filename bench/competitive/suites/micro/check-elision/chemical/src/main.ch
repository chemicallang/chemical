@checkfree
func accumulate(n : u32) : u64 {
    var a : [8]u64 = [1, 2, 3, 4, 5, 6, 7, 8]
    var sum : u64 = 0
    var i : u32 = 0u32
    while(i < n) {
        var j : u32 = 0u32
        while(j < 8u32) {
            sum = sum + a[j]
            sum = sum + a[j]
            sum = sum + a[j]
            sum = sum + a[j]
            sum = sum + a[j]
            sum = sum + a[j]
            sum = sum + a[j]
            sum = sum + a[j]
            j++
        }
        i++
    }
    return sum
}

public func main() : int {
    var total = accumulate(5000000u32)
    if(total != 1440000000) { return 1 }
    return 0
}
