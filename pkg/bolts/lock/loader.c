/* Reads and decodes picture files outside of the lock process.
 *
 * bolts_lock_loader_start() forks a helper while the lock screen is still small: one thread, no
 * password, no Wayland connection, no GPU. For each picture the helper forks a child. That child
 * opens the file (which may hang), gives up everything but memory with seccomp, and returns to
 * Blood to decode. Pixels come back in shared memory. The helper stops a child that takes too
 * long, and only says that a picture is done when its child is gone, so nobody writes to the
 * pixels while the lock reads them.
 *
 *   lock  <- socket pair, one datagram each way ->  helper  -> one child per picture
 */
#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/openat2.h>
#include <linux/seccomp.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define LOADER_PATH_MAX 4096
#define LOADER_SIDE_MAX 8192
/* What decoding may allocate. The most is a wallpaper of 7680 by 4320, see loader_tests.blood. */
#define LOADER_MEMORY (320UL << 20)
/* Children that don't even die from SIGKILL, because a file system hangs. */
#define LOADER_STUCK_MAX 2

#if defined(__x86_64__)
#define LOADER_ARCH AUDIT_ARCH_X86_64
#elif defined(__aarch64__)
#define LOADER_ARCH AUDIT_ARCH_AARCH64
#else
#error "loader.c needs the audit architecture of this processor"
#endif

struct loader_request {
    uint32_t id;
    /* The result fits into this, or covers it if `cover` isn't 0. */
    uint32_t width;
    uint32_t height;
    uint32_t cover;
    uint32_t limit_ms;
    uint32_t path_len;
    uint64_t max_file;
    char path[LOADER_PATH_MAX];
};

struct loader_answer {
    uint32_t id;
    uint32_t width; /* 0 if there is no picture */
    uint32_t height;
};

/* Starts the shared memory. The pixels follow. */
struct loader_shared {
    uint32_t width;
    uint32_t height;
    uint8_t pixels[] __attribute__((aligned(16)));
};

/* Only used in children. */
static struct loader_shared *child_shared;
/* How many bytes of pixels fit into the shared memory. Set before the first fork. It isn't in there,
 * because a child may write anything into that. */
static uint64_t loader_room;

static int64_t loader_now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static int loader_seccomp(void) {
#define ALLOW(name) \
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_##name, 0, 1), BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)
    /* Memory that can't be executed. The flags are the third argument of both. */
#define ALLOW_DATA(name)                                                                      \
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_##name, 0, 4),                                   \
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[2])),           \
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, PROT_EXEC, 0, 1),                                \
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),                                  \
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)
    static const struct sock_filter rules[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, LOADER_ARCH, 1, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        ALLOW_DATA(mmap),
        ALLOW_DATA(mprotect),
        ALLOW(munmap),
        ALLOW(mremap),
        ALLOW(madvise),
        ALLOW(brk),
        ALLOW(futex),
        ALLOW(clock_gettime),
        ALLOW(getrandom),
        ALLOW(gettid),
        ALLOW(getpid),
        ALLOW(sched_yield),
        /* Harmless, and AddressSanitizer needs it. */
        ALLOW(sigaltstack),
        ALLOW(rt_sigprocmask),
        ALLOW(rt_sigreturn),
        ALLOW(exit),
        ALLOW(exit_group),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EPERM),
    };
#undef ALLOW
#undef ALLOW_DATA
    struct sock_fprog program = {sizeof rules / sizeof rules[0], (struct sock_filter *)(uintptr_t)rules};
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return -1;
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program);
}

static int loader_limit(int what, rlim_t most) {
    struct rlimit l = {most, most};
    return setrlimit(what, &l);
}

/* Limits what this process allocates from now on. RLIMIT_AS would also count what it already has. */
static int loader_limit_memory(uint64_t more) {
    unsigned long total, resident, shared, text, lib, data;
    FILE *f = fopen("/proc/self/statm", "re");
    int n;
    if (!f) return -1;
    n = fscanf(f, "%lu %lu %lu %lu %lu %lu", &total, &resident, &shared, &text, &lib, &data);
    fclose(f);
    if (n != 6) return -1;
    return loader_limit(RLIMIT_DATA, (rlim_t)data * (rlim_t)sysconf(_SC_PAGESIZE) + more);
}

/* Opens a regular file without opening anything else: a device or a pipe is only looked at with
 * O_PATH, which doesn't wake its driver. */
static int loader_open(const char *path, uint64_t max_file, uint64_t *size) {
    struct open_how how;
    struct stat st;
    struct statfs fs;
    char again[64];
    int fd, looked;

    memset(&how, 0, sizeof how);
    how.flags = O_PATH | O_CLOEXEC;
    /* Links in /proc lead to what other processes have open. */
    how.resolve = RESOLVE_NO_MAGICLINKS;
    looked = (int)syscall(SYS_openat2, AT_FDCWD, path, &how, sizeof how);
    if (looked < 0) return -1;
    if (fstat(looked, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 || (uint64_t)st.st_size > max_file ||
        fstatfs(looked, &fs) != 0 || fs.f_type == 0x9fa0 /* proc */ || fs.f_type == 0x62656572 /* sysfs */) {
        close(looked);
        return -1;
    }
    snprintf(again, sizeof again, "/proc/self/fd/%d", looked);
    fd = open(again, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    close(looked);
    *size = (uint64_t)st.st_size;
    return fd;
}

/* Reads the file into new memory. It may shrink or grow meanwhile, so it isn't mapped. */
static uint8_t *loader_read(const struct loader_request *req, uint64_t *len) {
    uint64_t size = 0, got = 0;
    uint8_t *bytes;
    int fd = loader_open(req->path, req->max_file, &size);
    if (fd < 0) return NULL;
    bytes = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    while (bytes != MAP_FAILED && got < size) {
        ssize_t n = read(fd, bytes + got, size - got);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        got += (uint64_t)n;
    }
    close(fd);
    if (bytes == MAP_FAILED || got == 0) return NULL;
    *len = got;
    return bytes;
}

static void loader_close_from(unsigned int first) {
    if (syscall(SYS_close_range, first, ~0U, 0U) != 0) _exit(1);
}

/* The child for one picture. On return, it can do nothing but compute. */
static void loader_child(const struct loader_request *req, struct loader_shared *shared, uint64_t *job, pid_t helper) {
    uint64_t len = 0;
    uint8_t *bytes;
    /* Without the socket it can't answer in the helper's name. */
    loader_close_from(3);
    if (prctl(PR_SET_PDEATHSIG, SIGKILL) != 0 || getppid() != helper) _exit(1);
    (void)setpriority(PRIO_PROCESS, 0, 10);
    if (loader_limit_memory(LOADER_MEMORY + req->max_file) != 0 || loader_limit(RLIMIT_CORE, 0) != 0 ||
        loader_limit(RLIMIT_FSIZE, 0) != 0 || loader_limit(RLIMIT_CPU, req->limit_ms / 1000 + 1) != 0) _exit(1);
    bytes = loader_read(req, &len);
    if (!bytes || loader_limit(RLIMIT_NOFILE, 0) != 0 || loader_seccomp() != 0) _exit(1);
    child_shared = shared;
    job[0] = (uint64_t)(uintptr_t)bytes;
    job[1] = len;
    job[2] = req->width;
    job[3] = req->height;
    job[4] = req->cover;
    job[5] = loader_room / 4;
}

/* Waits for a child, at most until `until`. Returns whether it ended well, or -1 if it is still
 * there after SIGKILL. */
static int loader_supervise(pid_t pid, int sock, int64_t until) {
    int status = 0;
    int pidfd = (int)syscall(SYS_pidfd_open, pid, 0);
    while (pidfd >= 0) {
        struct pollfd fds[2] = {{pidfd, POLLIN, 0}, {sock, 0, 0}};
        int64_t left = until - loader_now_ms();
        int n = left > 0 ? poll(fds, 2, (int)left) : 0;
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0 || fds[0].revents) break;
        /* The lock is gone. */
        kill(pid, SIGKILL);
        _exit(0);
    }
    if (pidfd >= 0) close(pidfd);
    if (waitpid(pid, &status, WNOHANG) == pid) return WIFEXITED(status) && WEXITSTATUS(status) == 0;
    kill(pid, SIGKILL);
    for (int i = 0; i < 40; i++) {
        struct timespec nap = {0, 5 * 1000 * 1000};
        if (waitpid(pid, &status, WNOHANG) == pid) return 0;
        nanosleep(&nap, NULL);
    }
    return -1;
}

static void loader_helper(int sock, struct loader_shared *shared, uint64_t *job) {
    static struct loader_request req;
    struct loader_answer answer;
    int stuck = 0;

    /* The one descriptor it keeps is the socket. Others, such as the one for --ready-fd, must
     * close when the lock closes them. The first step matters if the lock has no stdin. */
    sock = fcntl(sock, F_DUPFD_CLOEXEC, 4);
    int null = open("/dev/null", O_RDWR | O_CLOEXEC);
    if (null < 0 || dup2(null, 0) < 0 || dup2(null, 1) < 0 || dup2(null, 2) < 0) _exit(1);
    if (sock < 0 || dup2(sock, 3) != 3) _exit(1);
    sock = 3;
    loader_close_from(4);
    (void)prctl(PR_SET_NAME, "bolts-pictures");
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) _exit(1);
    /* If memory runs out, a picture goes before the lock does. */
    int oom = open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
    if (oom >= 0) {
        ssize_t ignored = write(oom, "1000", 4);
        (void)ignored;
        close(oom);
    }

    for (;;) {
        ssize_t n = recv(sock, &req, sizeof req, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) _exit(0);
        if ((size_t)n < offsetof(struct loader_request, path) || req.path_len >= LOADER_PATH_MAX ||
            (size_t)n != offsetof(struct loader_request, path) + req.path_len) _exit(1);
        req.path[req.path_len] = '\0';
        shared->width = 0;
        shared->height = 0;

        int64_t until = loader_now_ms() + req.limit_ms;
        pid_t helper = getpid();
        pid_t pid = fork();
        if (pid == 0) {
            loader_child(&req, shared, job, helper);
            return;
        }
        memset(&answer, 0, sizeof answer);
        answer.id = req.id;
        int ended = pid > 0 ? loader_supervise(pid, sock, until) : 0;
        if (ended < 0) stuck++;
        uint32_t most_w = req.cover ? LOADER_SIDE_MAX : req.width, most_h = req.cover ? LOADER_SIDE_MAX : req.height;
        if (ended == 1 && shared->width > 0 && shared->height > 0 && shared->width <= most_w && shared->height <= most_h) {
            answer.width = shared->width;
            answer.height = shared->height;
        }
        if (send(sock, &answer, sizeof answer, MSG_NOSIGNAL) != (ssize_t)sizeof answer) _exit(0);
        if (stuck >= LOADER_STUCK_MAX) _exit(1);
        /* One that hung before may be gone by now. */
        while (waitpid(-1, NULL, WNOHANG) > 0) {
            if (stuck > 0) stuck--;
        }
    }
}

/* Starts the helper. Call it before anything secret is in memory and before other threads run.
 *
 * Returns 1 in the lock, with `out` = socket, process id, address and size of the shared memory.
 * Returns 0 in the child for a picture, with `out` = address and length of the file, width and
 * height wanted, whether to cover them, and the most pixels. That child must call bolts_lock_loader_done(). Returns -1 on failure. */
int32_t bolts_lock_loader_start(uint64_t room, uint64_t *out) {
    int pair[2];
    struct loader_shared *shared;
    uint64_t size = sizeof *shared + room;
    pid_t pid;

    if (!out || room == 0 || room > (1UL << 30)) return -1;
    if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair) != 0) return -1;
    shared = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (shared == MAP_FAILED) {
        close(pair[0]);
        close(pair[1]);
        return -1;
    }
    loader_room = room;
    pid = fork();
    if (pid == 0) {
        loader_helper(pair[1], shared, out);
        return 0;
    }
    close(pair[1]);
    if (pid < 0) {
        close(pair[0]);
        munmap(shared, size);
        return -1;
    }
    out[0] = (uint64_t)pair[0];
    out[1] = (uint64_t)pid;
    out[2] = (uint64_t)(uintptr_t)shared;
    out[3] = size;
    return 1;
}

/* In the child for a picture: hands over the pixels, and ends. No pixels means no picture. */
void bolts_lock_loader_done(const uint8_t *pixels, uint64_t len, uint32_t width, uint32_t height) {
    struct loader_shared *to = child_shared;
    if (!to || !pixels || width == 0 || height == 0 || width > LOADER_SIDE_MAX || height > LOADER_SIDE_MAX ||
        len != (uint64_t)width * height * 4 || len > loader_room) _exit(1);
    memcpy(to->pixels, pixels, len);
    to->width = width;
    to->height = height;
    _exit(0);
}

/* Asks for a picture. Returns 1, or -1 if the helper is gone or busy. Never blocks. */
int32_t bolts_lock_loader_ask(int32_t sock, uint32_t id, const uint8_t *path, uint64_t path_len, uint32_t width,
                              uint32_t height, uint32_t cover, uint64_t max_file, uint32_t limit_ms) {
    struct loader_request req;
    size_t size = offsetof(struct loader_request, path) + path_len;
    if (path_len == 0 || path_len >= LOADER_PATH_MAX || memchr(path, 0, path_len) != NULL) return -1;
    memset(&req, 0, offsetof(struct loader_request, path));
    req.id = id;
    req.width = width;
    req.height = height;
    req.cover = cover;
    req.limit_ms = limit_ms;
    req.path_len = (uint32_t)path_len;
    req.max_file = max_file;
    memcpy(req.path, path, path_len);
    return send(sock, &req, size, MSG_NOSIGNAL | MSG_DONTWAIT) == (ssize_t)size ? 1 : -1;
}

/* Takes an answer: `out` = id, width and height. Returns 1, 0 if there is none yet, or -1 if the
 * helper is gone. Never blocks. */
int32_t bolts_lock_loader_answer(int32_t sock, uint32_t *out) {
    struct loader_answer answer;
    ssize_t n = recv(sock, &answer, sizeof answer, MSG_DONTWAIT);
    if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) return 0;
    if (n != (ssize_t)sizeof answer) return -1;
    out[0] = answer.id;
    out[1] = answer.width;
    out[2] = answer.height;
    return 1;
}

/* Copies `len` bytes of pixels, and gives the shared memory back to the system until the next
 * picture. */
int32_t bolts_lock_loader_pixels(uint64_t address, uint64_t size, uint8_t *to, uint64_t len) {
    struct loader_shared *shared = (struct loader_shared *)(uintptr_t)address;
    if (!shared || !to || size < sizeof *shared || len > size - sizeof *shared) return -1;
    memcpy(to, shared->pixels, len);
    (void)madvise(shared, size, MADV_REMOVE);
    return 1;
}

/* Kills the helper, and with it the child it may have. Waits 100 ms at most. */
void bolts_lock_loader_stop(int32_t sock, int64_t pid, uint64_t address, uint64_t size) {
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
