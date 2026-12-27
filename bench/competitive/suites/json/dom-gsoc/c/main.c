/* C reference DOM driver — parity/smoke only, NOT a yyjson/Blood rival. */
#include "json_ref.h"

int main(void) {
    JVal *root = parse_document(FIXTURE, (size_t)FIXTURE_LEN, NULL);
    if (!root) return 2;
    ByteBuf out;
    bb_init(&out);
    emit_value(&out, root);
    bb_putc(&out, '\n');
    if (fwrite(out.data, 1, out.len, stdout) != out.len) return 3;
    return 0;
}
