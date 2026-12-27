// A1.20 jpeg-420-encode workload (safe-tier Chemical, 0 unchecked tokens).
// Input: raw RGB pixel buffer (argv[1]), width (argv[2]), height (argv[3]),
// channels (argv[4]); optional JPEG output path (argv[5], preflight).
// Encodes deterministic baseline 4:2:0 JPEG (quality=85 quant tables, fixed
// canonical Huffman tables, 8x8 forward DCT) and hashes input/output bytes.

using namespace std;

public func main() : int {
    var args = environment::args()
    if(args is Result.Err) { return 2 }
    var Ok(argv) = args else return 2
    if(argv.size() < 5u) { return 2 }
    var Some(inarg) = argv.get(1u) else return 2
    var Some(warg) = argv.get(2u) else return 2
    var Some(harg) = argv.get(3u) else return 2
    var Some(carg) = argv.get(4u) else return 2

    var pw = warg.to_view().to_u64()
    if(pw is Result.Err) { return 2 }
    var Ok(pwv) = pw else return 2
    var ph = harg.to_view().to_u64()
    if(ph is Result.Err) { return 2 }
    var Ok(phv) = ph else return 2
    var pc = carg.to_view().to_u64()
    if(pc is Result.Err) { return 2 }
    var Ok(pcv) = pc else return 2
    var width = pwv as size_t
    var height = phv as size_t
    var channels = pcv as size_t

    var inpath = path::PathBuf.from(inarg.to_view())
    var rd = fs::read(&inpath.as_path())
    if(rd is Result.Err) { return 3 }
    var Ok(input_bytes) = rd else return 3

    var jpg_bytes = vector<u8>()
    var t0 = std::chrono::Instant::now()
    var ok = jpeg_encode(&input_bytes, width, height, channels, &mut jpg_bytes)
    var encode_ns = std::chrono::Instant::now().duration_since(&t0).as_nanos()
    if(!ok) { println("error encode"); return 4 }

    var crc_table = jpeg_crc32_build()
    var input_crc = jpeg_crc32_range(&input_bytes, 0u, input_bytes.size(), &crc_table)
    var input_fnv = jpeg_fnv64_bytes(&input_bytes, 0u, input_bytes.size())
    var output_crc = jpeg_crc32_range(&jpg_bytes, 0u, jpg_bytes.size(), &crc_table)
    var output_fnv = jpeg_fnv64_bytes(&jpg_bytes, 0u, jpg_bytes.size())

    println(`checksum width ${width}`)
    println(`checksum height ${height}`)
    println(`checksum channels ${channels}`)
    println(`checksum input_len ${input_bytes.size()}`)
    println(`checksum input_crc32 ${input_crc}`)
    println(`checksum input_fnv64 ${input_fnv}`)
    println(`checksum output_len ${jpg_bytes.size()}`)
    println(`checksum output_crc32 ${output_crc}`)
    println(`checksum output_fnv64 ${output_fnv}`)
    println(`timing encode_ns ${encode_ns}`)

    if(argv.size() > 5u) {
        var Some(oarg) = argv.get(5u) else return 2
        var opath = path::PathBuf.from(oarg.to_view())
        var wr = fs::write(&opath.as_path(), jpg_bytes.as_span())
        if(wr is Result.Err) { return 5 }
    }
    return 0
}
