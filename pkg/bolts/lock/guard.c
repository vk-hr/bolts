/* Guarded calls into a user-built custom lock library.
 *
 * Every call runs under sigsetjmp with handlers for the fatal signals and a SIGALRM watchdog, so a
 * crashing or hanging library comes back as an error code instead of taking the lock screen down.
 * The caller then closes the library and draws the built-in lock screen. */
#define _GNU_SOURCE

#include <dlfcn.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <sys/time.h>

#define GUARD_ERR_SIGNAL (-1)
#define GUARD_ERR_TIMEOUT (-2)
#define GUARD_ERR_TRAP (-3)
#define GUARD_ERR_BAD (-4)

static const int guarded_signals[] = {SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS, SIGALRM};
#define GUARDED_COUNT (sizeof guarded_signals / sizeof guarded_signals[0])

static sigjmp_buf guard_env;
static volatile sig_atomic_t guard_active = 0;
static volatile sig_atomic_t guard_signal = 0;

typedef uint64_t (*draw_fn)(uint64_t, uint64_t, uint64_t, uint64_t);
typedef uint64_t (*abi_fn)(void);
typedef int32_t (*trap_fn)(void);

struct guarded_call {
    uint64_t fn;
    uint64_t trap;
    const uint8_t *in;
    uint64_t in_len;
    uint8_t *out;
    uint64_t out_cap;
    int abi; /* call `fn` as `uint64_t fn(void)` instead of draw */
};

static void guard_handler(int sig) {
    if (!guard_active) {
        /* Not ours: restore the default action and raise it again. */
        signal(sig, SIG_DFL);
        raise(sig);
        return;
    }
    guard_signal = sig;
    guard_active = 0;
    siglongjmp(guard_env, 1);
}

void *bolts_lock_dlopen(const char *path) {
    return dlopen(path, RTLD_NOW | RTLD_LOCAL);
}

void *bolts_lock_dlsym(void *library, const char *name) {
    return library ? dlsym(library, name) : NULL;
}

int bolts_lock_dlclose(void *library) {
    return library ? dlclose(library) : -1;
}

/* Copies the last dlopen/dlsym error into `out` (at most `cap` bytes, always NUL-terminated). */
uint64_t bolts_lock_dlerror(char *out, uint64_t cap) {
    const char *msg = dlerror();
    if (!out || cap == 0) return 0;
    if (!msg) msg = "";
    size_t n = strlen(msg);
    if (n >= cap) n = (size_t)cap - 1;
    memcpy(out, msg, n);
    out[n] = '\0';
    return n;
}

/* Runs one call into the library under the signal handlers and the SIGALRM watchdog. */
static int64_t run_guarded(const struct guarded_call *call, uint32_t timeout_ms) {
    static struct sigaction previous[GUARDED_COUNT];
    struct sigaction ours;
    struct itimerval timer;
    volatile int installed = 0;
    volatile int64_t result = GUARD_ERR_BAD;

    memset(&ours, 0, sizeof ours);
    ours.sa_handler = guard_handler;
    sigemptyset(&ours.sa_mask);
    ours.sa_flags = SA_NODEFER;

    guard_signal = 0;
    if (sigsetjmp(guard_env, 1) == 0) {
        size_t i;
        for (i = 0; i < GUARDED_COUNT; i++) {
            if (sigaction(guarded_signals[i], &ours, &previous[i]) != 0) {
                size_t j;
                for (j = 0; j < i; j++) sigaction(guarded_signals[j], &previous[j], NULL);
                return GUARD_ERR_BAD;
            }
        }
        installed = 1;

        memset(&timer, 0, sizeof timer);
        timer.it_value.tv_sec = timeout_ms / 1000;
        timer.it_value.tv_usec = (timeout_ms % 1000) * 1000;
        setitimer(ITIMER_REAL, &timer, NULL);

        guard_active = 1;
        uint64_t value;
        if (call->abi) {
            value = ((abi_fn)(uintptr_t)call->fn)();
        } else {
            value = ((draw_fn)(uintptr_t)call->fn)((uint64_t)(uintptr_t)call->in, call->in_len,
                                                   (uint64_t)(uintptr_t)call->out, call->out_cap);
        }
        guard_active = 0;

        if (call->trap && ((trap_fn)(uintptr_t)call->trap)() != 0) result = GUARD_ERR_TRAP;
        else if (value > (uint64_t)INT64_MAX || (!call->abi && value > call->out_cap)) result = GUARD_ERR_BAD;
        else result = (int64_t)value;
    } else {
        result = guard_signal == SIGALRM ? GUARD_ERR_TIMEOUT : GUARD_ERR_SIGNAL;
    }

    guard_active = 0;
    if (installed) {
        size_t i;
        memset(&timer, 0, sizeof timer);
        setitimer(ITIMER_REAL, &timer, NULL);
        for (i = 0; i < GUARDED_COUNT; i++) sigaction(guarded_signals[i], &previous[i], NULL);
    }
    return result;
}

/* Calls `bolts_lock_abi()` of a loaded custom lock under guard. Returns the ABI number, or a
 * negative GUARD_ERR_* code. */
int64_t bolts_lock_guarded_abi(uint64_t abi, uint64_t trap, uint32_t timeout_ms) {
    struct guarded_call call;
    if (!abi) return GUARD_ERR_BAD;
    memset(&call, 0, sizeof call);
    call.fn = abi;
    call.trap = trap;
    call.abi = 1;
    return run_guarded(&call, timeout_ms);
}

/* Calls `draw(in, in_len, out, out_cap)` of a loaded custom lock under guard.
 *
 * `trap` is the library's `blood_cdylib_last_trap` (or 0). Returns the number of bytes written to
 * `out`, or a negative GUARD_ERR_* code if the library crashed, ran longer than `timeout_ms`,
 * trapped, or answered with something that makes no sense. */
int64_t bolts_lock_guarded_draw(uint64_t draw, uint64_t trap, const uint8_t *in, uint64_t in_len,
                                uint8_t *out, uint64_t out_cap, uint32_t timeout_ms) {
    struct guarded_call call;
    if (!draw || !out || out_cap == 0) return GUARD_ERR_BAD;
    call.fn = draw;
    call.trap = trap;
    call.in = in;
    call.in_len = in_len;
    call.out = out;
    call.out_cap = out_cap;
    call.abi = 0;
    return run_guarded(&call, timeout_ms);
}

/* --- Building: a child process that can be polled, timed out, and killed. --- */

#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SPAWN_MAX_ARGS 32

/* Starts `argv` (NUL-separated, ended by an empty string) in `cwd`, in its own process group, with
 * stdin from /dev/null and stdout and stderr appended to `log`. Returns the pid, or -1. */
int64_t bolts_lock_spawn(const char *argv_nul, const char *cwd, const char *log) {
    char *argv[SPAWN_MAX_ARGS + 1];
    size_t n = 0;
    pid_t pid;

    if (!argv_nul || !cwd || !log) return -1;
    while (*argv_nul && n < SPAWN_MAX_ARGS) {
        argv[n++] = (char *)(uintptr_t)argv_nul;
        argv_nul += strlen(argv_nul) + 1;
    }
    if (n == 0 || *argv_nul) return -1;
    argv[n] = NULL;

    pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        int null = open("/dev/null", O_RDONLY | O_CLOEXEC);
        int out = open(log, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
        if (setpgid(0, 0) != 0 || chdir(cwd) != 0 || null < 0 || out < 0) _exit(126);
        if (dup2(null, 0) < 0 || dup2(out, 1) < 0 || dup2(out, 2) < 0) _exit(126);
        execvp(argv[0], argv);
        _exit(127);
    }
    return (int64_t)pid;
}

/* Waits up to `wait_ms` for the child. Returns its exit status, -1 while it still runs, or -2 if
 * it died from a signal or can't be waited for. */
int32_t bolts_lock_reap(int64_t pid, uint32_t wait_ms) {
    uint32_t waited = 0;
    for (;;) {
        int status = 0;
        pid_t r = waitpid((pid_t)pid, &status, WNOHANG);
        if (r == (pid_t)pid) return WIFEXITED(status) ? WEXITSTATUS(status) : -2;
        if (r < 0 && errno != EINTR) return -2;
        if (waited >= wait_ms) return -1;
        struct timespec nap = {0, 5 * 1000 * 1000};
        nanosleep(&nap, NULL);
        waited += 5;
    }
}

/* Kills the child's whole process group and collects it. */
void bolts_lock_kill(int64_t pid) {
    int status = 0;
    if (pid <= 0) return;
    kill(-(pid_t)pid, SIGKILL);
    kill((pid_t)pid, SIGKILL);
    while (waitpid((pid_t)pid, &status, 0) < 0 && errno == EINTR) {}
}

/* The effective user id. */
uint32_t bolts_lock_uid(void) {
    return (uint32_t)geteuid();
}

/* Returns 1 if `path` is a directory (`want_dir`) or regular file owned by us that nobody else can
 * write. A cached library is only loaded from places that pass. */
int32_t bolts_lock_secure_path(const char *path, int32_t want_dir) {
    struct stat st;
    if (!path || lstat(path, &st) != 0) return 0;
    if (want_dir ? !S_ISDIR(st.st_mode) : !S_ISREG(st.st_mode)) return 0;
    if (st.st_uid != geteuid()) return 0;
    if (st.st_mode & (S_IWGRP | S_IWOTH)) return 0;
    return 1;
}
