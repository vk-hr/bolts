/* What the lock screen needs from Linux and can't do in Blood: starting the compiler for a custom lock
 * screen, checking files and folders, keeping others out of its memory, and sockets that never wait. */
#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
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

#define SPAWN_MAX_ARGS 32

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
        signal(SIGPIPE, SIG_DFL);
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

/* From now on, writing to a pipe or socket that nobody reads fails instead of ending us. Whoever waits
 * for --ready-fd may give up before the screen is locked. */
void bolts_lock_ignore_broken_pipes(void) {
    signal(SIGPIPE, SIG_IGN);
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
