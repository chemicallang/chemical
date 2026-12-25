/* binary-trees — strict 1:1 C reference (CLBG kernel, malloc/free trees).
 * Default N=16 (max depth). */
#include <stdio.h>
#include <stdlib.h>

typedef struct node {
    struct node *left;
    struct node *right;
} node;

static node *bottom_up_tree(int depth) {
    node *n = malloc(sizeof(node));
    if (depth > 0) {
        n->left = bottom_up_tree(depth - 1);
        n->right = bottom_up_tree(depth - 1);
    } else {
        n->left = NULL;
        n->right = NULL;
    }
    return n;
}

static long check_tree(const node *n) {
    if (n->left != NULL) {
        return 1L + check_tree(n->left) + check_tree(n->right);
    }
    return 1L;
}

static void delete_tree(node *n) {
    if (n->left != NULL) {
        delete_tree(n->left);
        delete_tree(n->right);
    }
    free(n);
}

int main(int argc, char **argv) {
    int max_depth = argc > 1 ? atoi(argv[1]) : 16;
    const int min_depth = 4;
    if (max_depth < min_depth + 2) max_depth = min_depth + 2;
    int stretch_depth = max_depth + 1;

    node *stretch_tree = bottom_up_tree(stretch_depth);
    printf("stretch tree of depth %d\t check: %ld\n", stretch_depth, check_tree(stretch_tree));
    delete_tree(stretch_tree);

    node *long_lived_tree = bottom_up_tree(max_depth);

    for (int depth = min_depth; depth <= max_depth; depth += 2) {
        long iterations = 1L << (max_depth - depth + min_depth);
        long long total = 0;
        for (long i = 0; i < iterations; i++) {
            node *a = bottom_up_tree(depth);
            node *b = bottom_up_tree(depth);
            total += check_tree(a) + check_tree(b);
            delete_tree(a);
            delete_tree(b);
        }
        printf("%ld\t trees of depth %d\t check: %lld\n", iterations * 2L, depth, total);
    }

    printf("long lived tree of depth %d\t check: %ld\n", max_depth, check_tree(long_lived_tree));
    delete_tree(long_lived_tree);
    return 0;
}
