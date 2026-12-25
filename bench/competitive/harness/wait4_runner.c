/* Tiny wait4 measurement helper for bench/competitive/harness/run.py.
 *
 * Why this exists: Python's own fork() carries the interpreter's resident set
 * into the child, so wait4(2) ru_maxrss reports the parent's high-water mark
 * (e.g. ~23 MiB) instead of the measured executable's peak RSS (e.g. ~1.5 MiB
 * for hello). Running the child from this small launcher gives the true
 * wait4(2) peak RSS without changing the measurement source of truth.
 *
 * Usage:
 *   wait4_runner --cpu <n|-1> --timeout-ms <n> --result <path> -- <binary> [args...]
 *
 * Writes key=value lines to <path>:
 *   wall_ms=<monotonic ms>
 *   maxrss_kb=<wait4 ru_maxrss in KiB>
 *   exit_code=<exit code or -signal>
 *   timed_out=<0|1>
 * Child inherits stdin/stdout/stderr from this process.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1e6;
}

int main(int argc, char **argv) {
    int cpu = -1;
    long long timeout_ms = 120000;
    const char *result_path = NULL;
    int i = 1;
    while (i < argc) {
        if (strcmp(argv[i], "--cpu") == 0 && i + 1 < argc) {
            cpu = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--timeout-ms") == 0 && i + 1 < argc) {
            timeout_ms = atoll(argv[++i]);
        } else if (strcmp(argv[i], "--result") == 0 && i + 1 < argc) {
            result_path = argv[++i];
        } else if (strcmp(argv[i], "--") == 0) {
            i++;
            break;
        } else {
            fprintf(stderr, "wait4_runner: unknown argument %s\n", argv[i]);
            return 2;
        }
        i++;
    }
    if (i >= argc || !result_path) {
        fprintf(stderr, "wait4_runner: missing binary or --result\n");
        return 2;
    }
    char **child_argv = &argv[i];
    double start = now_ms();
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "wait4_runner: fork failed: %s\n", strerror(errno));
        return 3;
    }
    if (pid == 0) {
        if (cpu >= 0) {
            cpu_set_t set;
            CPU_ZERO(&set);
            CPU_SET(cpu, &set);
            (void)sched_setaffinity(0, sizeof(set), &set);
        }
        execvp(child_argv[0], child_argv);
        _exit(127);
    }
    int status = 0;
    int timed_out = 0;
    struct rusage ru;
    memset(&ru, 0, sizeof(ru));
    for (;;) {
        pid_t done = wait4(pid, &status, WNOHANG, &ru);
        if (done == pid) break;
        if (done < 0 && errno != EINTR) break;
        double elapsed = now_ms() - start;
        if (timeout_ms > 0 && elapsed > (double)timeout_ms) {
            timed_out = 1;
            (void)kill(pid, SIGKILL);
            (void)wait4(pid, &status, 0, &ru);
            break;
        }
        struct timespec sleep_ts = {0, 500000}; /* 0.5 ms */
        nanosleep(&sleep_ts, NULL);
    }
    double wall_ms = now_ms() - start;
    int exit_code = 255;
    if (WIFEXITED(status)) exit_code = WEXITSTATUS(status);
    else if (WIFSIGNALED(status)) exit_code = -WTERMSIG(status);
    FILE *rf = fopen(result_path, "w");
    if (!rf) {
        fprintf(stderr, "wait4_runner: cannot write result %s: %s\n", result_path, strerror(errno));
        return 4;
    }
    fprintf(rf, "wall_ms=%.6f\n", wall_ms);
    fprintf(rf, "maxrss_kb=%ld\n", (long)ru.ru_maxrss);
    fprintf(rf, "exit_code=%d\n", exit_code);
    fprintf(rf, "timed_out=%d\n", timed_out);
    fclose(rf);
    return 0;
}
