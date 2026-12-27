/* Runs the user's own lock screen outside of the lock process.
 *
 * bolts_lock_artist_start() forks a helper while the lock screen is still small: one thread, no
 * password, no Wayland connection, no GPU. The helper loads the user's library and draws with it.
 * Whatever goes wrong in there, from a crash to a loop that never ends, the lock only has to kill it.
 *
 *   lock  <- socket pair, one datagram each way ->  helper
 *
 * The data itself is in shared memory: first what the lock says, then what the helper answers. */
#define _GNU_SOURCE

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

/* What the lock gets besides an ABI number or a length. The same numbers are in custom.blood. */
#define ARTIST_DEAD (-1)
#define ARTIST_LATE (-2)
#define ARTIST_TRAP (-3)
#define ARTIST_BAD (-4)

/* Far more than a screen needs. A loop that allocates ends here, before it slows down the computer. */
#define ARTIST_MEMORY (1UL << 30)

enum { ARTIST_LOAD = 1, ARTIST_DRAW = 2 };

struct artist_job {
    uint32_t what;
    uint32_t len;
};

typedef uint64_t (*draw_fn)(uint64_t, uint64_t, uint64_t, uint64_t);
typedef uint64_t (*abi_fn)(void);
typedef int32_t (*trap_fn)(void);

static draw_fn artist_draw;
static trap_fn artist_trap;

static int64_t artist_now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static void artist_close_from(int first) {
#ifdef SYS_close_range
    if (syscall(SYS_close_range, (unsigned int)first, ~0U, 0U) == 0) return;
#endif
    for (int fd = first; fd < 65536; fd++) close(fd);
}

/* Opens `name` in `dir`: a private 0700 folder of ours, and in it a regular file that nobody else can
 * write to or has another name for. What was checked is what gets loaded, by its descriptor. */
static void *artist_open(const char *dir, const char *name) {
    struct stat st;
    uid_t me = geteuid();
    char path[64];
    int in, file;
    void *library;

    if (!*name || strchr(name, '/')) return NULL;
    in = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (in < 0) return NULL;
    if (fstat(in, &st) != 0 || st.st_uid != me || (st.st_mode & 0077) != 0) {
        close(in);
        return NULL;
    }
    file = openat(in, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    close(in);
    if (file < 0) return NULL;
    if (fstat(file, &st) != 0 || !S_ISREG(st.st_mode) || st.st_uid != me || (st.st_mode & (S_IWGRP | S_IWOTH)) != 0 ||
        st.st_nlink != 1) {
        close(file);
        return NULL;
    }
    snprintf(path, sizeof path, "/proc/self/fd/%d", file);
    library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    close(file);
    return library;
}

/* `in` has the folder and the name, both with a NUL after them. Returns the ABI number. If it can't be
 * loaded, `out` says why, with a NUL after it. */
static int64_t artist_load(const uint8_t *in, uint32_t len, uint8_t *out, uint64_t room) {
    const char *dir = (const char *)in;
    const uint8_t *end = len > 0 && in[len - 1] == 0 ? memchr(in, 0, len) : NULL;
    abi_fn abi;
    uint64_t version;

    if (!end || end == in + len - 1) return ARTIST_BAD;
    (void)dlerror();
    void *library = artist_open(dir, (const char *)end + 1);
    if (!library) {
        const char *why = dlerror();
        snprintf((char *)out, room, "%s", why ? why : "not a private file of ours");
        return ARTIST_BAD;
    }
    abi = (abi_fn)(uintptr_t)dlsym(library, "bolts_lock_abi");
    artist_draw = (draw_fn)(uintptr_t)dlsym(library, "bolts_lock_draw");
    artist_trap = (trap_fn)(uintptr_t)dlsym(library, "blood_cdylib_last_trap");
    if (!abi || !artist_draw || !artist_trap) {
        artist_draw = NULL;
        snprintf((char *)out, room, "not a custom lock");
        return ARTIST_BAD;
    }
    version = abi();
    if (artist_trap() != 0) return ARTIST_TRAP;
    return version > INT64_MAX ? ARTIST_BAD : (int64_t)version;
}

extern void __asan_init(void) __attribute__((weak));

static _Noreturn void artist(int sock, pid_t lock, uint8_t *in, uint64_t in_room, uint8_t *out, uint64_t out_room) {
    const int back_to_normal[] = {SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS, SIGPIPE, SIGCHLD, SIGTERM};
    struct artist_job job;

    /* It must not outlive the lock, even in a loop that never ends. */
    if (prctl(PR_SET_PDEATHSIG, SIGKILL) != 0 || getppid() != lock) _exit(1);
    /* It keeps the socket and stderr, where Blood says what went wrong. Others, such as the one for
     * --ready-fd, must close when the lock closes them. */
    sock = fcntl(sock, F_DUPFD_CLOEXEC, 4);
    int null = open("/dev/null", O_RDWR | O_CLOEXEC);
    if (sock < 0 || null < 0 || dup2(null, 0) < 0 || dup2(null, 1) < 0) _exit(1);
    if (fcntl(2, F_GETFD) < 0 && dup2(null, 2) < 0) _exit(1);
    if (dup3(sock, 3, O_CLOEXEC) != 3) _exit(1);
    sock = 3;
    artist_close_from(4);
    (void)prctl(PR_SET_NAME, "bolts-lock-draw");
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) _exit(1);
    for (size_t i = 0; i < sizeof back_to_normal / sizeof *back_to_normal; i++) signal(back_to_normal[i], SIG_DFL);
    struct rlimit none = {0, 0}, most = {ARTIST_MEMORY, ARTIST_MEMORY};
    (void)setrlimit(RLIMIT_CORE, &none);
    /* AddressSanitizer reserves far more than it uses. */
    if (!__asan_init) (void)setrlimit(RLIMIT_DATA, &most);
    /* If memory runs out, this goes before the lock does. */
    int oom = open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
    if (oom >= 0) {
        ssize_t ignored = write(oom, "1000", 4);
        (void)ignored;
        close(oom);
    }

    for (;;) {
        int64_t result = ARTIST_BAD;
        ssize_t n = recv(sock, &job, sizeof job, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n != (ssize_t)sizeof job) _exit(0);
        if (job.len <= in_room) {
            if (job.what == ARTIST_LOAD && !artist_draw) result = artist_load(in, job.len, out, out_room);
            if (job.what == ARTIST_DRAW && artist_draw) {
                uint64_t len = artist_draw((uint64_t)(uintptr_t)in, job.len, (uint64_t)(uintptr_t)out, out_room);
                if (artist_trap() != 0) result = ARTIST_TRAP;
                else if (len <= out_room) result = (int64_t)len;
            }
        }
        if (send(sock, &result, sizeof result, MSG_NOSIGNAL) != (ssize_t)sizeof result) _exit(0);
    }
}

/* Starts the helper. Call it before anything secret is in memory and before other threads run.
 * Returns 1, with `out` = socket, process id, and address of the shared memory, or -1. */
int32_t bolts_lock_artist_start(uint64_t in_room, uint64_t out_room, uint64_t *out) {
    int pair[2];
    uint64_t size = in_room + out_room;
    pid_t lock = getpid(), pid;
    uint8_t *shared;

    if (!out || in_room == 0 || out_room == 0 || in_room > (1UL << 24) || out_room > (1UL << 24)) return -1;
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair) != 0) return -1;
    shared = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (shared == MAP_FAILED) {
        close(pair[0]);
        close(pair[1]);
        return -1;
    }
    pid = fork();
    if (pid == 0) artist(pair[1], lock, shared, in_room, shared + in_room, out_room);
    close(pair[1]);
    if (pid < 0) {
        close(pair[0]);
        munmap(shared, size);
        return -1;
    }
    /* Not for other processes that we start later. */
    (void)madvise(shared, size, MADV_DONTFORK);
    out[0] = (uint64_t)pair[0];
    out[1] = (uint64_t)pid;
    out[2] = (uint64_t)(uintptr_t)shared;
    return 1;
}

/* Has the helper do `what` with the `len` bytes that are in the shared memory, and waits for it, but no
 * longer than `limit_ms`. Returns its result, ARTIST_DEAD or ARTIST_LATE. After anything negative it has
 * to be stopped, because an answer that comes later would count for the next question. */
int64_t bolts_lock_artist_ask(int32_t sock, uint32_t what, uint64_t len, uint32_t limit_ms) {
    struct artist_job job = {what, (uint32_t)len};
    int64_t until = artist_now_ms() + limit_ms, result;

    if (sock < 0 || len > UINT32_MAX) return ARTIST_BAD;
    if (send(sock, &job, sizeof job, MSG_NOSIGNAL | MSG_DONTWAIT) != (ssize_t)sizeof job) return ARTIST_DEAD;
    for (;;) {
        int64_t left = until - artist_now_ms();
        struct pollfd p = {sock, POLLIN, 0};
        if (left <= 0) return ARTIST_LATE;
        if (poll(&p, 1, (int)left) <= 0) continue;
        ssize_t n = recv(sock, &result, sizeof result, MSG_DONTWAIT);
        if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) continue;
        return n == (ssize_t)sizeof result ? result : ARTIST_DEAD;
    }
}

/* Ends the helper, whatever it is doing. Takes 100 ms at most. */
void bolts_lock_artist_stop(int32_t sock, int64_t pid, uint64_t address, uint64_t size) {
    if (sock >= 0) close(sock);
    if (address) munmap((void *)(uintptr_t)address, size);
    if (pid <= 0) return;
    kill((pid_t)pid, SIGKILL);
    for (int i = 0; i < 100; i++) {
        struct timespec nap = {0, 1000 * 1000};
        if (waitpid((pid_t)pid, NULL, WNOHANG) != 0) return;
        nanosleep(&nap, NULL);
    }
}
