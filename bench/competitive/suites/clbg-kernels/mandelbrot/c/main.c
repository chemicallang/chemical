/* mandelbrot — strict 1:1 C reference (CLBG kernel, PBM binary output).
 * Default N=4000 (divisible by 8). Compile with -ffp-contract=off. */
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int N = argc > 1 ? atoi(argv[1]) : 4000;
    printf("P4\n%d %d\n", N, N);
    for (int y = 0; y < N; y++) {
        for (int x = 0; x < N; x += 8) {
            int bits = 0;
            for (int i = 0; i < 8; i++) {
                double cr = 2.0 * (x + i) / N - 1.5;
                double ci = 2.0 * y / N - 1.0;
                double zr = 0.0, zi = 0.0;
                int k = 0;
                while (k < 50 && zr * zr + zi * zi <= 4.0) {
                    double tr = zr * zr - zi * zi + cr;
                    double ti = 2.0 * zr * zi + ci;
                    zr = tr;
                    zi = ti;
                    k++;
                }
                if (zr * zr + zi * zi > 4.0) {
                    bits |= 1 << (7 - i);
                }
            }
            putchar(bits);
        }
    }
    return 0;
}
