// A1.20 zlib compress level 9 workload (safe-tier Chemical, 0 unchecked tokens).
// Input: raw fixture file (argv[1]); optional output gzip file (argv[2]).
// Benchmark-local fixed-Huffman DEFLATE/gzip encoder; level 9 selects search effort.

using namespace std;

const WORKLOAD_LEVEL : u32 = 9u32

public func main() : int {
    var args = environment::args()
    if(args is Result.Err) { return 2 }
    var Ok(argv) = args else return 2
    if(argv.size() < 2u) { return 2 }
    var Some(inarg) = argv.get(1u) else return 2
    var inpath = path::PathBuf.from(inarg.to_view())
    var rd = fs::read(&inpath.as_path())
    if(rd is Result.Err) { return 3 }
    var Ok(input_bytes) = rd else return 3
    var table = crc32_build()
    var input_crc = crc32_bytes(&input_bytes, &table)
    var compressed = vector<u8>()
    var t0 = std::chrono::Instant::now()
    var ok = gzip_compress(&input_bytes, WORKLOAD_LEVEL, &mut compressed)
    var timing_ns = std::chrono::Instant::now().duration_since(&t0).as_nanos()
    if(!ok) { println("error compress"); return 4 }
    var output_crc = crc32_bytes(&compressed, &table)
    println(`checksum level ${WORKLOAD_LEVEL}`)
    println(`checksum input_len ${input_bytes.size()}`)
    println(`checksum input_crc32 ${input_crc}`)
    println(`checksum output_len ${compressed.size()}`)
    println(`checksum output_crc32 ${output_crc}`)
    println(`timing codec_ns ${timing_ns}`)
    if(argv.size() > 2u) {
        var Some(oarg) = argv.get(2u) else return 2
        var opath = path::PathBuf.from(oarg.to_view())
        var wr = fs::write(&opath.as_path(), compressed.as_span())
        if(wr is Result.Err) { return 5 }
    }
    return 0
}
