// VP8 constant tables transcribed from RFC 6386 Attachment One
// (default token probabilities, update probs, keyframe mode trees/probs,
// dequant lookups, token context maps). Integer constants only.

const VP8_DC_Q : [128]i32 = [
    4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 13, 14, 15, 16, 17, 17, 18, 19, 20, 20, 21, 21, 22, 22, 23, 23, 24, 25, 25, 26, 27, 28,
    29, 30, 31, 32, 33, 34, 35, 36, 37, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58,
    59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89,
    91, 93, 95, 96, 98, 100, 101, 102, 104, 106, 108, 110, 112, 114, 116, 118, 122, 124, 126, 128, 130, 132, 134, 136, 138, 140, 143, 145, 148, 151, 154, 157
]

const VP8_AC_Q : [128]i32 = [
    4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
    36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76,
    78, 80, 82, 84, 86, 88, 90, 92, 94, 96, 98, 100, 102, 104, 106, 108, 110, 112, 114, 116, 119, 122, 125, 128, 131, 134, 137, 140, 143, 146, 149, 152,
    155, 158, 161, 164, 167, 170, 173, 177, 181, 185, 189, 193, 197, 201, 205, 209, 213, 217, 221, 225, 229, 234, 239, 245, 249, 254, 259, 264, 269, 274, 279, 284
]

const VP8_DEFAULT_COEFF_PROBS : [1056]i32 = [
    128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128,
    128, 253, 136, 254, 255, 228, 219, 128, 128, 128, 128, 128, 189, 129, 242, 255, 227, 213, 255, 219, 128, 128, 128, 106, 126, 227, 252, 214, 209, 255, 255, 128,
    128, 128, 1, 98, 248, 255, 236, 226, 255, 255, 128, 128, 128, 181, 133, 238, 254, 221, 234, 255, 154, 128, 128, 128, 78, 134, 202, 247, 198, 180, 255, 219,
    128, 128, 128, 1, 185, 249, 255, 243, 255, 128, 128, 128, 128, 128, 184, 150, 247, 255, 236, 224, 128, 128, 128, 128, 128, 77, 110, 216, 255, 236, 230, 128,
    128, 128, 128, 128, 1, 101, 251, 255, 241, 255, 128, 128, 128, 128, 128, 170, 139, 241, 252, 236, 209, 255, 255, 128, 128, 128, 37, 116, 196, 243, 228, 255,
    255, 255, 128, 128, 128, 1, 204, 254, 255, 245, 255, 128, 128, 128, 128, 128, 207, 160, 250, 255, 238, 128, 128, 128, 128, 128, 128, 102, 103, 231, 255, 211,
    171, 128, 128, 128, 128, 128, 1, 152, 252, 255, 240, 255, 128, 128, 128, 128, 128, 177, 135, 243, 255, 234, 225, 128, 128, 128, 128, 128, 80, 129, 211, 255,
    194, 224, 128, 128, 128, 128, 128, 1, 1, 255, 128, 128, 128, 128, 128, 128, 128, 128, 246, 1, 255, 128, 128, 128, 128, 128, 128, 128, 128, 255, 128, 128,
    128, 128, 128, 128, 128, 128, 128, 128, 198, 35, 237, 223, 193, 187, 162, 160, 145, 155, 62, 131, 45, 198, 221, 172, 176, 220, 157, 252, 221, 1, 68, 47,
    146, 208, 149, 167, 221, 162, 255, 223, 128, 1, 149, 241, 255, 221, 224, 255, 255, 128, 128, 128, 184, 141, 234, 253, 222, 220, 255, 199, 128, 128, 128, 81,
    99, 181, 242, 176, 190, 249, 202, 255, 255, 128, 1, 129, 232, 253, 214, 197, 242, 196, 255, 255, 128, 99, 121, 210, 250, 201, 198, 255, 202, 128, 128, 128,
    23, 91, 163, 242, 170, 187, 247, 210, 255, 255, 128, 1, 200, 246, 255, 234, 255, 128, 128, 128, 128, 128, 109, 178, 241, 255, 231, 245, 255, 255, 128, 128,
    128, 44, 130, 201, 253, 205, 192, 255, 255, 128, 128, 128, 1, 132, 239, 251, 219, 209, 255, 165, 128, 128, 128, 94, 136, 225, 251, 218, 190, 255, 255, 128,
    128, 128, 22, 100, 174, 245, 186, 161, 255, 199, 128, 128, 128, 1, 182, 249, 255, 232, 235, 128, 128, 128, 128, 128, 124, 143, 241, 255, 227, 234, 128, 128,
    128, 128, 128, 35, 77, 181, 251, 193, 211, 255, 205, 128, 128, 128, 1, 157, 247, 255, 236, 231, 255, 255, 128, 128, 128, 121, 141, 235, 255, 225, 227, 255,
    255, 128, 128, 128, 45, 99, 188, 251, 195, 217, 255, 224, 128, 128, 128, 1, 1, 251, 255, 213, 255, 128, 128, 128, 128, 128, 203, 1, 248, 255, 255, 128,
    128, 128, 128, 128, 128, 137, 1, 177, 255, 224, 255, 128, 128, 128, 128, 128, 253, 9, 248, 251, 207, 208, 255, 192, 128, 128, 128, 175, 13, 224, 243, 193,
    185, 249, 198, 255, 255, 128, 73, 17, 171, 221, 161, 179, 236, 167, 255, 234, 128, 1, 95, 247, 253, 212, 183, 255, 255, 128, 128, 128, 239, 90, 244, 250,
    211, 209, 255, 255, 128, 128, 128, 155, 77, 195, 248, 188, 195, 255, 255, 128, 128, 128, 1, 24, 239, 251, 218, 219, 255, 205, 128, 128, 128, 201, 51, 219,
    255, 196, 186, 128, 128, 128, 128, 128, 69, 46, 190, 239, 201, 218, 255, 228, 128, 128, 128, 1, 191, 251, 255, 255, 128, 128, 128, 128, 128, 128, 223, 165,
    249, 255, 213, 255, 128, 128, 128, 128, 128, 141, 124, 248, 255, 255, 128, 128, 128, 128, 128, 128, 1, 16, 248, 255, 255, 128, 128, 128, 128, 128, 128, 190,
    36, 230, 255, 236, 255, 128, 128, 128, 128, 128, 149, 1, 255, 128, 128, 128, 128, 128, 128, 128, 128, 1, 226, 255, 128, 128, 128, 128, 128, 128, 128, 128,
    247, 192, 255, 128, 128, 128, 128, 128, 128, 128, 128, 240, 128, 255, 128, 128, 128, 128, 128, 128, 128, 128, 1, 134, 252, 255, 255, 128, 128, 128, 128, 128,
    128, 213, 62, 250, 255, 255, 128, 128, 128, 128, 128, 128, 55, 93, 255, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128,
    128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 202, 24, 213, 235, 186, 191, 220, 160,
    240, 175, 255, 126, 38, 182, 232, 169, 184, 228, 174, 255, 187, 128, 61, 46, 138, 219, 151, 178, 240, 170, 255, 216, 128, 1, 112, 230, 250, 199, 191, 247,
    159, 255, 255, 128, 166, 109, 228, 252, 211, 215, 255, 174, 128, 128, 128, 39, 77, 162, 232, 172, 180, 245, 178, 255, 255, 128, 1, 52, 220, 246, 198, 199,
    249, 220, 255, 255, 128, 124, 74, 191, 243, 183, 193, 250, 221, 255, 255, 128, 24, 71, 130, 219, 154, 170, 243, 182, 255, 255, 128, 1, 182, 225, 249, 219,
    240, 255, 224, 128, 128, 128, 149, 150, 226, 252, 216, 205, 255, 171, 128, 128, 128, 28, 108, 170, 242, 183, 194, 254, 223, 255, 255, 128, 1, 81, 230, 252,
    204, 203, 255, 192, 128, 128, 128, 123, 102, 209, 247, 188, 196, 255, 233, 128, 128, 128, 20, 95, 153, 243, 164, 173, 255, 203, 128, 128, 128, 1, 222, 248,
    255, 216, 213, 128, 128, 128, 128, 128, 168, 175, 246, 252, 235, 205, 255, 255, 128, 128, 128, 47, 116, 215, 255, 211, 212, 255, 255, 128, 128, 128, 1, 121,
    236, 253, 212, 214, 255, 255, 128, 128, 128, 141, 84, 213, 252, 201, 202, 255, 219, 128, 128, 128, 42, 80, 160, 240, 162, 185, 255, 205, 128, 128, 128, 1,
    1, 255, 128, 128, 128, 128, 128, 128, 128, 128, 244, 1, 255, 128, 128, 128, 128, 128, 128, 128, 128, 238, 1, 255, 128, 128, 128, 128, 128, 128, 128, 128
]

const VP8_COEFF_UPDATE_PROBS : [1056]i32 = [
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 176, 246, 255, 255, 255, 255, 255, 255, 255, 255, 255, 223, 241, 252, 255, 255, 255, 255, 255, 255, 255, 255, 249, 253, 253, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 244, 252, 255, 255, 255, 255, 255, 255, 255, 255, 234, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 253, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 246, 254, 255, 255, 255, 255, 255, 255, 255, 255, 239, 253, 254, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 254, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 248, 254, 255, 255, 255, 255, 255, 255, 255, 255, 251, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 253, 254, 255, 255, 255, 255, 255, 255, 255, 255, 251, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 254, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 254, 253, 255, 254, 255, 255, 255, 255, 255, 255, 250, 255, 254, 255, 254, 255, 255, 255, 255, 255, 255, 254, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 217, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 225, 252, 241, 253, 255, 255, 254, 255, 255, 255, 255, 234, 250,
    241, 250, 253, 255, 253, 254, 255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 223, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 238,
    253, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 248, 254, 255, 255, 255, 255, 255, 255, 255, 255, 249, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 253, 255, 255, 255, 255, 255, 255, 255, 255, 255, 247, 254, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 253, 254, 255, 255, 255, 255, 255, 255, 255, 255, 252, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 253, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 253, 255, 255, 255, 255, 255, 255, 255, 255, 250, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 186, 251, 250, 255, 255, 255, 255, 255, 255, 255, 255, 234, 251, 244, 254, 255,
    255, 255, 255, 255, 255, 255, 251, 251, 243, 253, 254, 255, 254, 255, 255, 255, 255, 255, 253, 254, 255, 255, 255, 255, 255, 255, 255, 255, 236, 253, 254, 255,
    255, 255, 255, 255, 255, 255, 255, 251, 253, 253, 254, 254, 255, 255, 255, 255, 255, 255, 255, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 254, 254, 254,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 254,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 248, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 250, 254, 252, 254, 255, 255, 255, 255, 255, 255, 255, 248, 254, 249, 253, 255, 255, 255, 255, 255, 255, 255, 255, 253, 253, 255, 255, 255, 255,
    255, 255, 255, 255, 246, 253, 253, 255, 255, 255, 255, 255, 255, 255, 255, 252, 254, 251, 254, 254, 255, 255, 255, 255, 255, 255, 255, 254, 252, 255, 255, 255,
    255, 255, 255, 255, 255, 248, 254, 253, 255, 255, 255, 255, 255, 255, 255, 255, 253, 255, 254, 254, 255, 255, 255, 255, 255, 255, 255, 255, 251, 254, 255, 255,
    255, 255, 255, 255, 255, 255, 245, 251, 254, 255, 255, 255, 255, 255, 255, 255, 255, 253, 253, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 251, 253, 255,
    255, 255, 255, 255, 255, 255, 255, 252, 253, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 252, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 249, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    253, 255, 255, 255, 255, 255, 255, 255, 255, 250, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 254, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255
]

const VP8_TREES : [32]i32 = [
    -4, 2, 4, 6, 0, -1, -2, -3, 0, 2, -1, 4, -2, -3, 0, 2, -1, 4, -2, 6, 8, 12, -3, 10, -5, -6, -4, 14, -7, 16, -8, -9
]

const VP8_TREE_PROBS : [907]i32 = [
    145, 156, 163, 128, 142, 114, 183, 231, 120, 48, 89, 115, 113, 120, 152, 112, 152, 179, 64, 126, 170, 118, 46, 70, 95, 175, 69, 143, 80, 85, 82, 72,
    155, 103, 56, 58, 10, 171, 218, 189, 17, 13, 152, 144, 71, 10, 38, 171, 213, 144, 34, 26, 114, 26, 17, 163, 44, 195, 21, 10, 173, 121, 24, 80,
    195, 26, 62, 44, 64, 85, 170, 46, 55, 19, 136, 160, 33, 206, 71, 63, 20, 8, 114, 114, 208, 12, 9, 226, 81, 40, 11, 96, 182, 84, 29, 16,
    36, 134, 183, 89, 137, 98, 101, 106, 165, 148, 72, 187, 100, 130, 157, 111, 32, 75, 80, 66, 102, 167, 99, 74, 62, 40, 234, 128, 41, 53, 9, 178,
    241, 141, 26, 8, 107, 104, 79, 12, 27, 217, 255, 87, 17, 7, 74, 43, 26, 146, 73, 166, 49, 23, 157, 65, 38, 105, 160, 51, 52, 31, 115, 128,
    87, 68, 71, 44, 114, 51, 15, 186, 23, 47, 41, 14, 110, 182, 183, 21, 17, 194, 66, 45, 25, 102, 197, 189, 23, 18, 22, 88, 88, 147, 150, 42,
    46, 45, 196, 205, 43, 97, 183, 117, 85, 38, 35, 179, 61, 39, 53, 200, 87, 26, 21, 43, 232, 171, 56, 34, 51, 104, 114, 102, 29, 93, 77, 107,
    54, 32, 26, 51, 1, 81, 43, 31, 39, 28, 85, 171, 58, 165, 90, 98, 64, 34, 22, 116, 206, 23, 34, 43, 166, 73, 68, 25, 106, 22, 64, 171,
    36, 225, 114, 34, 19, 21, 102, 132, 188, 16, 76, 124, 62, 18, 78, 95, 85, 57, 50, 48, 51, 193, 101, 35, 159, 215, 111, 89, 46, 111, 60, 148,
    31, 172, 219, 228, 21, 18, 111, 112, 113, 77, 85, 179, 255, 38, 120, 114, 40, 42, 1, 196, 245, 209, 10, 25, 109, 100, 80, 8, 43, 154, 1, 51,
    26, 71, 88, 43, 29, 140, 166, 213, 37, 43, 154, 61, 63, 30, 155, 67, 45, 68, 1, 209, 142, 78, 78, 16, 255, 128, 34, 197, 171, 41, 40, 5,
    102, 211, 183, 4, 1, 221, 51, 50, 17, 168, 209, 192, 23, 25, 82, 125, 98, 42, 88, 104, 85, 117, 175, 82, 95, 84, 53, 89, 128, 100, 113, 101,
    45, 75, 79, 123, 47, 51, 128, 81, 171, 1, 57, 17, 5, 71, 102, 57, 53, 41, 49, 115, 21, 2, 10, 102, 255, 166, 23, 6, 38, 33, 13, 121,
    57, 73, 26, 1, 85, 41, 10, 67, 138, 77, 110, 90, 47, 114, 101, 29, 16, 10, 85, 128, 101, 196, 26, 57, 18, 10, 102, 102, 213, 34, 20, 43,
    117, 20, 15, 36, 163, 128, 68, 1, 26, 138, 31, 36, 171, 27, 166, 38, 44, 229, 67, 87, 58, 169, 82, 115, 26, 59, 179, 63, 59, 90, 180, 59,
    166, 93, 73, 154, 40, 40, 21, 116, 143, 209, 34, 39, 175, 57, 46, 22, 24, 128, 1, 54, 17, 37, 47, 15, 16, 183, 34, 223, 49, 45, 183, 46,
    17, 33, 183, 6, 98, 15, 32, 183, 65, 32, 73, 115, 28, 128, 23, 128, 205, 40, 3, 9, 115, 51, 192, 18, 6, 223, 87, 37, 9, 115, 59, 77,
    64, 21, 47, 104, 55, 44, 218, 9, 54, 53, 130, 226, 64, 90, 70, 205, 40, 41, 23, 26, 57, 54, 57, 112, 184, 5, 41, 38, 166, 213, 30, 34,
    26, 133, 152, 116, 10, 32, 134, 75, 32, 12, 51, 192, 255, 160, 43, 51, 39, 19, 53, 221, 26, 114, 32, 73, 255, 31, 9, 65, 234, 2, 15, 1,
    118, 73, 88, 31, 35, 67, 102, 85, 55, 186, 85, 56, 21, 23, 111, 59, 205, 45, 37, 192, 55, 38, 70, 124, 73, 102, 1, 34, 98, 102, 61, 71,
    37, 34, 53, 31, 243, 192, 69, 60, 71, 38, 73, 119, 28, 222, 37, 68, 45, 128, 34, 1, 47, 11, 245, 171, 62, 17, 19, 70, 146, 85, 55, 62,
    70, 75, 15, 9, 9, 64, 255, 184, 119, 16, 37, 43, 37, 154, 100, 163, 85, 160, 1, 63, 9, 92, 136, 28, 64, 32, 201, 85, 86, 6, 28, 5,
    64, 255, 25, 248, 1, 56, 8, 17, 132, 137, 255, 55, 116, 128, 58, 15, 20, 82, 135, 57, 26, 121, 40, 164, 50, 31, 137, 154, 133, 25, 35, 218,
    51, 103, 44, 131, 131, 123, 31, 6, 158, 86, 40, 64, 135, 148, 224, 45, 183, 128, 22, 26, 17, 131, 240, 154, 14, 1, 209, 83, 12, 13, 54, 192,
    255, 68, 47, 28, 45, 16, 21, 91, 64, 222, 7, 1, 197, 56, 21, 39, 155, 60, 138, 23, 102, 213, 85, 26, 85, 85, 128, 128, 32, 146, 171, 18,
    11, 7, 63, 144, 171, 4, 4, 246, 35, 27, 10, 146, 174, 171, 12, 26, 128, 190, 80, 35, 99, 180, 80, 126, 54, 45, 85, 126, 47, 87, 176, 51,
    41, 20, 32, 101, 75, 128, 139, 118, 146, 116, 128, 85, 56, 41, 15, 176, 236, 85, 37, 9, 62, 146, 36, 19, 30, 171, 255, 97, 27, 20, 71, 30,
    17, 119, 118, 255, 17, 18, 138, 101, 38, 60, 138, 55, 70, 43, 26, 142, 138, 45, 61, 62, 219, 1, 81, 188, 64, 32, 41, 20, 117, 151, 142, 20,
    21, 163, 112, 19, 12, 61, 195, 128, 48, 4, 24
]

const VP8_LEFT_CTX_INDEX : [25]i32 = [
    0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8
]

const VP8_ABOVE_CTX_INDEX : [25]i32 = [
    0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3, 4, 5, 4, 5, 6, 7, 6, 7, 8
]

const VP8_ZIGZAG : [16]i32 = [
    0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15
]

const VP8_BANDS_X : [16]i32 = [
    0, 33, 66, 99, 198, 132, 165, 198, 198, 198, 198, 198, 198, 198, 198, 231
]
using namespace std;

struct Vp8Image {
    var width : int
    var height : int
    var channels : int
    var pixels : vector<u8>
}

struct Vp8Bool {
    var pos : size_t
    var end : size_t
    var range : u32
    var value : u32
    var bit_count : i32
}

func vp8_bool_new() : Vp8Bool {
    return Vp8Bool { pos : 0u, end : 0u, range : 0u32, value : 0u32, bit_count : 0 }
}

func vp8_bool_init(st : &mut Vp8Bool, data : &vector<u8>, start : size_t, end : size_t) {
    st.pos = start
    st.end = end
    st.range = 255u32
    st.bit_count = 0
    if(end >= start + 2u) {
        st.value = ((data.at(start) as u32) << 8u32) | (data.at(start + 1u) as u32)
        st.pos = start + 2u
    } else {
        st.value = 0u32
        st.pos = end
    }
}

func vp8_bool_get(st : &mut Vp8Bool, data : &vector<u8>, probability : i32) : i32 {
    var split : u32 = 1u32 + (((st.range - 1u32) * (probability as u32)) >> 8u32)
    var split_shifted = split << 8u32
    var retval = 0
    if(st.value >= split_shifted) {
        retval = 1
        st.range = st.range - split
        st.value = st.value - split_shifted
    } else {
        retval = 0
        st.range = split
    }
    while(st.range < 128u32) {
        st.value = st.value << 1u32
        st.range = st.range << 1u32
        st.bit_count += 1
        if(st.bit_count == 8) {
            st.bit_count = 0
            if(st.pos < st.end) {
                st.value = st.value | (data.at(st.pos) as u32)
                st.pos += 1u
            }
        }
    }
    return retval
}

func vp8_bool_get_bit(st : &mut Vp8Bool, data : &vector<u8>) : i32 {
    return vp8_bool_get(st, data, 128)
}

func vp8_bool_get_uint(st : &mut Vp8Bool, data : &vector<u8>, bits : i32) : u32 {
    var z : u32 = 0u32
    var b = bits - 1
    while(b >= 0) {
        if(vp8_bool_get_bit(st, data) != 0) {
            z = z | (1u32 << (b as u32))
        }
        b -= 1
    }
    return z
}

func vp8_bool_get_int(st : &mut Vp8Bool, data : &vector<u8>, bits : i32) : i32 {
    var z = vp8_bool_get_uint(st, data, bits) as i32
    if(vp8_bool_get_bit(st, data) != 0) { return -z }
    return z
}

func vp8_bool_maybe_int(st : &mut Vp8Bool, data : &vector<u8>, bits : i32) : i32 {
    if(vp8_bool_get_bit(st, data) != 0) { return vp8_bool_get_int(st, data, bits) }
    return 0
}

func vp8_read_tree(st : &mut Vp8Bool, data : &vector<u8>, tree_off : size_t,
                   prob_off : size_t) : i32 {
    var i : i32 = 0
    var guard = 0
    while(guard < 16) {
        var pidx = prob_off + ((i as size_t) >> 1u)
        var bit = vp8_bool_get(st, data, VP8_TREE_PROBS[pidx])
        var tidx = tree_off + (i as size_t) + (bit as size_t)
        i = VP8_TREES[tidx]
        if(i <= 0) { return -i }
        guard += 1
    }
    return 0
}

struct Vp8Dec {
    var width : int
    var height : int
    var mb_cols : size_t
    var mb_rows : size_t
    var bcols : size_t
    var stride_y : size_t
    var stride_uv : size_t
    var off_y : size_t
    var off_uv : size_t
    var y : vector<u8>
    var u : vector<u8>
    var v : vector<u8>
    var mb_ymode : vector<u8>
    var mb_uvmode : vector<u8>
    var mb_bmodes : vector<u8>
    var mb_skip : vector<u8>
    var mb_seg : vector<u8>
    var mb_eob : vector<u8>
    var coeffs : vector<i32>
    var coeff_probs : vector<i32>
    var part_pos : vector<size_t>
    var part_end : vector<size_t>
    var part_range : vector<u32>
    var part_value : vector<u32>
    var part_bit_count : vector<i32>
    var partitions : size_t
    var seg_enabled : bool
    var seg_update_map : bool
    var seg_abs : bool
    var seg_tree_probs : [3]i32
    var seg_quant_idx : [4]i32
    var seg_lf_level : [4]i32
    var lf_use_simple : bool
    var lf_level : i32
    var lf_sharpness : i32
    var lf_delta_enabled : bool
    var lf_ref_delta : [4]i32
    var lf_mode_delta : [4]i32
    var skip_enabled : bool
    var skip_prob : i32
    var dq : [24]i32
}

func vp8_part_get(ctx : &mut Vp8Dec, part : size_t, data : &vector<u8>,
                  probability : i32) : i32 {
    var r = ctx.part_range.at(part)
    var val = ctx.part_value.at(part)
    var pos = ctx.part_pos.at(part)
    var end = ctx.part_end.at(part)
    var bc = ctx.part_bit_count.at(part)
    var split : u32 = 1u32 + (((r - 1u32) * (probability as u32)) >> 8u32)
    var split_shifted = split << 8u32
    var retval = 0
    if(val >= split_shifted) {
        retval = 1
        r = r - split
        val = val - split_shifted
    } else {
        retval = 0
        r = split
    }
    while(r < 128u32) {
        val = val << 1u32
        r = r << 1u32
        bc += 1
        if(bc == 8) {
            bc = 0
            if(pos < end) {
                val = val | (data.at(pos) as u32)
                pos += 1u
            }
        }
    }
    ctx.part_range.set(part, r)
    ctx.part_value.set(part, val)
    ctx.part_pos.set(part, pos)
    ctx.part_bit_count.set(part, bc)
    return retval
}

// ---------------- transforms ----------------

func vp8_walsh(inp : &[16]i32, out : &mut [16]i32) {
    var i : size_t = 0u
    while(i < 4u) {
        var a1 = inp[i] + inp[i + 12u]
        var b1 = inp[i + 4u] + inp[i + 8u]
        var c1 = inp[i + 4u] - inp[i + 8u]
        var d1 = inp[i] - inp[i + 12u]
        out[i] = a1 + b1
        out[i + 4u] = c1 + d1
        out[i + 8u] = a1 - b1
        out[i + 12u] = d1 - c1
        i += 1u
    }
    var row : size_t = 0u
    while(row < 4u) {
        var b = row * 4u
        var a1 = out[b] + out[b + 3u]
        var b1 = out[b + 1u] + out[b + 2u]
        var c1 = out[b + 1u] - out[b + 2u]
        var d1 = out[b] - out[b + 3u]
        var a2 = a1 + b1
        var b2 = c1 + d1
        var c2 = a1 - b1
        var d2 = d1 - c1
        out[b] = (a2 + 3) >> 3
        out[b + 1u] = (b2 + 3) >> 3
        out[b + 2u] = (c2 + 3) >> 3
        out[b + 3u] = (d2 + 3) >> 3
        row += 1u
    }
}

func vp8_idct_add(plane : &mut vector<u8>, base : size_t, stride : size_t,
                  coeffs : &vector<i32>, coff : size_t) {
    var tmp : [16]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var i : size_t = 0u
    while(i < 4u) {
        var c0 = coeffs.at(coff + i)
        var c1 = coeffs.at(coff + i + 4u)
        var c2 = coeffs.at(coff + i + 8u)
        var c3 = coeffs.at(coff + i + 12u)
        var a1 = c0 + c2
        var b1 = c0 - c2
        var t1 = (c1 * 35468) >> 16
        var t2 = c3 + ((c3 * 20091) >> 16)
        var cc1 = t1 - t2
        var t3 = c1 + ((c1 * 20091) >> 16)
        var t4 = (c3 * 35468) >> 16
        var d1 = t3 + t4
        tmp[i] = a1 + d1
        tmp[12u + i] = a1 - d1
        tmp[4u + i] = b1 + cc1
        tmp[8u + i] = b1 - cc1
        i += 1u
    }
    var row : size_t = 0u
    while(row < 4u) {
        var b = row * 4u
        var c0 = tmp[b]
        var c1 = tmp[b + 1u]
        var c2 = tmp[b + 2u]
        var c3 = tmp[b + 3u]
        var a1 = c0 + c2
        var b1 = c0 - c2
        var t1 = (c1 * 35468) >> 16
        var t2 = c3 + ((c3 * 20091) >> 16)
        var cc1 = t1 - t2
        var t3 = c1 + ((c1 * 20091) >> 16)
        var t4 = (c3 * 35468) >> 16
        var d1 = t3 + t4
        var pbase = base + row * stride
        var p0 = plane.at(pbase) as i32
        var p1 = plane.at(pbase + 1u) as i32
        var p2 = plane.at(pbase + 2u) as i32
        var p3 = plane.at(pbase + 3u) as i32
        var v0 = p0 + ((a1 + d1 + 4) >> 3)
        var v3 = p3 + ((a1 - d1 + 4) >> 3)
        var v1 = p1 + ((b1 + cc1 + 4) >> 3)
        var v2 = p2 + ((b1 - cc1 + 4) >> 3)
        if(v0 < 0) { v0 = 0 }
        if(v0 > 255) { v0 = 255 }
        if(v1 < 0) { v1 = 0 }
        if(v1 > 255) { v1 = 255 }
        if(v2 < 0) { v2 = 0 }
        if(v2 > 255) { v2 = 255 }
        if(v3 < 0) { v3 = 0 }
        if(v3 > 255) { v3 = 255 }
        plane.set(pbase, v0 as u8)
        plane.set(pbase + 3u, v3 as u8)
        plane.set(pbase + 1u, v1 as u8)
        plane.set(pbase + 2u, v2 as u8)
        row += 1u
    }
}

// ---------------- token decoding ----------------

func vp8_tok_block(ctx : &mut Vp8Dec, data : &vector<u8>, part : size_t,
                   blk_i : size_t, typ : i32, left : &mut [9]i32,
                   above : &mut vector<i32>, above_off : size_t,
                   coff : size_t, dqdc : i32, dqac : i32) : i32 {
    var li = VP8_LEFT_CTX_INDEX[blk_i] as size_t
    var ai = VP8_ABOVE_CTX_INDEX[blk_i] as size_t
    var tctx = left[li] + above.at(above_off + ai)
    var c : size_t = 0u
    if(typ == 0) { c = 1u }
    var ctx_off : size_t = (tctx as size_t) * 11u
    var type_base : size_t = (typ as size_t) * 264u
    var done = false
    var check_eob = true
    while(!done) {
        var bp = type_base + (VP8_BANDS_X[c] as size_t) + ctx_off
        if(check_eob) {
            if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp)) == 0) {
                done = true
            } else {
                check_eob = false
            }
        }
        if(!done && !check_eob) {
            if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 1u)) == 0) {
                if(c < 15u) {
                    c += 1u
                    ctx_off = 0u
                    check_eob = false
                } else {
                    done = true
                }
            } else {
                var val : i32 = 0
                var next_ctx : size_t = 22u
                if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 2u)) == 0) {
                    val = 1
                    next_ctx = 11u
                } else if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 3u)) == 0) {
                    if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 4u)) == 0) {
                        val = 2
                    } else if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 5u)) == 0) {
                        val = 3
                    } else {
                        val = 4
                    }
                } else if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 6u)) == 0) {
                    if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 7u)) == 0) {
                        val = 5
                        if(vp8_part_get(ctx, part, data, 159) != 0) { val += 1 }
                    } else {
                        val = 7
                        if(vp8_part_get(ctx, part, data, 165) != 0) { val += 2 }
                        if(vp8_part_get(ctx, part, data, 145) != 0) { val += 1 }
                    }
                } else if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 8u)) == 0) {
                    if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 9u)) == 0) {
                        val = 11
                        if(vp8_part_get(ctx, part, data, 173) != 0) { val += 4 }
                        if(vp8_part_get(ctx, part, data, 148) != 0) { val += 2 }
                        if(vp8_part_get(ctx, part, data, 140) != 0) { val += 1 }
                    } else {
                        val = 19
                        if(vp8_part_get(ctx, part, data, 176) != 0) { val += 8 }
                        if(vp8_part_get(ctx, part, data, 155) != 0) { val += 4 }
                        if(vp8_part_get(ctx, part, data, 140) != 0) { val += 2 }
                        if(vp8_part_get(ctx, part, data, 135) != 0) { val += 1 }
                    }
                } else if(vp8_part_get(ctx, part, data, ctx.coeff_probs.at(bp + 10u)) == 0) {
                    val = 35
                    if(vp8_part_get(ctx, part, data, 180) != 0) { val += 16 }
                    if(vp8_part_get(ctx, part, data, 157) != 0) { val += 8 }
                    if(vp8_part_get(ctx, part, data, 141) != 0) { val += 4 }
                    if(vp8_part_get(ctx, part, data, 134) != 0) { val += 2 }
                    if(vp8_part_get(ctx, part, data, 130) != 0) { val += 1 }
                } else {
                    val = 67
                    var pb : [11]i32 = [129, 130, 133, 140, 153, 177, 196, 230, 243, 254, 254]
                    var bit : size_t = 11u
                    while(bit > 0u) {
                        bit -= 1u
                        if(vp8_part_get(ctx, part, data, pb[bit]) != 0) {
                            val += (1 << (bit as i32))
                        }
                    }
                }
                if(vp8_part_get(ctx, part, data, 128) != 0) { val = -val }
                var dq = dqac
                if(c == 0u) { dq = dqdc }
                var cv = val * dq
                var z = VP8_ZIGZAG[c] as size_t
                ctx.coeffs.set(coff + z, cv)
                if(c < 15u) {
                    ctx_off = next_ctx
                    c += 1u
                    check_eob = true
                } else {
                    done = true
                }
            }
        }
    }
    var init_c : size_t = 0u
    if(typ == 0) { init_c = 1u }
    var tfin = 1
    if(c == init_c) { tfin = 0 }
    left[li] = tfin
    above.set(above_off + ai, tfin)
    return tfin
}

func vp8_decode_tokens_row(ctx : &mut Vp8Dec, data : &vector<u8>,
                           above : &mut vector<i32>, row : size_t) {
    var left : [9]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0]
    var part = row % ctx.partitions
    var col : size_t = 0u
    while(col < ctx.mb_cols) {
        var coff = col * 400u
        var k : size_t = 0u
        while(k < 400u) {
            ctx.coeffs.set(coff + k, 0)
            k += 1u
        }
        var pidx = (row + 1u) * ctx.bcols + (col + 1u)
        var ym = ctx.mb_ymode.at(pidx) as i32
        var above_off = col * 9u
        var nonzero = 0
        if(ctx.mb_skip.at(pidx) != 0u8) {
            k = 0u
            while(k < 8u) {
                left[k] = 0
                above.set(above_off + k, 0)
                k += 1u
            }
            if(ym != 4) {
                left[8] = 0
                above.set(above_off + 8u, 0)
            }
        } else {
            var seg = ctx.mb_seg.at(pidx) as size_t
            var db = seg * 6u
            var y1dc = ctx.dq[db]
            var y1ac = ctx.dq[db + 1u]
            var uvdc = ctx.dq[db + 2u]
            var uvac = ctx.dq[db + 3u]
            var y2dc = ctx.dq[db + 4u]
            var y2ac = ctx.dq[db + 5u]
            if(ym != 4) {
                nonzero |= vp8_tok_block(ctx, data, part, 24u, 1, &mut left,
                                         above, above_off, coff + 24u * 16u,
                                         y2dc, y2ac)
            }
            var i : size_t = 0u
            if(ym == 4) {
                while(i < 16u) {
                    nonzero |= vp8_tok_block(ctx, data, part, i, 3, &mut left,
                                             above, above_off, coff + i * 16u,
                                             y1dc, y1ac)
                    i += 1u
                }
            } else {
                while(i < 16u) {
                    nonzero |= vp8_tok_block(ctx, data, part, i, 0, &mut left,
                                             above, above_off, coff + i * 16u,
                                             y1dc, y1ac)
                    i += 1u
                }
            }
            i = 16u
            while(i < 24u) {
                nonzero |= vp8_tok_block(ctx, data, part, i, 2, &mut left,
                                         above, above_off, coff + i * 16u,
                                         uvdc, uvac)
                i += 1u
            }
        }
        if(nonzero != 0) { ctx.mb_eob.set(pidx, 1u8) } else { ctx.mb_eob.set(pidx, 0u8) }
        col += 1u
    }
}

// ---------------- mode decoding ----------------

func vp8_above_block_mode(ctx : &Vp8Dec, row : size_t, col : size_t, b : size_t) : i32 {
    var this_idx = (row + 1u) * ctx.bcols + (col + 1u)
    if(b < 4u) {
        var above_idx = row * ctx.bcols + (col + 1u)
        var ym = ctx.mb_ymode.at(above_idx) as i32
        if(ym == 0) { return 0 }
        if(ym == 1) { return 2 }
        if(ym == 2) { return 3 }
        if(ym == 3) { return 1 }
        if(ym == 4) { return ctx.mb_bmodes.at(above_idx * 16u + b + 12u) as i32 }
        return 0
    }
    return ctx.mb_bmodes.at(this_idx * 16u + b - 4u) as i32
}

func vp8_left_block_mode(ctx : &Vp8Dec, row : size_t, col : size_t, b : size_t) : i32 {
    var this_idx = (row + 1u) * ctx.bcols + (col + 1u)
    if((b & 3u) == 0u) {
        var left_idx = (row + 1u) * ctx.bcols + col
        var ym = ctx.mb_ymode.at(left_idx) as i32
        if(ym == 0) { return 0 }
        if(ym == 1) { return 2 }
        if(ym == 2) { return 3 }
        if(ym == 3) { return 1 }
        if(ym == 4) { return ctx.mb_bmodes.at(left_idx * 16u + b + 3u) as i32 }
        return 0
    }
    return ctx.mb_bmodes.at(this_idx * 16u + b - 1u) as i32
}

func vp8_decode_modes_row(ctx : &mut Vp8Dec, hb : &mut Vp8Bool,
                          data : &vector<u8>, row : size_t) {
    var col : size_t = 0u
    while(col < ctx.mb_cols) {
        var pidx = (row + 1u) * ctx.bcols + (col + 1u)
        var seg_id : i32 = 0
        if(ctx.seg_enabled && ctx.seg_update_map) {
            if(vp8_bool_get(hb, data, ctx.seg_tree_probs[0]) != 0) {
                seg_id = 2 + vp8_bool_get(hb, data, ctx.seg_tree_probs[2])
            } else {
                seg_id = vp8_bool_get(hb, data, ctx.seg_tree_probs[1])
            }
        }
        ctx.mb_seg.set(pidx, seg_id as u8)
        var skip : i32 = 0
        if(ctx.skip_enabled) {
            skip = vp8_bool_get(hb, data, ctx.skip_prob)
        }
        ctx.mb_skip.set(pidx, skip as u8)
        var ym = vp8_read_tree(hb, data, 0u, 0u)
        if(ym == 4) {
            var b : size_t = 0u
            while(b < 16u) {
                var a = vp8_above_block_mode(ctx, row, col, b)
                var l = vp8_left_block_mode(ctx, row, col, b)
                var boff = 7u + (a as size_t) * 90u + (l as size_t) * 9u
                var bm = vp8_read_tree(hb, data, 14u, boff)
                ctx.mb_bmodes.set(pidx * 16u + b, bm as u8)
                b += 1u
            }
        }
        var uvm = vp8_read_tree(hb, data, 8u, 4u)
        ctx.mb_ymode.set(pidx, ym as u8)
        ctx.mb_uvmode.set(pidx, uvm as u8)
        col += 1u
    }
}

// ---------------- intra prediction ----------------

func vp8_pred_dc(plane : &mut vector<u8>, idx : size_t, stride : size_t, n : size_t) {
    var dc : i32 = 0
    var i : size_t = 0u
    while(i < n) {
        dc += (plane.at(idx - 1u + i * stride) as i32) +
              (plane.at(idx - stride + i) as i32)
        i += 1u
    }
    if(n == 16u) {
        dc = (dc + 16) >> 5
    } else if(n == 8u) {
        dc = (dc + 8) >> 4
    } else {
        dc = (dc + 4) >> 3
    }
    i = 0u
    while(i < n) {
        var j : size_t = 0u
        while(j < n) {
            plane.set(idx + i * stride + j, dc as u8)
            j += 1u
        }
        i += 1u
    }
}

func vp8_pred_v(plane : &mut vector<u8>, idx : size_t, stride : size_t, n : size_t) {
    var i : size_t = 0u
    while(i < n) {
        var j : size_t = 0u
        while(j < n) {
            plane.set(idx + i * stride + j, plane.at(idx - stride + j))
            j += 1u
        }
        i += 1u
    }
}

func vp8_pred_h(plane : &mut vector<u8>, idx : size_t, stride : size_t, n : size_t) {
    var i : size_t = 0u
    while(i < n) {
        var v = plane.at(idx - 1u + i * stride)
        var j : size_t = 0u
        while(j < n) {
            plane.set(idx + i * stride + j, v)
            j += 1u
        }
        i += 1u
    }
}

func vp8_pred_tm(plane : &mut vector<u8>, idx : size_t, stride : size_t, n : size_t) {
    var p = plane.at(idx - stride - 1u) as i32
    var r : size_t = 0u
    while(r < n) {
        var left = plane.at(idx - 1u + r * stride) as i32
        var c : size_t = 0u
        while(c < n) {
            var v = left + (plane.at(idx - stride + c) as i32) - p
            if(v < 0) { v = 0 }
            if(v > 255) { v = 255 }
            plane.set(idx + r * stride + c, v as u8)
            c += 1u
        }
        r += 1u
    }
}

func vp8_clamp_u8(v : i32) : u8 {
    if(v < 0) { return 0u8 }
    if(v > 255) { return 255u8 }
    return v as u8
}

func vp8_pred_ve4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var a0 = plane.at(idx - stride - 1u) as i32
    var a1 = plane.at(idx - stride) as i32
    var a2 = plane.at(idx - stride + 1u) as i32
    var a3 = plane.at(idx - stride + 2u) as i32
    var a4 = plane.at(idx - stride + 3u) as i32
    var a5 = plane.at(idx - stride + 4u) as i32
    var p0 = (a0 + 2 * a1 + a2 + 2) >> 2
    var p1 = (a1 + 2 * a2 + a3 + 2) >> 2
    var p2 = (a2 + 2 * a3 + a4 + 2) >> 2
    var p3 = (a3 + 2 * a4 + a5 + 2) >> 2
    var r : size_t = 0u
    while(r < 4u) {
        plane.set(idx + r * stride, p0 as u8)
        plane.set(idx + r * stride + 1u, p1 as u8)
        plane.set(idx + r * stride + 2u, p2 as u8)
        plane.set(idx + r * stride + 3u, p3 as u8)
        r += 1u
    }
}

func vp8_pred_he4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var l0 = plane.at(idx - stride - 1u) as i32
    var l1 = plane.at(idx - 1u) as i32
    var l2 = plane.at(idx - 1u + stride) as i32
    var l3 = plane.at(idx - 1u + 2u * stride) as i32
    var l4 = plane.at(idx - 1u + 3u * stride) as i32
    var p0 = (l0 + 2 * l1 + l2 + 2) >> 2
    var p1 = (l1 + 2 * l2 + l3 + 2) >> 2
    var p2 = (l2 + 2 * l3 + l4 + 2) >> 2
    var p3 = (l3 + 3 * l4 + 2) >> 2
    var c : size_t = 0u
    while(c < 4u) {
        plane.set(idx + c, p0 as u8)
        plane.set(idx + stride + c, p1 as u8)
        plane.set(idx + 2u * stride + c, p2 as u8)
        plane.set(idx + 3u * stride + c, p3 as u8)
        c += 1u
    }
}

func vp8_pred_ld4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var a0 = plane.at(idx - stride) as i32
    var a1 = plane.at(idx - stride + 1u) as i32
    var a2 = plane.at(idx - stride + 2u) as i32
    var a3 = plane.at(idx - stride + 3u) as i32
    var a4 = plane.at(idx - stride + 4u) as i32
    var a5 = plane.at(idx - stride + 5u) as i32
    var a6 = plane.at(idx - stride + 6u) as i32
    var a7 = plane.at(idx - stride + 7u) as i32
    var p0 = (a0 + 2 * a1 + a2 + 2) >> 2
    var p1 = (a1 + 2 * a2 + a3 + 2) >> 2
    var p2 = (a2 + 2 * a3 + a4 + 2) >> 2
    var p3 = (a3 + 2 * a4 + a5 + 2) >> 2
    var p4 = (a4 + 2 * a5 + a6 + 2) >> 2
    var p5 = (a5 + 2 * a6 + a7 + 2) >> 2
    var p6 = (a6 + 3 * a7 + 2) >> 2
    plane.set(idx, p0 as u8)
    plane.set(idx + 1u, p1 as u8)
    plane.set(idx + 2u, p2 as u8)
    plane.set(idx + 3u, p3 as u8)
    plane.set(idx + stride, p1 as u8)
    plane.set(idx + stride + 1u, p2 as u8)
    plane.set(idx + stride + 2u, p3 as u8)
    plane.set(idx + stride + 3u, p4 as u8)
    plane.set(idx + 2u * stride, p2 as u8)
    plane.set(idx + 2u * stride + 1u, p3 as u8)
    plane.set(idx + 2u * stride + 2u, p4 as u8)
    plane.set(idx + 2u * stride + 3u, p5 as u8)
    plane.set(idx + 3u * stride, p3 as u8)
    plane.set(idx + 3u * stride + 1u, p4 as u8)
    plane.set(idx + 3u * stride + 2u, p5 as u8)
    plane.set(idx + 3u * stride + 3u, p6 as u8)
}

func vp8_pred_rd4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var al = plane.at(idx - stride - 1u) as i32
    var a0 = plane.at(idx - stride) as i32
    var a1 = plane.at(idx - stride + 1u) as i32
    var a2 = plane.at(idx - stride + 2u) as i32
    var a3 = plane.at(idx - stride + 3u) as i32
    var l0 = plane.at(idx - 1u) as i32
    var l1 = plane.at(idx - 1u + stride) as i32
    var l2 = plane.at(idx - 1u + 2u * stride) as i32
    var l3 = plane.at(idx - 1u + 3u * stride) as i32
    var p0 = (l0 + 2 * al + a0 + 2) >> 2
    var p1 = (al + 2 * a0 + a1 + 2) >> 2
    var p2 = (a0 + 2 * a1 + a2 + 2) >> 2
    var p3 = (a1 + 2 * a2 + a3 + 2) >> 2
    var p4 = (l1 + 2 * l0 + al + 2) >> 2
    var p5 = (l2 + 2 * l1 + l0 + 2) >> 2
    var p6 = (l3 + 2 * l2 + l1 + 2) >> 2
    plane.set(idx, p0 as u8)
    plane.set(idx + 1u, p1 as u8)
    plane.set(idx + 2u, p2 as u8)
    plane.set(idx + 3u, p3 as u8)
    plane.set(idx + stride, p4 as u8)
    plane.set(idx + stride + 1u, p0 as u8)
    plane.set(idx + stride + 2u, p1 as u8)
    plane.set(idx + stride + 3u, p2 as u8)
    plane.set(idx + 2u * stride, p5 as u8)
    plane.set(idx + 2u * stride + 1u, p4 as u8)
    plane.set(idx + 2u * stride + 2u, p0 as u8)
    plane.set(idx + 2u * stride + 3u, p1 as u8)
    plane.set(idx + 3u * stride, p6 as u8)
    plane.set(idx + 3u * stride + 1u, p5 as u8)
    plane.set(idx + 3u * stride + 2u, p4 as u8)
    plane.set(idx + 3u * stride + 3u, p0 as u8)
}

func vp8_pred_vr4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var al = plane.at(idx - stride - 1u) as i32
    var a0 = plane.at(idx - stride) as i32
    var a1 = plane.at(idx - stride + 1u) as i32
    var a2 = plane.at(idx - stride + 2u) as i32
    var a3 = plane.at(idx - stride + 3u) as i32
    var l0 = plane.at(idx - 1u) as i32
    var l1 = plane.at(idx - 1u + stride) as i32
    var l2 = plane.at(idx - 1u + 2u * stride) as i32
    var p0 = (al + a0 + 1) >> 1
    var p1 = (a0 + a1 + 1) >> 1
    var p2 = (a1 + a2 + 1) >> 1
    var p3 = (a2 + a3 + 1) >> 1
    var p4 = (l0 + 2 * al + a0 + 2) >> 2
    var p5 = (al + 2 * a0 + a1 + 2) >> 2
    var p6 = (a0 + 2 * a1 + a2 + 2) >> 2
    var p7 = (a1 + 2 * a2 + a3 + 2) >> 2
    var p8 = (l1 + 2 * l0 + al + 2) >> 2
    var p9 = (l2 + 2 * l1 + l0 + 2) >> 2
    plane.set(idx, p0 as u8)
    plane.set(idx + 1u, p1 as u8)
    plane.set(idx + 2u, p2 as u8)
    plane.set(idx + 3u, p3 as u8)
    plane.set(idx + stride, p4 as u8)
    plane.set(idx + stride + 1u, p5 as u8)
    plane.set(idx + stride + 2u, p6 as u8)
    plane.set(idx + stride + 3u, p7 as u8)
    plane.set(idx + 2u * stride, p8 as u8)
    plane.set(idx + 2u * stride + 1u, p0 as u8)
    plane.set(idx + 2u * stride + 2u, p1 as u8)
    plane.set(idx + 2u * stride + 3u, p2 as u8)
    plane.set(idx + 3u * stride, p9 as u8)
    plane.set(idx + 3u * stride + 1u, p4 as u8)
    plane.set(idx + 3u * stride + 2u, p5 as u8)
    plane.set(idx + 3u * stride + 3u, p6 as u8)
}

func vp8_pred_vl4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var a0 = plane.at(idx - stride) as i32
    var a1 = plane.at(idx - stride + 1u) as i32
    var a2 = plane.at(idx - stride + 2u) as i32
    var a3 = plane.at(idx - stride + 3u) as i32
    var a4 = plane.at(idx - stride + 4u) as i32
    var a5 = plane.at(idx - stride + 5u) as i32
    var a6 = plane.at(idx - stride + 6u) as i32
    var a7 = plane.at(idx - stride + 7u) as i32
    var p0 = (a0 + a1 + 1) >> 1
    var p1 = (a1 + a2 + 1) >> 1
    var p2 = (a2 + a3 + 1) >> 1
    var p3 = (a3 + a4 + 1) >> 1
    var p4 = (a0 + 2 * a1 + a2 + 2) >> 2
    var p5 = (a1 + 2 * a2 + a3 + 2) >> 2
    var p6 = (a2 + 2 * a3 + a4 + 2) >> 2
    var p7 = (a3 + 2 * a4 + a5 + 2) >> 2
    var p8 = (a4 + 2 * a5 + a6 + 2) >> 2
    var p9 = (a5 + 2 * a6 + a7 + 2) >> 2
    plane.set(idx, p0 as u8)
    plane.set(idx + 1u, p1 as u8)
    plane.set(idx + 2u, p2 as u8)
    plane.set(idx + 3u, p3 as u8)
    plane.set(idx + stride, p4 as u8)
    plane.set(idx + stride + 1u, p5 as u8)
    plane.set(idx + stride + 2u, p6 as u8)
    plane.set(idx + stride + 3u, p7 as u8)
    plane.set(idx + 2u * stride, p1 as u8)
    plane.set(idx + 2u * stride + 1u, p2 as u8)
    plane.set(idx + 2u * stride + 2u, p3 as u8)
    plane.set(idx + 2u * stride + 3u, p8 as u8)
    plane.set(idx + 3u * stride, p5 as u8)
    plane.set(idx + 3u * stride + 1u, p6 as u8)
    plane.set(idx + 3u * stride + 2u, p7 as u8)
    plane.set(idx + 3u * stride + 3u, p9 as u8)
}

func vp8_pred_hd4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var al = plane.at(idx - stride - 1u) as i32
    var a0 = plane.at(idx - stride) as i32
    var a1 = plane.at(idx - stride + 1u) as i32
    var a2 = plane.at(idx - stride + 2u) as i32
    var l0 = plane.at(idx - 1u) as i32
    var l1 = plane.at(idx - 1u + stride) as i32
    var l2 = plane.at(idx - 1u + 2u * stride) as i32
    var l3 = plane.at(idx - 1u + 3u * stride) as i32
    var p0 = (l0 + al + 1) >> 1
    var p1 = (l0 + 2 * al + a0 + 2) >> 2
    var p2 = (al + 2 * a0 + a1 + 2) >> 2
    var p3 = (a0 + 2 * a1 + a2 + 2) >> 2
    var p4 = (l1 + l0 + 1) >> 1
    var p5 = (l1 + 2 * l0 + al + 2) >> 2
    var p6 = (l2 + l1 + 1) >> 1
    var p7 = (l2 + 2 * l1 + l0 + 2) >> 2
    var p8 = (l3 + l2 + 1) >> 1
    var p9 = (l3 + 2 * l2 + l1 + 2) >> 2
    plane.set(idx, p0 as u8)
    plane.set(idx + 1u, p1 as u8)
    plane.set(idx + 2u, p2 as u8)
    plane.set(idx + 3u, p3 as u8)
    plane.set(idx + stride, p4 as u8)
    plane.set(idx + stride + 1u, p5 as u8)
    plane.set(idx + stride + 2u, p0 as u8)
    plane.set(idx + stride + 3u, p1 as u8)
    plane.set(idx + 2u * stride, p6 as u8)
    plane.set(idx + 2u * stride + 1u, p7 as u8)
    plane.set(idx + 2u * stride + 2u, p4 as u8)
    plane.set(idx + 2u * stride + 3u, p5 as u8)
    plane.set(idx + 3u * stride, p8 as u8)
    plane.set(idx + 3u * stride + 1u, p9 as u8)
    plane.set(idx + 3u * stride + 2u, p6 as u8)
    plane.set(idx + 3u * stride + 3u, p7 as u8)
}

func vp8_pred_hu4(plane : &mut vector<u8>, idx : size_t, stride : size_t) {
    var l0 = plane.at(idx - 1u) as i32
    var l1 = plane.at(idx - 1u + stride) as i32
    var l2 = plane.at(idx - 1u + 2u * stride) as i32
    var l3 = plane.at(idx - 1u + 3u * stride) as i32
    var p0 = (l0 + l1 + 1) >> 1
    var p1 = (l0 + 2 * l1 + l2 + 2) >> 2
    var p2 = (l1 + l2 + 1) >> 1
    var p3 = (l1 + 2 * l2 + l3 + 2) >> 2
    var p4 = (l2 + l3 + 1) >> 1
    var p5 = (l2 + 3 * l3 + 2) >> 2
    plane.set(idx, p0 as u8)
    plane.set(idx + 1u, p1 as u8)
    plane.set(idx + 2u, p2 as u8)
    plane.set(idx + 3u, p3 as u8)
    plane.set(idx + stride, p2 as u8)
    plane.set(idx + stride + 1u, p3 as u8)
    plane.set(idx + stride + 2u, p4 as u8)
    plane.set(idx + stride + 3u, p5 as u8)
    plane.set(idx + 2u * stride, p4 as u8)
    plane.set(idx + 2u * stride + 1u, p5 as u8)
    plane.set(idx + 2u * stride + 2u, l3 as u8)
    plane.set(idx + 2u * stride + 3u, l3 as u8)
    plane.set(idx + 3u * stride, l3 as u8)
    plane.set(idx + 3u * stride + 1u, l3 as u8)
    plane.set(idx + 3u * stride + 2u, l3 as u8)
    plane.set(idx + 3u * stride + 3u, l3 as u8)
}

func vp8_pred_b4(plane : &mut vector<u8>, idx : size_t, stride : size_t, mode : i32) {
    if(mode == 0) {
        vp8_pred_dc(plane, idx, stride, 4u)
    } else if(mode == 1) {
        vp8_pred_tm(plane, idx, stride, 4u)
    } else if(mode == 2) {
        vp8_pred_ve4(plane, idx, stride)
    } else if(mode == 3) {
        vp8_pred_he4(plane, idx, stride)
    } else if(mode == 4) {
        vp8_pred_ld4(plane, idx, stride)
    } else if(mode == 5) {
        vp8_pred_rd4(plane, idx, stride)
    } else if(mode == 6) {
        vp8_pred_vr4(plane, idx, stride)
    } else if(mode == 7) {
        vp8_pred_vl4(plane, idx, stride)
    } else if(mode == 8) {
        vp8_pred_hd4(plane, idx, stride)
    } else {
        vp8_pred_hu4(plane, idx, stride)
    }
}

func vp8_fixup_left(plane : &mut vector<u8>, idx : size_t, stride : size_t,
                    width : size_t, row : size_t, mode : i32) {
    if(mode == 0 && row > 0u) {
        var i : size_t = 0u
        while(i < width) {
            plane.set(idx - 1u + i * stride, plane.at(idx - stride + i))
            i += 1u
        }
    } else {
        plane.set(idx - stride - 1u, 129u8)
        var i : size_t = 0u
        while(i < width) {
            plane.set(idx - 1u + i * stride, 129u8)
            i += 1u
        }
    }
}

func vp8_fixup_above(plane : &mut vector<u8>, idx : size_t, stride : size_t,
                     width : size_t, col : size_t, mode : i32) {
    var above = idx - stride
    if(mode == 0 && col > 0u) {
        var i : size_t = 0u
        while(i < width) {
            plane.set(above + i, plane.at(idx - 1u + i * stride))
            i += 1u
        }
    } else {
        var i : size_t = 0u
        while(i <= width) {
            plane.set(above - 1u + i, 127u8)
            i += 1u
        }
    }
    var k : size_t = 0u
    while(k < 4u) {
        plane.set(above + width + k, 127u8)
        k += 1u
    }
}

func vp8_fixup_dc_coeffs(ctx : &mut Vp8Dec, coff : size_t) {
    var yin : [16]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    var y2off = coff + 24u * 16u
    var i : size_t = 0u
    while(i < 16u) {
        yin[i] = ctx.coeffs.at(y2off + i)
        i += 1u
    }
    var y2 : [16]i32 = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    vp8_walsh(&yin, &mut y2)
    i = 0u
    while(i < 16u) {
        ctx.coeffs.set(coff + i * 16u, y2[i])
        i += 1u
    }
}

func vp8_predict_mb(ctx : &mut Vp8Dec, row : size_t, col : size_t,
                    ybase : size_t, ubase : size_t, vbase : size_t) {
    var pidx = (row + 1u) * ctx.bcols + (col + 1u)
    var coff = col * 400u
    var ym = ctx.mb_ymode.at(pidx) as i32
    var uvm = ctx.mb_uvmode.at(pidx) as i32
    if(ym == 4) {
        var k : size_t = 0u
        while(k < 4u) {
            var v = ctx.y.at(ybase - ctx.stride_y + 16u + k)
            ctx.y.set(ybase + 3u * ctx.stride_y + 16u + k, v)
            ctx.y.set(ybase + 7u * ctx.stride_y + 16u + k, v)
            ctx.y.set(ybase + 11u * ctx.stride_y + 16u + k, v)
            k += 1u
        }
        var b : size_t = 0u
        while(b < 16u) {
            var bbase = ybase + (b / 4u) * 4u * ctx.stride_y + (b % 4u) * 4u
            var bm = ctx.mb_bmodes.at(pidx * 16u + b) as i32
            vp8_pred_b4(&mut ctx.y, bbase, ctx.stride_y, bm)
            vp8_idct_add(&mut ctx.y, bbase, ctx.stride_y, &ctx.coeffs, coff + b * 16u)
            b += 1u
        }
    } else {
        if(ym == 0) {
            vp8_pred_dc(&mut ctx.y, ybase, ctx.stride_y, 16u)
        } else if(ym == 1) {
            vp8_pred_v(&mut ctx.y, ybase, ctx.stride_y, 16u)
        } else if(ym == 2) {
            vp8_pred_h(&mut ctx.y, ybase, ctx.stride_y, 16u)
        } else {
            vp8_pred_tm(&mut ctx.y, ybase, ctx.stride_y, 16u)
        }
        vp8_fixup_dc_coeffs(ctx, coff)
        var i : size_t = 0u
        while(i < 16u) {
            var bbase = ybase + (i / 4u) * 4u * ctx.stride_y + (i % 4u) * 4u
            vp8_idct_add(&mut ctx.y, bbase, ctx.stride_y, &ctx.coeffs, coff + i * 16u)
            i += 1u
        }
    }
    if(uvm == 0) {
        vp8_pred_dc(&mut ctx.u, ubase, ctx.stride_uv, 8u)
        vp8_pred_dc(&mut ctx.v, vbase, ctx.stride_uv, 8u)
    } else if(uvm == 1) {
        vp8_pred_v(&mut ctx.u, ubase, ctx.stride_uv, 8u)
        vp8_pred_v(&mut ctx.v, vbase, ctx.stride_uv, 8u)
    } else if(uvm == 2) {
        vp8_pred_h(&mut ctx.u, ubase, ctx.stride_uv, 8u)
        vp8_pred_h(&mut ctx.v, vbase, ctx.stride_uv, 8u)
    } else {
        vp8_pred_tm(&mut ctx.u, ubase, ctx.stride_uv, 8u)
        vp8_pred_tm(&mut ctx.v, vbase, ctx.stride_uv, 8u)
    }
    var q : size_t = 0u
    while(q < 4u) {
        var br = q / 2u
        var bc = q % 2u
        var ub = ubase + br * 4u * ctx.stride_uv + bc * 4u
        var vb = vbase + br * 4u * ctx.stride_uv + bc * 4u
        vp8_idct_add(&mut ctx.u, ub, ctx.stride_uv, &ctx.coeffs, coff + (16u + q) * 16u)
        vp8_idct_add(&mut ctx.v, vb, ctx.stride_uv, &ctx.coeffs, coff + (20u + q) * 16u)
        q += 1u
    }
}

func vp8_predict_row(ctx : &mut Vp8Dec, row : size_t) {
    var col : size_t = 0u
    if(ctx.mb_cols > 0u) {
        var p0 = (row + 1u) * ctx.bcols + 1u
        var yb0 = ctx.off_y + row * 16u * ctx.stride_y
        var ub0 = ctx.off_uv + row * 8u * ctx.stride_uv
        vp8_fixup_left(&mut ctx.y, yb0, ctx.stride_y, 16u, row,
                       ctx.mb_ymode.at(p0) as i32)
        vp8_fixup_left(&mut ctx.u, ub0, ctx.stride_uv, 8u, row,
                       ctx.mb_uvmode.at(p0) as i32)
        vp8_fixup_left(&mut ctx.v, ub0, ctx.stride_uv, 8u, row,
                       ctx.mb_uvmode.at(p0) as i32)
        if(row == 0u) {
            ctx.y.set(yb0 - ctx.stride_y - 1u, 127u8)
        }
    }
    while(col < ctx.mb_cols) {
        var pidx = (row + 1u) * ctx.bcols + (col + 1u)
        var ybase = ctx.off_y + row * 16u * ctx.stride_y + col * 16u
        var ubase = ctx.off_uv + row * 8u * ctx.stride_uv + col * 8u
        var vbase = ubase
        if(row == 0u) {
            vp8_fixup_above(&mut ctx.y, ybase, ctx.stride_y, 16u, col,
                            ctx.mb_ymode.at(pidx) as i32)
            vp8_fixup_above(&mut ctx.u, ubase, ctx.stride_uv, 8u, col,
                            ctx.mb_uvmode.at(pidx) as i32)
            vp8_fixup_above(&mut ctx.v, vbase, ctx.stride_uv, 8u, col,
                            ctx.mb_uvmode.at(pidx) as i32)
        }
        vp8_predict_mb(ctx, row, col, ybase, ubase, vbase)
        col += 1u
    }
    if(col == ctx.mb_cols && ctx.mb_cols > 0u) {
        var ext = ctx.off_y + (row * 16u + 15u) * ctx.stride_y + ctx.mb_cols * 16u
        var val = ctx.y.at(ext - 1u)
        var k : size_t = 0u
        while(k < 4u) {
            ctx.y.set(ext + k, val)
            k += 1u
        }
    }
}

// ---------------- loop filter ----------------

func vp8_sat_i8(x : i32) : i32 {
    if(x < -128) { return -128 }
    if(x > 127) { return 127 }
    return x
}

func vp8_sat_u8(x : i32) : i32 {
    if(x < 0) { return 0 }
    if(x > 255) { return 255 }
    return x
}

func vp8_iabs(x : i32) : i32 {
    if(x < 0) { return -x }
    return x
}

func vp8_high_edge_variance(plane : &vector<u8>, idx : size_t, step : size_t,
                            hev : i32) : bool {
    var p1 = plane.at(idx - 2u * step) as i32
    var p0 = plane.at(idx - step) as i32
    var q0 = plane.at(idx) as i32
    var q1 = plane.at(idx + step) as i32
    if(vp8_iabs(p1 - p0) > hev) { return true }
    if(vp8_iabs(q1 - q0) > hev) { return true }
    return false
}

func vp8_simple_threshold(plane : &vector<u8>, idx : size_t, step : size_t,
                          limit : i32) : bool {
    var p1 = plane.at(idx - 2u * step) as i32
    var p0 = plane.at(idx - step) as i32
    var q0 = plane.at(idx) as i32
    var q1 = plane.at(idx + step) as i32
    var val = vp8_iabs(p0 - q0) * 2 + (vp8_iabs(p1 - q1) >> 1)
    return val <= limit
}

func vp8_normal_threshold(plane : &vector<u8>, idx : size_t, step : size_t,
                          edge_limit : i32, interior_limit : i32) : bool {
    if(!vp8_simple_threshold(plane, idx, step, 2 * edge_limit + interior_limit)) {
        return false
    }
    var p3 = plane.at(idx - 4u * step) as i32
    var p2 = plane.at(idx - 3u * step) as i32
    var p1 = plane.at(idx - 2u * step) as i32
    var p0 = plane.at(idx - step) as i32
    var q0 = plane.at(idx) as i32
    var q1 = plane.at(idx + step) as i32
    var q2 = plane.at(idx + 2u * step) as i32
    var q3 = plane.at(idx + 3u * step) as i32
    if(vp8_iabs(p3 - p2) > interior_limit) { return false }
    if(vp8_iabs(p2 - p1) > interior_limit) { return false }
    if(vp8_iabs(p1 - p0) > interior_limit) { return false }
    if(vp8_iabs(q3 - q2) > interior_limit) { return false }
    if(vp8_iabs(q2 - q1) > interior_limit) { return false }
    if(vp8_iabs(q1 - q0) > interior_limit) { return false }
    return true
}

func vp8_filter_common(plane : &mut vector<u8>, idx : size_t, step : size_t,
                       outer : bool) {
    var p1 = plane.at(idx - 2u * step) as i32
    var p0 = plane.at(idx - step) as i32
    var q0 = plane.at(idx) as i32
    var q1 = plane.at(idx + step) as i32
    var a = 3 * (q0 - p0)
    if(outer) {
        a += vp8_sat_i8(p1 - q1)
    }
    a = vp8_sat_i8(a)
    var t1 = a + 4
    if(t1 > 127) { t1 = 127 }
    var f1 = t1 >> 3
    var t2 = a + 3
    if(t2 > 127) { t2 = 127 }
    var f2 = t2 >> 3
    p0 = vp8_sat_u8(p0 + f2)
    q0 = vp8_sat_u8(q0 - f1)
    plane.set(idx - step, p0 as u8)
    plane.set(idx, q0 as u8)
    if(!outer) {
        var aa = (f1 + 1) >> 1
        p1 = vp8_sat_u8(p1 + aa)
        q1 = vp8_sat_u8(q1 - aa)
        plane.set(idx - 2u * step, p1 as u8)
        plane.set(idx + step, q1 as u8)
    }
}

func vp8_filter_mb_edge(plane : &mut vector<u8>, idx : size_t, step : size_t) {
    var p2 = plane.at(idx - 3u * step) as i32
    var p1 = plane.at(idx - 2u * step) as i32
    var p0 = plane.at(idx - step) as i32
    var q0 = plane.at(idx) as i32
    var q1 = plane.at(idx + step) as i32
    var q2 = plane.at(idx + 2u * step) as i32
    var w = vp8_sat_i8(vp8_sat_i8(p1 - q1) + 3 * (q0 - p0))
    var a = (27 * w + 63) >> 7
    p0 = vp8_sat_u8(p0 + a)
    q0 = vp8_sat_u8(q0 - a)
    a = (18 * w + 63) >> 7
    p1 = vp8_sat_u8(p1 + a)
    q1 = vp8_sat_u8(q1 - a)
    a = (9 * w + 63) >> 7
    p2 = vp8_sat_u8(p2 + a)
    q2 = vp8_sat_u8(q2 - a)
    plane.set(idx - 3u * step, p2 as u8)
    plane.set(idx - 2u * step, p1 as u8)
    plane.set(idx - step, p0 as u8)
    plane.set(idx, q0 as u8)
    plane.set(idx + step, q1 as u8)
    plane.set(idx + 2u * step, q2 as u8)
}

func vp8_filter_mb_v_edge(plane : &mut vector<u8>, start : size_t, row_stride : size_t,
                          edge_limit : i32, interior_limit : i32, hev : i32,
                          size : size_t) {
    var n = 8u * size
    var i : size_t = 0u
    while(i < n) {
        var idx = start + i * row_stride
        if(vp8_normal_threshold(plane, idx, 1u, edge_limit, interior_limit)) {
            if(vp8_high_edge_variance(plane, idx, 1u, hev)) {
                vp8_filter_common(plane, idx, 1u, true)
            } else {
                vp8_filter_mb_edge(plane, idx, 1u)
            }
        }
        i += 1u
    }
}

func vp8_filter_subblock_v_edge(plane : &mut vector<u8>, start : size_t,
                                row_stride : size_t, edge_limit : i32,
                                interior_limit : i32, hev : i32, size : size_t) {
    var n = 8u * size
    var i : size_t = 0u
    while(i < n) {
        var idx = start + i * row_stride
        if(vp8_normal_threshold(plane, idx, 1u, edge_limit, interior_limit)) {
            var outer = vp8_high_edge_variance(plane, idx, 1u, hev)
            vp8_filter_common(plane, idx, 1u, outer)
        }
        i += 1u
    }
}

func vp8_filter_mb_h_edge(plane : &mut vector<u8>, start : size_t, row_stride : size_t,
                          edge_limit : i32, interior_limit : i32, hev : i32,
                          size : size_t) {
    var n = 8u * size
    var i : size_t = 0u
    while(i < n) {
        var idx = start + i
        if(vp8_normal_threshold(plane, idx, row_stride, edge_limit, interior_limit)) {
            if(vp8_high_edge_variance(plane, idx, row_stride, hev)) {
                vp8_filter_common(plane, idx, row_stride, true)
            } else {
                vp8_filter_mb_edge(plane, idx, row_stride)
            }
        }
        i += 1u
    }
}

func vp8_filter_subblock_h_edge(plane : &mut vector<u8>, start : size_t,
                                row_stride : size_t, edge_limit : i32,
                                interior_limit : i32, hev : i32, size : size_t) {
    var n = 8u * size
    var i : size_t = 0u
    while(i < n) {
        var idx = start + i
        if(vp8_normal_threshold(plane, idx, row_stride, edge_limit, interior_limit)) {
            var outer = vp8_high_edge_variance(plane, idx, row_stride, hev)
            vp8_filter_common(plane, idx, row_stride, outer)
        }
        i += 1u
    }
}

func vp8_filter_v_simple(plane : &mut vector<u8>, start : size_t, row_stride : size_t,
                         limit : i32) {
    var i : size_t = 0u
    while(i < 16u) {
        var idx = start + i * row_stride
        if(vp8_simple_threshold(plane, idx, 1u, limit)) {
            vp8_filter_common(plane, idx, 1u, true)
        }
        i += 1u
    }
}

func vp8_filter_h_simple(plane : &mut vector<u8>, start : size_t, row_stride : size_t,
                         limit : i32) {
    var i : size_t = 0u
    while(i < 16u) {
        var idx = start + i
        if(vp8_simple_threshold(plane, idx, row_stride, limit)) {
            vp8_filter_common(plane, idx, row_stride, true)
        }
        i += 1u
    }
}

func vp8_filter_params(ctx : &Vp8Dec, row : size_t, col : size_t,
                       edge_out : &mut [1]i32, interior_out : &mut [1]i32,
                       hev_out : &mut [1]i32) {
    var pidx = (row + 1u) * ctx.bcols + (col + 1u)
    var fl = ctx.lf_level
    if(ctx.seg_enabled) {
        var sid = ctx.mb_seg.at(pidx) as size_t
        if(!ctx.seg_abs) {
            fl += ctx.seg_lf_level[sid]
        } else {
            fl = ctx.seg_lf_level[sid]
        }
    }
    if(fl > 63) { fl = 63 }
    if(fl < 0) { fl = 0 }
    if(ctx.lf_delta_enabled) {
        fl += ctx.lf_ref_delta[0]
        if((ctx.mb_ymode.at(pidx) as i32) == 4) {
            fl += ctx.lf_mode_delta[0]
        }
    }
    if(fl > 63) { fl = 63 }
    if(fl < 0) { fl = 0 }
    var il = fl
    if(ctx.lf_sharpness != 0) {
        if(ctx.lf_sharpness > 4) { il = il >> 2 } else { il = il >> 1 }
        var lim = 9 - ctx.lf_sharpness
        if(il > lim) { il = lim }
    }
    if(il < 1) { il = 1 }
    var hev = 0
    if(fl >= 15) { hev = 1 }
    if(fl >= 40) { hev += 1 }
    edge_out[0] = fl
    interior_out[0] = il
    hev_out[0] = hev
}

func vp8_filter_row(ctx : &mut Vp8Dec, row : size_t) {
    var col : size_t = 0u
    while(col < ctx.mb_cols) {
        var eo : [1]i32 = [0]
        var io : [1]i32 = [0]
        var ho : [1]i32 = [0]
        vp8_filter_params(ctx, row, col, &mut eo, &mut io, &mut ho)
        var edge_limit = eo[0]
        var interior_limit = io[0]
        var hev = ho[0]
        var pidx = (row + 1u) * ctx.bcols + (col + 1u)
        var ybase = ctx.off_y + row * 16u * ctx.stride_y + col * 16u
        if(edge_limit != 0) {
            if(ctx.lf_use_simple) {
                var filter_sub = (ctx.mb_eob.at(pidx) != 0u8) || ((ctx.mb_ymode.at(pidx) as i32) == 4)
                var mb_limit = (edge_limit + 2) * 2 + interior_limit
                var b_limit = edge_limit * 2 + interior_limit
                if(col > 0u) {
                    vp8_filter_v_simple(&mut ctx.y, ybase, ctx.stride_y, mb_limit)
                }
                if(filter_sub) {
                    vp8_filter_v_simple(&mut ctx.y, ybase + 4u, ctx.stride_y, b_limit)
                    vp8_filter_v_simple(&mut ctx.y, ybase + 8u, ctx.stride_y, b_limit)
                    vp8_filter_v_simple(&mut ctx.y, ybase + 12u, ctx.stride_y, b_limit)
                }
                if(row > 0u) {
                    vp8_filter_h_simple(&mut ctx.y, ybase, ctx.stride_y, mb_limit)
                }
                if(filter_sub) {
                    vp8_filter_h_simple(&mut ctx.y, ybase + 4u * ctx.stride_y, ctx.stride_y, b_limit)
                    vp8_filter_h_simple(&mut ctx.y, ybase + 8u * ctx.stride_y, ctx.stride_y, b_limit)
                    vp8_filter_h_simple(&mut ctx.y, ybase + 12u * ctx.stride_y, ctx.stride_y, b_limit)
                }
            } else {
                var ubase = ctx.off_uv + row * 8u * ctx.stride_uv + col * 8u
                var vbase = ubase
                if(col > 0u) {
                    vp8_filter_mb_v_edge(&mut ctx.y, ybase, ctx.stride_y, edge_limit + 2, interior_limit, hev, 2u)
                    vp8_filter_mb_v_edge(&mut ctx.u, ubase, ctx.stride_uv, edge_limit + 2, interior_limit, hev, 1u)
                    vp8_filter_mb_v_edge(&mut ctx.v, vbase, ctx.stride_uv, edge_limit + 2, interior_limit, hev, 1u)
                }
                var filter_sub = (ctx.mb_eob.at(pidx) != 0u8) || ((ctx.mb_ymode.at(pidx) as i32) == 4)
                if(filter_sub) {
                    vp8_filter_subblock_v_edge(&mut ctx.y, ybase + 4u, ctx.stride_y, edge_limit, interior_limit, hev, 2u)
                    vp8_filter_subblock_v_edge(&mut ctx.y, ybase + 8u, ctx.stride_y, edge_limit, interior_limit, hev, 2u)
                    vp8_filter_subblock_v_edge(&mut ctx.y, ybase + 12u, ctx.stride_y, edge_limit, interior_limit, hev, 2u)
                    vp8_filter_subblock_v_edge(&mut ctx.u, ubase + 4u, ctx.stride_uv, edge_limit, interior_limit, hev, 1u)
                    vp8_filter_subblock_v_edge(&mut ctx.v, vbase + 4u, ctx.stride_uv, edge_limit, interior_limit, hev, 1u)
                }
                if(row > 0u) {
                    vp8_filter_mb_h_edge(&mut ctx.y, ybase, ctx.stride_y, edge_limit + 2, interior_limit, hev, 2u)
                    vp8_filter_mb_h_edge(&mut ctx.u, ubase, ctx.stride_uv, edge_limit + 2, interior_limit, hev, 1u)
                    vp8_filter_mb_h_edge(&mut ctx.v, vbase, ctx.stride_uv, edge_limit + 2, interior_limit, hev, 1u)
                }
                if(filter_sub) {
                    vp8_filter_subblock_h_edge(&mut ctx.y, ybase + 4u * ctx.stride_y, ctx.stride_y, edge_limit, interior_limit, hev, 2u)
                    vp8_filter_subblock_h_edge(&mut ctx.y, ybase + 8u * ctx.stride_y, ctx.stride_y, edge_limit, interior_limit, hev, 2u)
                    vp8_filter_subblock_h_edge(&mut ctx.y, ybase + 12u * ctx.stride_y, ctx.stride_y, edge_limit, interior_limit, hev, 2u)
                    vp8_filter_subblock_h_edge(&mut ctx.u, ubase + 4u * ctx.stride_uv, ctx.stride_uv, edge_limit, interior_limit, hev, 1u)
                    vp8_filter_subblock_h_edge(&mut ctx.v, vbase + 4u * ctx.stride_uv, ctx.stride_uv, edge_limit, interior_limit, hev, 1u)
                }
            }
        }
        col += 1u
    }
}

// ---------------- YUV to RGB (libwebp fancy upsampling) ----------------

func vp8_clip8(v : i32) : i32 {
    var x = v >> 6
    if(x < 0) { return 0 }
    if(x > 255) { return 255 }
    return x
}

func vp8_yuv_pixel(rgb : &mut vector<u8>, out_off : size_t, y : i32, u : i32, v : i32) {
    var mhy = (y * 19077) >> 8
    var r = vp8_clip8(mhy + ((v * 26149) >> 8) - 14234)
    var g = vp8_clip8(mhy - ((u * 6419) >> 8) - ((v * 13320) >> 8) + 8708)
    var b = vp8_clip8(mhy + ((u * 33050) >> 8) - 17685)
    rgb.set(out_off, r as u8)
    rgb.set(out_off + 1u, g as u8)
    rgb.set(out_off + 2u, b as u8)
}

func vp8_upsample_line_pair(ctx : &Vp8Dec, ytop : size_t, ybot : size_t,
                            ct : size_t, cb : size_t, has_bot : bool,
                            rgb : &mut vector<u8>) {
    var len = ctx.width as size_t
    if(len == 0u) { return }
    var uv_row_t = ctx.off_uv + ct * ctx.stride_uv
    var uv_row_b = ctx.off_uv + cb * ctx.stride_uv
    var top_rgb = ytop * len * 3u
    var bot_rgb = ybot * len * 3u
    var last_pair = (len - 1u) >> 1u
    var tl_u = ctx.u.at(uv_row_t) as i32
    var tl_v = ctx.v.at(uv_row_t) as i32
    var l_u = ctx.u.at(uv_row_b) as i32
    var l_v = ctx.v.at(uv_row_b) as i32
    var u0 = (3 * tl_u + l_u + 2) >> 2
    var v0 = (3 * tl_v + l_v + 2) >> 2
    var y0 = ctx.y.at(ctx.off_y + ytop * ctx.stride_y) as i32
    vp8_yuv_pixel(rgb, top_rgb, y0, u0, v0)
    if(has_bot) {
        var u0b = (3 * l_u + tl_u + 2) >> 2
        var v0b = (3 * l_v + tl_v + 2) >> 2
        var yb0 = ctx.y.at(ctx.off_y + ybot * ctx.stride_y) as i32
        vp8_yuv_pixel(rgb, bot_rgb, yb0, u0b, v0b)
    }
    var x : size_t = 1u
    while(x <= last_pair) {
        var t_u = ctx.u.at(uv_row_t + x) as i32
        var t_v = ctx.v.at(uv_row_t + x) as i32
        var c_u = ctx.u.at(uv_row_b + x) as i32
        var c_v = ctx.v.at(uv_row_b + x) as i32
        var avg_u = tl_u + t_u + l_u + c_u + 8
        var avg_v = tl_v + t_v + l_v + c_v + 8
        var d12_u = (avg_u + 2 * (t_u + l_u)) >> 3
        var d12_v = (avg_v + 2 * (t_v + l_v)) >> 3
        var d03_u = (avg_u + 2 * (tl_u + c_u)) >> 3
        var d03_v = (avg_v + 2 * (tl_v + c_v)) >> 3
        var u_tl = (d12_u + tl_u) >> 1
        var v_tl = (d12_v + tl_v) >> 1
        var u_tr = (d03_u + t_u) >> 1
        var v_tr = (d03_v + t_v) >> 1
        var yo = ctx.off_y + ytop * ctx.stride_y
        var y_tl = ctx.y.at(yo + 2u * x - 1u) as i32
        var y_tr = ctx.y.at(yo + 2u * x) as i32
        vp8_yuv_pixel(rgb, top_rgb + (2u * x - 1u) * 3u, y_tl, u_tl, v_tl)
        vp8_yuv_pixel(rgb, top_rgb + (2u * x) * 3u, y_tr, u_tr, v_tr)
        if(has_bot) {
            var u_bl = (d03_u + l_u) >> 1
            var v_bl = (d03_v + l_v) >> 1
            var u_br = (d12_u + c_u) >> 1
            var v_br = (d12_v + c_v) >> 1
            var ybo = ctx.off_y + ybot * ctx.stride_y
            var y_bl = ctx.y.at(ybo + 2u * x - 1u) as i32
            var y_br = ctx.y.at(ybo + 2u * x) as i32
            vp8_yuv_pixel(rgb, bot_rgb + (2u * x - 1u) * 3u, y_bl, u_bl, v_bl)
            vp8_yuv_pixel(rgb, bot_rgb + (2u * x) * 3u, y_br, u_br, v_br)
        }
        tl_u = t_u
        tl_v = t_v
        l_u = c_u
        l_v = c_v
        x += 1u
    }
    if((len & 1u) == 0u) {
        var u_t = (3 * tl_u + l_u + 2) >> 2
        var v_t = (3 * tl_v + l_v + 2) >> 2
        var yo2 = ctx.off_y + ytop * ctx.stride_y
        var yl = ctx.y.at(yo2 + len - 1u) as i32
        vp8_yuv_pixel(rgb, top_rgb + (len - 1u) * 3u, yl, u_t, v_t)
        if(has_bot) {
            var u_b = (3 * l_u + tl_u + 2) >> 2
            var v_b = (3 * l_v + tl_v + 2) >> 2
            var ybo2 = ctx.off_y + ybot * ctx.stride_y
            var ylb = ctx.y.at(ybo2 + len - 1u) as i32
            vp8_yuv_pixel(rgb, bot_rgb + (len - 1u) * 3u, ylb, u_b, v_b)
        }
    }
}

func vp8_convert_rgb(ctx : &Vp8Dec, img : &mut Vp8Image) {
    var w = ctx.width as size_t
    var h = ctx.height as size_t
    img.width = ctx.width
    img.height = ctx.height
    img.channels = 3
    img.pixels.clear()
    img.pixels.resize(w * h * 3u)
    if(w == 0u || h == 0u) { return }
    var ch = (h + 1u) / 2u
    vp8_upsample_line_pair(ctx, 0u, 0u, 0u, 0u, false, &mut img.pixels)
    var k : size_t = 1u
    while(k < ch) {
        var ytop = 2u * k - 1u
        var ybot = 2u * k
        if(ybot < h) {
            vp8_upsample_line_pair(ctx, ytop, ybot, k - 1u, k, true, &mut img.pixels)
        } else {
            vp8_upsample_line_pair(ctx, ytop, 0u, k - 1u, k, false, &mut img.pixels)
        }
        k += 1u
    }
    if((h & 1u) == 0u) {
        vp8_upsample_line_pair(ctx, h - 1u, 0u, ch - 1u, ch - 1u, false, &mut img.pixels)
    }
}

// ---------------- header / top-level decode ----------------

func vp8_decode(data : &vector<u8>, img : &mut Vp8Image) : bool {
    if(data.size() < 30u) { return false }
    if(data.at(0u) != 82u8 || data.at(1u) != 73u8 || data.at(2u) != 70u8 || data.at(3u) != 70u8) {
        return false
    }
    if(data.at(8u) != 87u8 || data.at(9u) != 69u8 || data.at(10u) != 66u8 || data.at(11u) != 80u8) {
        return false
    }
    var pos : size_t = 12u
    var base : size_t = 0u
    var fsz : size_t = 0u
    var found = false
    while(pos + 8u <= data.size() && !found) {
        var t0 = data.at(pos)
        var t1 = data.at(pos + 1u)
        var t2 = data.at(pos + 2u)
        var t3 = data.at(pos + 3u)
        var csz : size_t = (data.at(pos + 4u) as size_t) |
                           ((data.at(pos + 5u) as size_t) << 8u) |
                           ((data.at(pos + 6u) as size_t) << 16u) |
                           ((data.at(pos + 7u) as size_t) << 24u)
        if(pos + 8u + csz > data.size()) { return false }
        if(t0 == 86u8 && t1 == 80u8 && t2 == 56u8 && t3 == 32u8) {
            base = pos + 8u
            fsz = csz
            found = true
        } else if(t0 == 65u8 && t1 == 76u8 && t2 == 80u8 && t3 == 72u8) {
            return false
        } else {
            pos += 8u + csz + (csz & 1u)
        }
    }
    if(!found || fsz < 10u) { return false }
    var raw24 : u32 = (data.at(base) as u32) |
                      ((data.at(base + 1u) as u32) << 8u32) |
                      ((data.at(base + 2u) as u32) << 16u32)
    var keyframe = ((raw24 & 1u32) == 0u32)
    if(!keyframe) { return false }
    if(((raw24 >> 3u32) & 1u32) != 0u32) { return false }
    var part0_sz = ((raw24 >> 5u32) & 0x7FFFFu32) as size_t
    if(fsz <= part0_sz + 10u) { return false }
    if(data.at(base + 3u) != 0x9Du8 || data.at(base + 4u) != 0x01u8 ||
       data.at(base + 5u) != 0x2Au8) {
        return false
    }
    var wraw : u32 = ((data.at(base + 6u) as u32) |
                      ((data.at(base + 7u) as u32) << 8u32)) & 0x3FFFu32
    var hraw : u32 = ((data.at(base + 8u) as u32) |
                      ((data.at(base + 9u) as u32) << 8u32)) & 0x3FFFu32
    var width = wraw as int
    var height = hraw as int
    if(width <= 0 || height <= 0) { return false }
    if(width > 16384 || height > 16384) { return false }

    var hb = vp8_bool_new()
    vp8_bool_init(&mut hb, data, base + 10u, base + 10u + part0_sz)
    if(vp8_bool_get_uint(&mut hb, data, 2) != 0u32) { return false }

    var mb_cols = ((width + 15) / 16) as size_t
    var mb_rows = ((height + 15) / 16) as size_t
    if(mb_cols == 0u || mb_rows == 0u) { return false }
    if(mb_cols > 512u || mb_rows > 512u) { return false }

    var seg_enabled = vp8_bool_get_bit(&mut hb, data) != 0
    var seg_update_map = false
    var seg_update_data = false
    var seg_abs = false
    var seg_tree_probs : [3]i32 = [255, 255, 255]
    var seg_quant_idx : [4]i32 = [0, 0, 0, 0]
    var seg_lf_level : [4]i32 = [0, 0, 0, 0]
    if(seg_enabled) {
        seg_update_map = vp8_bool_get_bit(&mut hb, data) != 0
        seg_update_data = vp8_bool_get_bit(&mut hb, data) != 0
        if(seg_update_data) {
            seg_abs = vp8_bool_get_bit(&mut hb, data) != 0
            var si : size_t = 0u
            while(si < 4u) {
                seg_quant_idx[si] = vp8_bool_maybe_int(&mut hb, data, 7)
                si += 1u
            }
            si = 0u
            while(si < 4u) {
                seg_lf_level[si] = vp8_bool_maybe_int(&mut hb, data, 6)
                si += 1u
            }
        }
        if(seg_update_map) {
            var ti : size_t = 0u
            while(ti < 3u) {
                if(vp8_bool_get_bit(&mut hb, data) != 0) {
                    seg_tree_probs[ti] = vp8_bool_get_uint(&mut hb, data, 8) as i32
                } else {
                    seg_tree_probs[ti] = 255
                }
                ti += 1u
            }
        }
    }

    var lf_use_simple = vp8_bool_get_bit(&mut hb, data) != 0
    var lf_level = vp8_bool_get_uint(&mut hb, data, 6) as i32
    var lf_sharpness = vp8_bool_get_uint(&mut hb, data, 3) as i32
    var lf_delta_enabled = vp8_bool_get_bit(&mut hb, data) != 0
    var lf_ref_delta : [4]i32 = [0, 0, 0, 0]
    var lf_mode_delta : [4]i32 = [0, 0, 0, 0]
    if(lf_delta_enabled && vp8_bool_get_bit(&mut hb, data) != 0) {
        var di : size_t = 0u
        while(di < 4u) {
            lf_ref_delta[di] = vp8_bool_maybe_int(&mut hb, data, 6)
            di += 1u
        }
        di = 0u
        while(di < 4u) {
            lf_mode_delta[di] = vp8_bool_maybe_int(&mut hb, data, 6)
            di += 1u
        }
    }

    var partitions = (1u32 << vp8_bool_get_uint(&mut hb, data, 2)) as size_t
    var reg_start = base + 10u + part0_sz
    var reg_len = base + fsz - reg_start
    var size_table = 3u * (partitions - 1u)
    if(reg_len < size_table) { return false }
    var total_payload = reg_len - size_table
    var part_pos = vector<size_t>()
    var part_end = vector<size_t>()
    var part_range = vector<u32>()
    var part_value = vector<u32>()
    var part_bit_count = vector<i32>()
    var pi : size_t = 0u
    var pcur = reg_start + size_table
    while(pi < partitions) {
        var psz : size_t = 0u
        if(pi + 1u < partitions) {
            var sp = reg_start + pi * 3u
            psz = (data.at(sp) as size_t) |
                  ((data.at(sp + 1u) as size_t) << 8u) |
                  ((data.at(sp + 2u) as size_t) << 16u)
        } else {
            psz = total_payload
            var used : size_t = 0u
            var qj : size_t = 0u
            while(qj + 1u < partitions) {
                var sp2 = reg_start + qj * 3u
                used += (data.at(sp2) as size_t) |
                        ((data.at(sp2 + 1u) as size_t) << 8u) |
                        ((data.at(sp2 + 2u) as size_t) << 16u)
                qj += 1u
            }
            if(used > total_payload) { return false }
            psz = total_payload - used
        }
        if(psz > reg_len) { return false }
        var val0 : u32 = 0u32
        if(psz >= 2u) {
            val0 = ((data.at(pcur) as u32) << 8u32) | (data.at(pcur + 1u) as u32)
        }
        var pnext = pcur + psz
        if(psz >= 2u) { pnext = pcur + 2u }
        part_pos.push(pnext)
        part_end.push(pcur + psz)
        part_range.push(255u32)
        part_value.push(val0)
        part_bit_count.push(0)
        pcur += psz
        pi += 1u
    }
    if(pcur != base + fsz) { return false }

    var q_index = vp8_bool_get_uint(&mut hb, data, 7) as i32
    var y1_dc_delta = vp8_bool_maybe_int(&mut hb, data, 4)
    var y2_dc_delta = vp8_bool_maybe_int(&mut hb, data, 4)
    var y2_ac_delta = vp8_bool_maybe_int(&mut hb, data, 4)
    var uv_dc_delta = vp8_bool_maybe_int(&mut hb, data, 4)
    var uv_ac_delta = vp8_bool_maybe_int(&mut hb, data, 4)
    var refresh_entropy = vp8_bool_get_bit(&mut hb, data) != 0

    var coeff_probs = vector<i32>()
    coeff_probs.resize(1056u)
    var cp : size_t = 0u
    while(cp < 1056u) {
        coeff_probs.set(cp, VP8_DEFAULT_COEFF_PROBS[cp])
        cp += 1u
    }
    cp = 0u
    while(cp < 1056u) {
        if(vp8_bool_get(&mut hb, data, VP8_COEFF_UPDATE_PROBS[cp]) != 0) {
            coeff_probs.set(cp, vp8_bool_get_uint(&mut hb, data, 8) as i32)
        }
        cp += 1u
    }
    var skip_enabled = vp8_bool_get_bit(&mut hb, data) != 0
    var skip_prob : i32 = 0
    if(skip_enabled) {
        skip_prob = vp8_bool_get_uint(&mut hb, data, 8) as i32
    }

    var dq : [24]i32 = [
        0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0
    ]
    var ds : size_t = 0u
    while(ds < 4u) {
        if(seg_enabled || ds == 0u) {
            var q = q_index
            if(seg_enabled) {
                if(!seg_abs) {
                    q = q + seg_quant_idx[ds]
                } else {
                    q = seg_quant_idx[ds]
                }
            }
            var db = ds * 6u
            var qy1dc = q + y1_dc_delta
            if(qy1dc < 0) { qy1dc = 0 }
            if(qy1dc > 127) { qy1dc = 127 }
            var qac = q
            if(qac < 0) { qac = 0 }
            if(qac > 127) { qac = 127 }
            var quvdc = q + uv_dc_delta
            if(quvdc < 0) { quvdc = 0 }
            if(quvdc > 127) { quvdc = 127 }
            var quvac = q + uv_ac_delta
            if(quvac < 0) { quvac = 0 }
            if(quvac > 127) { quvac = 127 }
            var qy2dc = q + y2_dc_delta
            if(qy2dc < 0) { qy2dc = 0 }
            if(qy2dc > 127) { qy2dc = 127 }
            var qy2ac = q + y2_ac_delta
            if(qy2ac < 0) { qy2ac = 0 }
            if(qy2ac > 127) { qy2ac = 127 }
            dq[db] = VP8_DC_Q[qy1dc as size_t]
            dq[db + 1u] = VP8_AC_Q[qac as size_t]
            var uvdcf = VP8_DC_Q[quvdc as size_t]
            if(uvdcf > 132) { uvdcf = 132 }
            dq[db + 2u] = uvdcf
            dq[db + 3u] = VP8_AC_Q[quvac as size_t]
            dq[db + 4u] = VP8_DC_Q[qy2dc as size_t] * 2
            var y2acf = VP8_AC_Q[qy2ac as size_t] * 155 / 100
            if(y2acf < 8) { y2acf = 8 }
            dq[db + 5u] = y2acf
        }
        ds += 1u
    }

    var stride_y = mb_cols * 16u + 32u
    var stride_uv = mb_cols * 8u + 32u
    var off_y = 16u * stride_y + 16u
    var off_uv = 16u * stride_uv + 16u
    var bcols = mb_cols + 1u
    var cells = (mb_rows + 1u) * bcols
    var yplane = vector<u8>()
    yplane.resize(stride_y * (mb_rows * 16u + 32u))
    var uplane = vector<u8>()
    uplane.resize(stride_uv * (mb_rows * 8u + 32u))
    var vplane = vector<u8>()
    vplane.resize(stride_uv * (mb_rows * 8u + 32u))
    var mb_ymode = vector<u8>()
    mb_ymode.resize(cells)
    var mb_uvmode = vector<u8>()
    mb_uvmode.resize(cells)
    var mb_bmodes = vector<u8>()
    mb_bmodes.resize(cells * 16u)
    var mb_skip = vector<u8>()
    mb_skip.resize(cells)
    var mb_seg = vector<u8>()
    mb_seg.resize(cells)
    var mb_eob = vector<u8>()
    mb_eob.resize(cells)
    var coeffs = vector<i32>()
    coeffs.resize(mb_cols * 400u)
    var above_ctx = vector<i32>()
    above_ctx.resize(mb_cols * 9u)

    var dec = Vp8Dec {
        width : width, height : height,
        mb_cols : mb_cols, mb_rows : mb_rows, bcols : bcols,
        stride_y : stride_y, stride_uv : stride_uv,
        off_y : off_y, off_uv : off_uv,
        y : yplane, u : uplane, v : vplane,
        mb_ymode : mb_ymode, mb_uvmode : mb_uvmode, mb_bmodes : mb_bmodes,
        mb_skip : mb_skip, mb_seg : mb_seg, mb_eob : mb_eob,
        coeffs : coeffs, coeff_probs : coeff_probs,
        part_pos : part_pos, part_end : part_end,
        part_range : part_range, part_value : part_value,
        part_bit_count : part_bit_count, partitions : partitions,
        seg_enabled : seg_enabled, seg_update_map : seg_update_map,
        seg_abs : seg_abs, seg_tree_probs : seg_tree_probs,
        seg_quant_idx : seg_quant_idx, seg_lf_level : seg_lf_level,
        lf_use_simple : lf_use_simple, lf_level : lf_level,
        lf_sharpness : lf_sharpness, lf_delta_enabled : lf_delta_enabled,
        lf_ref_delta : lf_ref_delta, lf_mode_delta : lf_mode_delta,
        skip_enabled : skip_enabled, skip_prob : skip_prob, dq : dq
    }

    var row : size_t = 0u
    while(row < mb_rows) {
        vp8_decode_modes_row(&mut dec, &mut hb, data, row)
        vp8_decode_tokens_row(&mut dec, data, &mut above_ctx, row)
        vp8_predict_row(&mut dec, row)
        if(lf_level != 0 && row > 0u) {
            vp8_filter_row(&mut dec, row - 1u)
        }
        row += 1u
    }
    if(lf_level != 0 && mb_rows > 0u) {
        vp8_filter_row(&mut dec, mb_rows - 1u)
    }
    vp8_convert_rgb(&dec, img)
    return true
}

// ---------------- digest helpers ----------------

func vp8_crc32_build() : vector<u32> {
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
            k += 1u32
        }
        table.push(c)
        i += 1u32
    }
    return table
}

func vp8_crc32_range(data : &vector<u8>, start : size_t, len : size_t,
                     table : &vector<u32>) : u32 {
    var c : u32 = 0xFFFFFFFFu32
    var i : size_t = 0u
    while(i < len) {
        var idx = ((c ^ (data.at(start + i) as u32)) & 0xFFu32) as size_t
        c = table.at(idx) ^ (c >> 8u32)
        i += 1u
    }
    return c ^ 0xFFFFFFFFu32
}

func vp8_fnv64_bytes(data : &vector<u8>, start : size_t, len : size_t) : u64 {
    var h : u64 = 14695981039346656037u64
    var i : size_t = 0u
    while(i < len) {
        h = (h ^ (data.at(start + i) as u64)) * 1099511628211u64
        i += 1u
    }
    return h
}

func vp8_transform_flip_luma(pixels : &vector<u8>, width : size_t, height : size_t,
                             channels : size_t) : u64 {
    var h : u64 = 14695981039346656037u64
    var y : size_t = 0u
    while(y < height) {
        var xi : size_t = 0u
        while(xi < width) {
            var x = width - 1u - xi
            var off = (y * width + x) * channels
            var luma : u32 = 0u32
            if(channels == 1u || channels == 2u) {
                luma = pixels.at(off) as u32
            } else {
                var r = pixels.at(off) as u32
                var g = pixels.at(off + 1u) as u32
                var b = pixels.at(off + 2u) as u32
                luma = (r * 77u32 + g * 150u32 + b * 29u32) >> 8u32
            }
            h = (h ^ (luma & 0xFFu32) as u64) * 1099511628211u64
            xi += 1u
        }
        y += 1u
    }
    return h
}
