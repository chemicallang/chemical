// CRC-32 helper for the zlib decompress benchmark workload (safe std only).

using namespace std;

func crc32_build() : vector<u32> {
    var table = vector<u32>()
    if(!table.try_reserve(256u)) { return table }
    var i : u32 = 0u32
    while(i < 256u32) {
        var c : u32 = i
        var k : u32 = 0u32
        while(k < 8u32) {
            if((c & 1u32) != 0u32) {
                c = 0xEDB88320u32 ^ (c >> 1u32)
            } else {
                c = c >> 1u32
            }
            k = k + 1u32
        }
        table.push(c)
        i = i + 1u32
    }
    return table
}

func crc32_bytes(data : &vector<u8>, table : &vector<u32>) : u32 {
    var crc : u32 = 0xFFFFFFFFu32
    var i : size_t = 0u
    while(i < data.size()) {
        var tmp = (crc ^ (data.at(i) as u32)) & 0xFFu32
        crc = table.at(tmp as size_t) ^ (crc >> 8u32)
        i = i + 1u
    }
    return crc ^ 0xFFFFFFFFu32
}
