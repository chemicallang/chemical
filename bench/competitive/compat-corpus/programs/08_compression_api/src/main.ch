using namespace std;

public func main() : int {
    var freq = vector<u32>()
    var vals : [8]u32 = [1, 1, 2, 3, 5, 8, 13, 21]
    var i : size_t = 0
    while(i < 8) {
        if(!freq.try_push(vals[i])) { return 10 }
        i = i + 1
    }
    const max_bits : uint = 7
    var lengths = vector<u8>()
    compression::gz_build_lengths(&freq, &mut lengths, max_bits)
    if(lengths.size() != 8) { return 1 }
    var codes = vector<u16>()
    compression::gz_assign_codes(&lengths, &mut codes, max_bits)
    if(codes.size() != 8) { return 2 }

    var old_build : (freq : &vector<u32>, lengths : &mut vector<u8>, max_bits : uint) => void = compression::gz_build_lengths
    var old_assign : (lengths : &vector<u8>, codes : &mut vector<u16>, max_bits : uint) => void = compression::gz_assign_codes
    var lengths2 = vector<u8>()
    old_build(&freq, &mut lengths2, max_bits)
    var codes2 = vector<u16>()
    old_assign(&lengths2, &mut codes2, max_bits)
    if(lengths2.size() != lengths.size() || codes2.size() != codes.size()) { return 3 }

    var lsum : u64 = 0
    var csum : u64 = 0
    i = 0
    while(i < lengths.size()) {
        var lv = lengths.at(i) as u64
        var cv = codes.at(i) as u64
        if(lengths2.at(i) != lengths.at(i) || codes2.at(i) != codes.at(i)) { return 4 }
        lsum = lsum + lv * ((i as u64) + 1)
        csum = csum + cv * ((i as u64) + 1)
        i = i + 1
    }
    println(`gz lengths=${lengths.size()} codes=${codes.size()} lsum=${lsum} csum=${csum}`)
    return 0
}
