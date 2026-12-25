/* fannkuch-redux — strict 1:1 C reference (classic simple CLBG kernel).
 * Default N=10. Output: checksum line, then Pfannkuchen(N) = maxflips. */
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 10;
    int *perm = malloc((size_t)n * sizeof(int));
    int *perm1 = malloc((size_t)n * sizeof(int));
    int *count = malloc((size_t)n * sizeof(int));
    for (int i = 0; i < n; i++) perm1[i] = i;
    int maxflips = 0;
    int checksum = 0;
    int r = n;
    int perm_count = 0;
    for (;;) {
        while (r != 1) {
            count[r - 1] = r;
            r--;
        }
        for (int i = 0; i < n; i++) perm[i] = perm1[i];
        int flips = 0;
        int k;
        while ((k = perm[0]) != 0) {
            int k2 = (k + 1) >> 1;
            for (int i = 0; i < k2; i++) {
                int t = perm[i];
                perm[i] = perm[k - i];
                perm[k - i] = t;
            }
            flips++;
        }
        if (flips > maxflips) maxflips = flips;
        checksum += (perm_count & 1) ? -flips : flips;
        perm_count++;
        for (;;) {
            if (r == n) {
                printf("%d\nPfannkuchen(%d) = %d\n", checksum, n, maxflips);
                free(perm);
                free(perm1);
                free(count);
                return 0;
            }
            int perm0 = perm1[0];
            for (int i = 0; i < r; i++) {
                perm1[i] = perm1[i + 1];
            }
            perm1[r] = perm0;
            count[r]--;
            if (count[r] > 0) break;
            r++;
        }
    }
}
