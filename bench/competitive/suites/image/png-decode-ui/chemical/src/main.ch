// A1.20 png-decode-photo workload (safe-tier Chemical, 0 unchecked tokens).
// Input: PNG file (argv[1]); optional raw RGB/pixel dump (argv[2], preflight).
// Decodes PNG with the benchmark-local safe codec, hashes exact pixels, and
// runs a deterministic luma + horizontal-flip transform kernel.

using namespace std;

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

    var img = PngImage { width : 0, height : 0, channels : 0, pixels : vector<u8>() }
    var t0 = std::chrono::Instant::now()
    var ok = png_decode(&input_bytes, &mut img)
    var decode_ns = std::chrono::Instant::now().duration_since(&t0).as_nanos()
    if(!ok) { println("error decode"); return 4 }

    var crc_table = png_crc32_build()
    var pixel_crc = png_crc32_range(&img.pixels, 0u, img.pixels.size(), &crc_table)
    var pixel_fnv = png_fnv64_bytes(&img.pixels, 0u, img.pixels.size())

    var width = img.width as size_t
    var height = img.height as size_t
    var channels = img.channels as size_t
    var t1 = std::chrono::Instant::now()
    var transform_fnv = png_transform_flip_luma(&img.pixels, width, height, channels)
    var transform_ns = std::chrono::Instant::now().duration_since(&t1).as_nanos()

    println(`checksum width ${img.width}`)
    println(`checksum height ${img.height}`)
    println(`checksum channels ${img.channels}`)
    println(`checksum pixels_len ${img.pixels.size()}`)
    println(`checksum pixel_crc32 ${pixel_crc}`)
    println(`checksum pixel_fnv64 ${pixel_fnv}`)
    println(`checksum transform_fnv64 ${transform_fnv}`)
    println(`timing decode_ns ${decode_ns}`)
    println(`timing transform_ns ${transform_ns}`)

    if(argv.size() > 2u) {
        var Some(oarg) = argv.get(2u) else return 2
        var opath = path::PathBuf.from(oarg.to_view())
        var wr = fs::write(&opath.as_path(), img.pixels.as_span())
        if(wr is Result.Err) { return 5 }
    }
    return 0
}
