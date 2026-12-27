/* C reference typed driver — parity/smoke only, NOT a Blood/yyjson rival. */
#include "json_ref.h"

static void walk_coords(const JVal *v, int64_t *pairs, int64_t *sx, int64_t *sy) {
    if (!v || v->kind != J_ARR) return;
    if (v->u.arr.len == 2) {
        const JVal *a = v->u.arr.items[0];
        const JVal *b = v->u.arr.items[1];
        if (a && b && a->kind == J_NUM && b->kind == J_NUM) {
            (*pairs)++;
            *sx += j_scaled100(a);
            *sy += j_scaled100(b);
            return;
        }
    }
    for (size_t i = 0; i < v->u.arr.len; i++) {
        walk_coords(v->u.arr.items[i], pairs, sx, sy);
    }
}

static int run_canada(const JVal *root) {
    const JVal *features = j_field(root, "features");
    if (!features || features->kind != J_ARR) return 1;
    uint64_t h = FNV64_OFFSET;
    int64_t id_sum = 0;
    int64_t pairs = 0;
    int64_t sx = 0;
    int64_t sy = 0;
    uint64_t name_bytes = 0;
    uint64_t region_bytes = 0;
    for (size_t i = 0; i < features->u.arr.len; i++) {
        const JVal *feat = features->u.arr.items[i];
        id_sum += j_field_int(feat, "id");
        const JVal *props = j_field(feat, "properties");
        name_bytes += hash_field_string(props, "name", &h);
        region_bytes += hash_field_string(props, "region", &h);
        const JVal *geom = j_field(feat, "geometry");
        hash_field_string(geom, "type", &h);
        walk_coords(j_field(geom, "coordinates"), &pairs, &sx, &sy);
    }
    printf("typed canada features=%zu id_sum=%lld pairs=%lld sum_x100=%lld sum_y100=%lld "
           "name_bytes=%llu region_bytes=%llu fnv=%016llx\n",
           features->u.arr.len,
           (long long)id_sum,
           (long long)pairs,
           (long long)sx,
           (long long)sy,
           (unsigned long long)name_bytes,
           (unsigned long long)region_bytes,
           (unsigned long long)h);
    return 0;
}

static int run_citm(const JVal *root) {
    const JVal *events = j_field(root, "events");
    const JVal *venues = j_field(root, "venues");
    const JVal *perfs = j_field(root, "performances");
    if (!events || events->kind != J_OBJ || !venues || venues->kind != J_OBJ ||
        !perfs || perfs->kind != J_ARR) return 1;
    uint64_t h = FNV64_OFFSET;
    int64_t id_sum = 0;
    int64_t capacity_sum = 0;
    int64_t price_sum = 0;
    uint64_t name_bytes = 0;
    for (size_t i = 0; i < events->u.obj.len; i++) {
        const JMember *m = &events->u.obj.items[i];
        h = hash_feed(h, m->key, m->klen);
        unsigned char zero = 0;
        h = hash_feed(h, &zero, 1);
        id_sum += j_field_int(m->val, "id");
        name_bytes += hash_field_string(m->val, "name", &h);
    }
    for (size_t i = 0; i < venues->u.obj.len; i++) {
        const JMember *m = &venues->u.obj.items[i];
        h = hash_feed(h, m->key, m->klen);
        unsigned char zero = 0;
        h = hash_feed(h, &zero, 1);
        id_sum += j_field_int(m->val, "id");
        capacity_sum += j_field_int(m->val, "capacity");
        name_bytes += hash_field_string(m->val, "name", &h);
    }
    for (size_t i = 0; i < perfs->u.arr.len; i++) {
        const JVal *perf = perfs->u.arr.items[i];
        id_sum += j_field_int(perf, "id");
        const JVal *prices = j_field(perf, "prices");
        if (prices && prices->kind == J_ARR) {
            for (size_t j = 0; j < prices->u.arr.len; j++) {
                price_sum += j_scaled100(prices->u.arr.items[j]);
            }
        }
    }
    printf("typed citm events=%zu venues=%zu performances=%zu id_sum=%lld capacity_sum=%lld "
           "price_sum=%lld name_bytes=%llu fnv=%016llx\n",
           events->u.obj.len,
           venues->u.obj.len,
           perfs->u.arr.len,
           (long long)id_sum,
           (long long)capacity_sum,
           (long long)price_sum,
           (unsigned long long)name_bytes,
           (unsigned long long)h);
    return 0;
}

static int run_twitter(const JVal *root) {
    const JVal *statuses = j_field(root, "statuses");
    if (!statuses || statuses->kind != J_ARR) return 1;
    uint64_t h = FNV64_OFFSET;
    int64_t status_id_sum = 0;
    int64_t user_id_sum = 0;
    int64_t followers_sum = 0;
    int64_t retweet_sum = 0;
    int64_t favorite_sum = 0;
    uint64_t text_bytes = 0;
    uint64_t screen_bytes = 0;
    uint64_t name_bytes = 0;
    for (size_t i = 0; i < statuses->u.arr.len; i++) {
        const JVal *st = statuses->u.arr.items[i];
        status_id_sum += j_field_int(st, "id");
        retweet_sum += j_field_int(st, "retweet_count");
        favorite_sum += j_field_int(st, "favorite_count");
        text_bytes += hash_field_string(st, "text", &h);
        const JVal *user = j_field(st, "user");
        user_id_sum += j_field_int(user, "id");
        followers_sum += j_field_int(user, "followers_count");
        screen_bytes += hash_field_string(user, "screen_name", &h);
        name_bytes += hash_field_string(user, "name", &h);
    }
    printf("typed twitter statuses=%zu status_id_sum=%lld user_id_sum=%lld followers_sum=%lld "
           "retweet_sum=%lld favorite_sum=%lld text_bytes=%llu screen_bytes=%llu "
           "name_bytes=%llu fnv=%016llx\n",
           statuses->u.arr.len,
           (long long)status_id_sum,
           (long long)user_id_sum,
           (long long)followers_sum,
           (long long)retweet_sum,
           (long long)favorite_sum,
           (unsigned long long)text_bytes,
           (unsigned long long)screen_bytes,
           (unsigned long long)name_bytes,
           (unsigned long long)h);
    return 0;
}

int main(void) {
    JVal *root = parse_document(FIXTURE, (size_t)FIXTURE_LEN, NULL);
    if (!root || root->kind != J_OBJ) return 2;
    const JVal *kind = j_field(root, "kind");
    if (!kind || kind->kind != J_STR) return 3;
    if (kind->u.str.len == 6 && memcmp(kind->u.str.ptr, "canada", 6) == 0) {
        return run_canada(root);
    }
    if (kind->u.str.len == 4 && memcmp(kind->u.str.ptr, "citm", 4) == 0) {
        return run_citm(root);
    }
    if (kind->u.str.len == 7 && memcmp(kind->u.str.ptr, "twitter", 7) == 0) {
        return run_twitter(root);
    }
    return 4;
}
