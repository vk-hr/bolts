/* Guarded calls into a user-built custom lock library.
 *
 * Every call (including dlopen's .init_array, abi, draw, and trap) runs under sigsetjmp with a
 * 64 KiB alternate signal stack (SA_ONSTACK) and a thread-directed CLOCK_MONOTONIC POSIX timer
 * (SIGEV_THREAD_ID), so a crashing, stack-overflowing, or hanging library comes back as an error
 * code instead of taking the lock screen down or interfering with PAM/GPU worker threads. */
#define _GNU_SOURCE

#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define GUARD_ERR_SIGNAL (-1)
#define GUARD_ERR_TIMEOUT (-2)
#define GUARD_ERR_TRAP (-3)
#define GUARD_ERR_BAD (-4)

#define FATAL_COUNT 5
#define GUARDED_COUNT (FATAL_COUNT + 1)
#define ALT_STACK_SIZE 65536
#define SPAWN_MAX_ARGS 32

static const int fatal_signals[FATAL_COUNT] = {SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS};

static sigjmp_buf guard_env;
static volatile sig_atomic_t guard_active = 0;
static volatile sig_atomic_t guard_signal = 0;
static volatile sig_atomic_t guard_wd_sig = 0;
static volatile pid_t guard_tid = 0;
static struct sigaction guard_prev[GUARDED_COUNT];
static int guard_sigs[GUARDED_COUNT];
static uint8_t guard_alt_mem[ALT_STACK_SIZE];

typedef uint64_t (*draw_fn)(uint64_t, uint64_t, uint64_t, uint64_t);
typedef uint64_t (*abi_fn)(void);
typedef int32_t (*trap_fn)(void);

enum call_kind {
    CALL_DRAW = 0,
    CALL_ABI = 1,
    CALL_DLOPEN = 2
};

struct guarded_call {
    enum call_kind kind;
    uint64_t fn;
    uint64_t trap;
    const uint8_t *in;
    uint64_t in_len;
    uint8_t *out;
    uint64_t out_cap;
    const char *dl_path;
    void *dl_handle;
};

static pid_t current_tid(void) {
    return (pid_t)syscall(SYS_gettid);
}

static void guard_handler(int sig) {
    if (!guard_active || current_tid() != guard_tid) {
        /* Never terminate the process on a late watchdog signal. */
        if (sig == guard_wd_sig) return;
        size_t i;
        for (i = 0; i < GUARDED_COUNT; i++) {
            if (guard_sigs[i] == sig) {
                sigaction(sig, &guard_prev[i], NULL);
                raise(sig);
                return;
            }
        }
        signal(sig, SIG_DFL);
        raise(sig);
        return;
    }
    guard_signal = sig;
    guard_active = 0;
    siglongjmp(guard_env, 1);
}

void *bolts_lock_dlsym(void *library, const char *name) {
    return (library && name) ? dlsym(library, name) : NULL;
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

/* Runs one call into the library under SA_ONSTACK signal handlers and a thread-directed
 * CLOCK_MONOTONIC watchdog timer. */
static int64_t run_guarded(struct guarded_call *call, uint32_t timeout_ms) {
    struct sigaction ours;
    stack_t alt, old_alt;
    int alt_installed = 0;
    int installed = 0;
    int timer_created = 0;
    timer_t timer_id;
    sigset_t wd_set, old_mask;
    int wd_sig = SIGRTMIN;
    volatile int64_t result = GUARD_ERR_BAD;
    size_t i;

    if (timeout_ms == 0) timeout_ms = 1;

    for (i = 0; i < FATAL_COUNT; i++) guard_sigs[i] = fatal_signals[i];
    guard_sigs[FATAL_COUNT] = wd_sig;
    guard_wd_sig = wd_sig;
    guard_tid = current_tid();

    sigemptyset(&wd_set);
    sigaddset(&wd_set, wd_sig);

    /* Install 64 KiB alternate signal stack so stack overflows in user code are caught. */
    memset(&alt, 0, sizeof alt);
    alt.ss_sp = guard_alt_mem;
    alt.ss_size = sizeof guard_alt_mem;
    alt.ss_flags = 0;
    if (sigaltstack(&alt, &old_alt) == 0) alt_installed = 1;

    memset(&ours, 0, sizeof ours);
    ours.sa_handler = guard_handler;
    sigemptyset(&ours.sa_mask);
    ours.sa_flags = SA_ONSTACK;

    /* Ensure wd_sig is unblocked on this thread during the guarded call, saving previous mask. */
    pthread_sigmask(SIG_UNBLOCK, &wd_set, &old_mask);

    guard_signal = 0;
    if (sigsetjmp(guard_env, 1) == 0) {
        for (i = 0; i < GUARDED_COUNT; i++) {
            if (sigaction(guard_sigs[i], &ours, &guard_prev[i]) != 0) {
                size_t j;
                for (j = 0; j < i; j++) sigaction(guard_sigs[j], &guard_prev[j], NULL);
                pthread_sigmask(SIG_SETMASK, &old_mask, NULL);
                if (alt_installed) sigaltstack(&old_alt, NULL);
                return GUARD_ERR_BAD;
            }
        }
        installed = 1;

        struct sigevent sev;
        memset(&sev, 0, sizeof sev);
        sev.sigev_notify = SIGEV_THREAD_ID;
        sev.sigev_signo = wd_sig;
        sev._sigev_un._tid = guard_tid;
        if (timer_create(CLOCK_MONOTONIC, &sev, &timer_id) != 0) {
            for (i = 0; i < GUARDED_COUNT; i++) sigaction(guard_sigs[i], &guard_prev[i], NULL);
            pthread_sigmask(SIG_SETMASK, &old_mask, NULL);
            if (alt_installed) sigaltstack(&old_alt, NULL);
            return GUARD_ERR_BAD;
        }
        timer_created = 1;

        struct itimerspec its;
        memset(&its, 0, sizeof its);
        its.it_value.tv_sec = (time_t)(timeout_ms / 1000);
        its.it_value.tv_nsec = (long)(timeout_ms % 1000) * 1000000L;
        if (timer_settime(timer_id, 0, &its, NULL) != 0) {
            timer_delete(timer_id);
            for (i = 0; i < GUARDED_COUNT; i++) sigaction(guard_sigs[i], &guard_prev[i], NULL);
            pthread_sigmask(SIG_SETMASK, &old_mask, NULL);
            if (alt_installed) sigaltstack(&old_alt, NULL);
            return GUARD_ERR_BAD;
        }

        guard_active = 1;
        if (call->kind == CALL_DLOPEN) {
            call->dl_handle = dlopen(call->dl_path, RTLD_NOW | RTLD_LOCAL);
            result = call->dl_handle ? 0 : GUARD_ERR_BAD;
        } else {
            uint64_t value;
            if (call->kind == CALL_ABI) {
                value = ((abi_fn)(uintptr_t)call->fn)();
            } else {
                value = ((draw_fn)(uintptr_t)call->fn)((uint64_t)(uintptr_t)call->in, call->in_len,
                                                       (uint64_t)(uintptr_t)call->out, call->out_cap);
            }
            /* Run trap() while still guarded so a crashing trap() is also caught. */
            if (call->trap && ((trap_fn)(uintptr_t)call->trap)() != 0) result = GUARD_ERR_TRAP;
            else if (value > (uint64_t)INT64_MAX || (call->kind == CALL_DRAW && value > call->out_cap)) result = GUARD_ERR_BAD;
            else result = (int64_t)value;
        }
    } else {
        result = guard_signal == wd_sig ? GUARD_ERR_TIMEOUT : GUARD_ERR_SIGNAL;
    }

    /* Block wd_sig BEFORE clearing guard_active and deleting the timer, then drain any pending
     * watchdog signal so a late expiration can never race with teardown. */
    pthread_sigmask(SIG_BLOCK, &wd_set, NULL);
    guard_active = 0;
    if (timer_created) timer_delete(timer_id);
    {
        struct timespec zero = {0, 0};
        while (sigtimedwait(&wd_set, NULL, &zero) > 0) {}
    }
    if (installed) {
        for (i = 0; i < GUARDED_COUNT; i++) sigaction(guard_sigs[i], &guard_prev[i], NULL);
    }
    pthread_sigmask(SIG_SETMASK, &old_mask, NULL);
    if (alt_installed) sigaltstack(&old_alt, NULL);
    return result;
}

/* Opens `so_name` inside `cache_dir` without TOCTOU: verifies `cache_dir` is a private 0700
 * directory owned by us, opens `so_name` with O_NOFOLLOW via openat, verifies it is a regular
 * single-link file owned by us and not group/world-writable, then dlopens `/proc/self/fd/<fd>`
 * under guard. Returns the library handle, or NULL on any failure. */
void *bolts_lock_open_secure(const char *cache_dir, const char *so_name, uint32_t timeout_ms) {
    struct stat dst, fst;
    uid_t me = geteuid();
    int dirfd = -1;
    int sofd = -1;
    char fd_path[64];
    struct guarded_call call;

    if (!cache_dir || !so_name || !*so_name || strchr(so_name, '/') != NULL) return NULL;

    dirfd = open(cache_dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dirfd < 0) return NULL;
    if (fstat(dirfd, &dst) != 0 || !S_ISDIR(dst.st_mode) || dst.st_uid != me || (dst.st_mode & 0077) != 0) {
        close(dirfd);
        return NULL;
    }

    sofd = openat(dirfd, so_name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    close(dirfd);
    if (sofd < 0) return NULL;
    if (fstat(sofd, &fst) != 0 || !S_ISREG(fst.st_mode) || fst.st_uid != me ||
        (fst.st_mode & (S_IWGRP | S_IWOTH)) != 0 || fst.st_nlink != 1) {
        close(sofd);
        return NULL;
    }

    snprintf(fd_path, sizeof fd_path, "/proc/self/fd/%d", sofd);
    memset(&call, 0, sizeof call);
    call.kind = CALL_DLOPEN;
    call.dl_path = fd_path;
    int64_t r = run_guarded(&call, timeout_ms);
    close(sofd);
    return r == 0 ? call.dl_handle : NULL;
}

/* Calls `bolts_lock_abi()` of a loaded custom lock under guard. */
int64_t bolts_lock_guarded_abi(uint64_t abi, uint64_t trap, uint32_t timeout_ms) {
    struct guarded_call call;
    if (!abi) return GUARD_ERR_BAD;
    memset(&call, 0, sizeof call);
    call.kind = CALL_ABI;
    call.fn = abi;
    call.trap = trap;
    return run_guarded(&call, timeout_ms);
}

/* Calls `draw(in, in_len, out, out_cap)` of a loaded custom lock under guard. */
int64_t bolts_lock_guarded_draw(uint64_t draw, uint64_t trap, const uint8_t *in, uint64_t in_len,
                                uint8_t *out, uint64_t out_cap, uint32_t timeout_ms) {
    struct guarded_call call;
    if (!draw || !out || out_cap == 0 || (!in && in_len > 0)) return GUARD_ERR_BAD;
    memset(&call, 0, sizeof call);
    call.kind = CALL_DRAW;
    call.fn = draw;
    call.trap = trap;
    call.in = in;
    call.in_len = in_len;
    call.out = out;
    call.out_cap = out_cap;
    return run_guarded(&call, timeout_ms);
}

/* --- Building: a child process that can be polled, timed out, and killed. --- */

static void close_fds_from(int first_fd) {
#ifdef SYS_close_range
    if (syscall(SYS_close_range, (unsigned int)first_fd, ~0U, 0U) == 0) return;
#endif
    long max_fd = sysconf(_SC_OPEN_MAX);
    if (max_fd < 0 || max_fd > 65536) max_fd = 65536;
    for (int fd = first_fd; fd < (int)max_fd; fd++) close(fd);
}

/* Starts `argv` (NUL-separated, ended by an empty string; argv[0] must be an absolute path) in
 * `cwd`, in its own process group, with stdin from /dev/null, stdout and stderr appended to `log`
 * (O_NOFOLLOW), and all file descriptors >= 3 closed. Returns the pid, or -1. */
int64_t bolts_lock_spawn(const char *argv_nul, const char *cwd, const char *log) {
    char *argv[SPAWN_MAX_ARGS + 1];
    size_t n = 0;
    pid_t pid;

    if (!argv_nul || !cwd || !log) return -1;
    while (*argv_nul && n < SPAWN_MAX_ARGS) {
        argv[n++] = (char *)(uintptr_t)argv_nul;
        argv_nul += strlen(argv_nul) + 1;
    }
    if (n == 0 || *argv_nul || argv[0][0] != '/') return -1;
    argv[n] = NULL;

    pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        int null = open("/dev/null", O_RDONLY | O_CLOEXEC);
        int out = open(log, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (setpgid(0, 0) != 0 || chdir(cwd) != 0 || null < 0 || out < 0) _exit(126);
        if (dup2(null, 0) < 0 || dup2(out, 1) < 0 || dup2(out, 2) < 0) _exit(126);
        close_fds_from(3);
        execv(argv[0], argv);
        _exit(127);
    }
    (void)setpgid(pid, pid);
    return (int64_t)pid;
}

/* Waits up to `wait_ms` for the child. Returns its exit status, -1 while it still runs, or -2 if
 * it died from a signal or can't be waited for. */
int32_t bolts_lock_reap(int64_t pid, uint32_t wait_ms) {
    uint32_t waited = 0;
    if (pid <= 0) return -2;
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

/* The current process id. */
uint64_t bolts_lock_pid(void) {
    return (uint64_t)getpid();
}

/* Creates `path` (and missing parents) with mode 0700 on the leaf, then verifies via open+fstat
 * that `path` is a directory owned by us with no group/other permissions (0700). Returns 1 if ok. */
int32_t bolts_lock_mkdir_private(const char *path) {
    char buf[PATH_MAX];
    size_t len;
    uid_t me = geteuid();
    int fd;
    struct stat st;

    if (!path || path[0] != '/') return 0;
    len = strlen(path);
    if (len == 0 || len >= sizeof buf) return 0;
    memcpy(buf, path, len + 1);

    /* Create intermediate directories with 0700 if missing. */
    for (size_t i = 1; i < len; i++) {
        if (buf[i] == '/') {
            buf[i] = '\0';
            (void)mkdir(buf, 0700);
            buf[i] = '/';
        }
    }
    if (mkdir(buf, 0700) != 0 && errno != EEXIST) return 0;

    fd = open(buf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return 0;
    if (fstat(fd, &st) != 0 || !S_ISDIR(st.st_mode) || st.st_uid != me) {
        close(fd);
        return 0;
    }
    if ((st.st_mode & 0077) != 0) {
        if (fchmod(fd, 0700) != 0 || fstat(fd, &st) != 0 || (st.st_mode & 0077) != 0) {
            close(fd);
            return 0;
        }
    }
    close(fd);
    return 1;
}

/* Flushes file contents to storage before an atomic rename. Returns 1 on success. */
int32_t bolts_lock_fsync_file(const char *path) {
    if (!path) return 0;
    int fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return 0;
    int rc = fsync(fd);
    close(fd);
    return rc == 0 ? 1 : 0;
}

static int32_t trusted_owner_or_ro_store(const char *path, const struct stat *st) {
    uid_t me = geteuid();
    if (st->st_mode & (S_IWGRP | S_IWOTH)) return 0;
    if (st->st_uid == 0 || st->st_uid == me) return 1;
    /* In user namespaces / Nix sandboxes, read-only /nix/store paths appear owned by nobody (65534). */
    if (strncmp(path, "/nix/store/", 11) == 0 && (st->st_mode & (S_IWUSR | S_IWGRP | S_IWOTH)) == 0) {
        return 1;
    }
    return 0;
}

/* Returns 1 if `path` is an absolute directory owned by root or us (or a read-only /nix/store
 * directory) and not group/world-writable. */
int32_t bolts_lock_secure_root(const char *path) {
    struct stat st;
    if (!path || path[0] != '/' || stat(path, &st) != 0) return 0;
    if (!S_ISDIR(st.st_mode)) return 0;
    return trusted_owner_or_ro_store(path, &st);
}

/* Returns 1 if `path` is an absolute executable regular file owned by root or us (or a read-only
 * /nix/store executable) and not group/world-writable. */
int32_t bolts_lock_secure_exec(const char *path) {
    struct stat st;
    if (!path || path[0] != '/' || stat(path, &st) != 0) return 0;
    if (!S_ISREG(st.st_mode)) return 0;
    if ((st.st_mode & S_IXUSR) == 0) return 0;
    return trusted_owner_or_ro_store(path, &st);
}

/* From now on no other program of this user can read or change our memory, look at our descriptors,
 * or get a core dump of us. What we start with exec is as before. */
void bolts_lock_close_to_others(void) {
    (void)prctl(PR_SET_DUMPABLE, 0, 0, 0, 0);
}

/* --- Sockets of message buses. None of these waits for the other side. --- */

/* Connects to the socket at `path`, which must be absolute: no abstract sockets. A bus whose
 * queue is full counts as not there. Returns the descriptor, or -1. */
int32_t bolts_lock_bus_connect(const char *path) {
    struct sockaddr_un addr;
    size_t len;
    int fd;
    if (!path || path[0] != '/') return -1;
    len = strlen(path);
    if (len >= sizeof addr.sun_path) return -1;
    memset(&addr, 0, sizeof addr);
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, path, len);
    fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/* Reads up to `cap` bytes. Returns how many, 0 if there are none yet, or -1 if the connection is
 * over. Descriptors that come along are closed by the kernel, because nothing asks for them. */
int64_t bolts_lock_bus_recv(int32_t fd, uint8_t *to, uint64_t cap) {
    ssize_t n;
    if (cap == 0) return 0;
    n = recv(fd, to, cap, MSG_DONTWAIT);
    if (n > 0) return n;
    return n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) ? 0 : -1;
}

/* Sends what the socket takes. Returns how much, 0 if it is full, or -1 if the connection is over. */
int64_t bolts_lock_bus_send(int32_t fd, const uint8_t *from, uint64_t len) {
    ssize_t n;
    if (len == 0) return 0;
    n = send(fd, from, len, MSG_DONTWAIT | MSG_NOSIGNAL);
    if (n >= 0) return n;
    return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ? 0 : -1;
}
