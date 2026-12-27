/* C reference stream driver — parity/smoke only, NOT a Blood/simdjson rival. */
#include "json_ref.h"

int main(void) {
    StreamState ss;
    ss.h = FNV64_OFFSET;
    ss.nbytes = 0;
    ss.events = 0;
    if (!parse_document_stream(FIXTURE, (size_t)FIXTURE_LEN, &ss)) {
        return 2;
    }
    printf("stream events=%llu bytes=%llu fnv=%016llx\n",
           (unsigned long long)ss.events,
           (unsigned long long)ss.nbytes,
           (unsigned long long)ss.h);
    return 0;
}
