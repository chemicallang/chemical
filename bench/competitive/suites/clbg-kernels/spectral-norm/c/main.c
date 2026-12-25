/* spectral-norm — strict 1:1 C reference (CLBG kernel).
 * Default N=2500. C uses libm sqrt; Chemical port uses a safe Newton sqrt
 * because Chemical's std exposes sqrt only behind an extern/unsafe boundary. */
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

static double eval_A(int i, int j) {
    return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
}

static void eval_A_times_u(int N, const double u[], double Au[]) {
    for (int i = 0; i < N; i++) {
        double sum = 0.0;
        for (int j = 0; j < N; j++) {
            sum += eval_A(i, j) * u[j];
        }
        Au[i] = sum;
    }
}

static void eval_At_times_u(int N, const double u[], double Au[]) {
    for (int i = 0; i < N; i++) {
        double sum = 0.0;
        for (int j = 0; j < N; j++) {
            sum += eval_A(j, i) * u[j];
        }
        Au[i] = sum;
    }
}

static void eval_AtA_times_u(int N, const double u[], double AtAu[]) {
    double v[N];
    eval_A_times_u(N, u, v);
    eval_At_times_u(N, v, AtAu);
}

int main(int argc, char **argv) {
    int N = argc > 1 ? atoi(argv[1]) : 2500;
    double u[N], v[N];
    for (int i = 0; i < N; i++) u[i] = 1.0;
    for (int i = 0; i < 10; i++) {
        eval_AtA_times_u(N, u, v);
        eval_AtA_times_u(N, v, u);
    }
    double vBv = 0.0, vv = 0.0;
    for (int i = 0; i < N; i++) {
        vBv += u[i] * v[i];
        vv += v[i] * v[i];
    }
    printf("%.9f\n", sqrt(vBv / vv));
    return 0;
}
