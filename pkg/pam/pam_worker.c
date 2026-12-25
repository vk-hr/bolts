#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <security/pam_appl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#define BOLTS_PAM_MAX_SERVICE_LEN 64
#define BOLTS_PAM_MAX_USER_LEN 256
#define BOLTS_PAM_MAX_PASSWORD_LEN 4096
#define BOLTS_PAM_MAX_PATH_LEN 4096

#define BOLTS_PAM_RES_NONE 0
#define BOLTS_PAM_RES_OK 1
#define BOLTS_PAM_RES_DENIED 2
#define BOLTS_PAM_RES_ERROR 3

typedef struct bolts_pam_auth {
    int pipe_read;
    int pipe_write;
    pthread_t thread;
    int in_flight;
    int result_kind;
    int result_code;
    char *service;
    char *user;
    char *password;
    size_t password_len;
    int conv_used;
} bolts_pam_auth;

void bolts_pam_wipe(void *ptr, size_t len) {
    if (ptr != NULL && len > 0) {
        explicit_bzero(ptr, len);
    }
}

static void wipe_and_free_password(bolts_pam_auth *auth) {
    if (auth->password != NULL) {
        explicit_bzero(auth->password, auth->password_len + 1);
        free(auth->password);
        auth->password = NULL;
    }
    auth->password_len = 0;
}

static void free_credentials(bolts_pam_auth *auth) {
    wipe_and_free_password(auth);
    if (auth->service != NULL) {
        free(auth->service);
        auth->service = NULL;
    }
    if (auth->user != NULL) {
        free(auth->user);
        auth->user = NULL;
    }
    auth->conv_used = 0;
}

static void close_pipes(bolts_pam_auth *auth) {
    if (auth->pipe_read >= 0) {
        close(auth->pipe_read);
        auth->pipe_read = -1;
    }
    if (auth->pipe_write >= 0) {
        close(auth->pipe_write);
        auth->pipe_write = -1;
    }
}

static int is_valid_service_name(const char *service, size_t len) {
    if (service == NULL || len == 0 || len > BOLTS_PAM_MAX_SERVICE_LEN) {
        return 0;
    }
    if (len == 1 && service[0] == '.') {
        return 0;
    }
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)service[i];
        if (c < 0x21 || c > 0x7e || c == '/') {
            return 0;
        }
        if (c == '.' && i + 1 < len && service[i + 1] == '.') {
            return 0;
        }
    }
    return 1;
}

static int is_valid_user_name(const char *user, size_t len) {
    if (user == NULL || len == 0 || len > BOLTS_PAM_MAX_USER_LEN) {
        return 0;
    }
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)user[i];
        if (c == '\0' || c < 0x20 || c == 0x7f) {
            return 0;
        }
    }
    return 1;
}

int32_t bolts_pam_file_is_regular(
    const uint8_t *dir,
    size_t dir_len,
    const uint8_t *service,
    size_t service_len
) {
    if (dir == NULL || dir_len == 0) {
        return 0;
    }
    if (!is_valid_service_name((const char *)service, service_len)) {
        return 0;
    }
    if (memchr(dir, '\0', dir_len) != NULL) {
        return 0;
    }
    if (dir_len >= BOLTS_PAM_MAX_PATH_LEN || dir_len + 1 + service_len + 1 > BOLTS_PAM_MAX_PATH_LEN) {
        return 0;
    }

    char path[BOLTS_PAM_MAX_PATH_LEN];
    memcpy(path, dir, dir_len);
    size_t pos = dir_len;
    if (path[pos - 1] != '/') {
        path[pos++] = '/';
    }
    memcpy(path + pos, service, service_len);
    pos += service_len;
    path[pos] = '\0';

    struct stat st;
    if (stat(path, &st) != 0) {
        return 0;
    }
    return (S_ISREG(st.st_mode) && access(path, R_OK) == 0) ? 1 : 0;
}

int32_t bolts_pam_current_user(uint8_t *out_buf, size_t out_cap) {
    if (out_buf == NULL || out_cap == 0) {
        return -1;
    }

    uid_t uid = getuid();
    long initial = sysconf(_SC_GETPW_R_SIZE_MAX);
    size_t buf_size = (initial >= 1024 && initial <= 65536) ? (size_t)initial : 4096;

    struct passwd pwd;
    struct passwd *result = NULL;
    char *buf = NULL;
    int rc = 0;

    for (;;) {
        buf = malloc(buf_size);
        if (buf == NULL) {
            return -1;
        }
        result = NULL;
        rc = getpwuid_r(uid, &pwd, buf, buf_size, &result);
        if (rc == ERANGE) {
            free(buf);
            buf = NULL;
            if (buf_size >= (1u << 20)) {
                return -1;
            }
            buf_size *= 2;
            continue;
        }
        break;
    }

    if (rc != 0 || result == NULL || result->pw_name == NULL || result->pw_name[0] == '\0') {
        free(buf);
        return -1;
    }

    size_t name_len = strlen(result->pw_name);
    if (name_len > out_cap || name_len > (size_t)INT32_MAX) {
        free(buf);
        return -1;
    }

    memcpy(out_buf, result->pw_name, name_len);
    free(buf);
    return (int32_t)name_len;
}

static void free_pam_responses(struct pam_response *reply, int count) {
    if (reply == NULL) {
        return;
    }
    for (int i = 0; i < count; i++) {
        if (reply[i].resp != NULL) {
            explicit_bzero(reply[i].resp, strlen(reply[i].resp));
            free(reply[i].resp);
            reply[i].resp = NULL;
        }
    }
    free(reply);
}

static int pam_conv_fn(
    int num_msg,
    const struct pam_message **msg,
    struct pam_response **resp,
    void *appdata_ptr
) {
    if (num_msg <= 0 || num_msg > PAM_MAX_NUM_MSG || msg == NULL || resp == NULL || appdata_ptr == NULL) {
        return PAM_CONV_ERR;
    }

    bolts_pam_auth *auth = (bolts_pam_auth *)appdata_ptr;
    struct pam_response *reply = calloc((size_t)num_msg, sizeof(struct pam_response));
    if (reply == NULL) {
        return PAM_BUF_ERR;
    }

    for (int i = 0; i < num_msg; i++) {
        if (msg[i] == NULL) {
            free_pam_responses(reply, i);
            *resp = NULL;
            return PAM_CONV_ERR;
        }

        switch (msg[i]->msg_style) {
            case PAM_PROMPT_ECHO_OFF: {
                if (auth->conv_used != 0 || auth->password == NULL) {
                    free_pam_responses(reply, i);
                    *resp = NULL;
                    return PAM_CONV_ERR;
                }
                auth->conv_used = 1;
                size_t pw_len = auth->password_len;
                char *pw_copy = malloc(pw_len + 1);
                if (pw_copy == NULL) {
                    free_pam_responses(reply, i);
                    *resp = NULL;
                    return PAM_BUF_ERR;
                }
                if (pw_len > 0) {
                    memcpy(pw_copy, auth->password, pw_len);
                }
                pw_copy[pw_len] = '\0';
                reply[i].resp = pw_copy;
                reply[i].resp_retcode = 0;
                break;
            }
            case PAM_TEXT_INFO:
            case PAM_ERROR_MSG:
                reply[i].resp = NULL;
                reply[i].resp_retcode = 0;
                break;
            default:
                free_pam_responses(reply, i);
                *resp = NULL;
                return PAM_CONV_ERR;
        }
    }

    *resp = reply;
    return PAM_SUCCESS;
}

static int classify_pam_code(int rc) {
    switch (rc) {
        case PAM_SUCCESS:
            return BOLTS_PAM_RES_OK;
        case PAM_AUTH_ERR:
        case PAM_USER_UNKNOWN:
        case PAM_MAXTRIES:
        case PAM_CRED_INSUFFICIENT:
        case PAM_AUTHINFO_UNAVAIL:
        case PAM_ACCT_EXPIRED:
        case PAM_AUTHTOK_EXPIRED:
        case PAM_NEW_AUTHTOK_REQD:
        case PAM_PERM_DENIED:
            return BOLTS_PAM_RES_DENIED;
        default:
            return BOLTS_PAM_RES_ERROR;
    }
}

static void *pam_worker_main(void *arg) {
    bolts_pam_auth *auth = (bolts_pam_auth *)arg;

    /* Defense in depth: block watchdog/alarm signals on the PAM worker thread. */
    sigset_t block_set;
    sigemptyset(&block_set);
    sigaddset(&block_set, SIGALRM);
#ifdef SIGRTMIN
    sigaddset(&block_set, SIGRTMIN);
#endif
    (void)pthread_sigmask(SIG_BLOCK, &block_set, NULL);

    struct pam_conv conv;
    conv.conv = pam_conv_fn;
    conv.appdata_ptr = auth;

    pam_handle_t *pamh = NULL;
    int rc = pam_start(auth->service, auth->user, &conv, &pamh);
    if (rc == PAM_SUCCESS) {
        rc = pam_authenticate(pamh, PAM_DISALLOW_NULL_AUTHTOK);
        wipe_and_free_password(auth);
        if (rc == PAM_SUCCESS) {
            rc = pam_acct_mgmt(pamh, PAM_DISALLOW_NULL_AUTHTOK);
        }
        pam_end(pamh, rc);
        pamh = NULL;
    }

    /* Guarantee password and credential buffers are wiped and freed on every exit path. */
    free_credentials(auth);

    auth->result_kind = classify_pam_code(rc);
    auth->result_code = (rc == PAM_SUCCESS) ? 0 : rc;

    uint8_t done = 1;
    ssize_t w;
    do {
        w = write(auth->pipe_write, &done, 1);
    } while (w < 0 && errno == EINTR);

    return NULL;
}

uint64_t bolts_pam_create(void) {
    bolts_pam_auth *auth = calloc(1, sizeof(bolts_pam_auth));
    if (auth == NULL) {
        return 0;
    }
    auth->pipe_read = -1;
    auth->pipe_write = -1;
    return (uint64_t)(uintptr_t)auth;
}

int32_t bolts_pam_start(
    uint64_t handle,
    const uint8_t *service,
    size_t service_len,
    const uint8_t *user,
    size_t user_len,
    const uint8_t *password,
    size_t password_len
) {
    if (handle == 0) {
        return 0;
    }
    bolts_pam_auth *auth = (bolts_pam_auth *)(uintptr_t)handle;

    if (auth->in_flight) {
        return 0;
    }
    if (!is_valid_service_name((const char *)service, service_len)) {
        return 0;
    }
    if (!is_valid_user_name((const char *)user, user_len)) {
        return 0;
    }
    if (password_len > BOLTS_PAM_MAX_PASSWORD_LEN) {
        return 0;
    }
    if (password_len > 0 && (password == NULL || memchr(password, '\0', password_len) != NULL)) {
        return 0;
    }

    int fds[2] = { -1, -1 };
    if (pipe2(fds, O_CLOEXEC | O_NONBLOCK) != 0) {
        return 0;
    }

    char *svc_copy = malloc(service_len + 1);
    char *usr_copy = malloc(user_len + 1);
    char *pw_copy = malloc(password_len + 1);
    if (svc_copy == NULL || usr_copy == NULL || pw_copy == NULL) {
        free(svc_copy);
        free(usr_copy);
        if (pw_copy != NULL) {
            explicit_bzero(pw_copy, password_len + 1);
            free(pw_copy);
        }
        close(fds[0]);
        close(fds[1]);
        return 0;
    }

    memcpy(svc_copy, service, service_len);
    svc_copy[service_len] = '\0';

    memcpy(usr_copy, user, user_len);
    usr_copy[user_len] = '\0';

    if (password_len > 0) {
        memcpy(pw_copy, password, password_len);
    }
    pw_copy[password_len] = '\0';

    auth->pipe_read = fds[0];
    auth->pipe_write = fds[1];
    auth->service = svc_copy;
    auth->user = usr_copy;
    auth->password = pw_copy;
    auth->password_len = password_len;
    auth->conv_used = 0;
    auth->result_kind = BOLTS_PAM_RES_NONE;
    auth->result_code = 0;

    int err = pthread_create(&auth->thread, NULL, pam_worker_main, auth);
    if (err != 0) {
        free_credentials(auth);
        close_pipes(auth);
        return 0;
    }

    auth->in_flight = 1;
    return 1;
}

int32_t bolts_pam_poll_fd(uint64_t handle) {
    if (handle == 0) {
        return -1;
    }
    bolts_pam_auth *auth = (bolts_pam_auth *)(uintptr_t)handle;
    if (!auth->in_flight) {
        return -1;
    }
    return (int32_t)auth->pipe_read;
}

int32_t bolts_pam_poll_result(uint64_t handle, int32_t *out_code) {
    if (out_code != NULL) {
        *out_code = 0;
    }
    if (handle == 0) {
        return BOLTS_PAM_RES_NONE;
    }
    bolts_pam_auth *auth = (bolts_pam_auth *)(uintptr_t)handle;
    if (!auth->in_flight || auth->pipe_read < 0) {
        return BOLTS_PAM_RES_NONE;
    }

    uint8_t byte = 0;
    ssize_t n;
    do {
        n = read(auth->pipe_read, &byte, 1);
    } while (n < 0 && errno == EINTR);

    if (n < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK) {
            return BOLTS_PAM_RES_NONE;
        }
        /* Unexpected read error; fall through to join and clean up. */
    }

    pthread_join(auth->thread, NULL);
    auth->in_flight = 0;
    close_pipes(auth);
    free_credentials(auth);

    int kind = auth->result_kind;
    int code = auth->result_code;
    auth->result_kind = BOLTS_PAM_RES_NONE;
    auth->result_code = 0;

    if (out_code != NULL) {
        *out_code = (int32_t)code;
    }
    return (int32_t)kind;
}

void bolts_pam_destroy(uint64_t handle) {
    if (handle == 0) {
        return;
    }
    bolts_pam_auth *auth = (bolts_pam_auth *)(uintptr_t)handle;
    if (auth->in_flight) {
        pthread_join(auth->thread, NULL);
        auth->in_flight = 0;
    }
    close_pipes(auth);
    free_credentials(auth);
    explicit_bzero(auth, sizeof(bolts_pam_auth));
    free(auth);
}

int32_t bolts_pam_wait_fd(int32_t fd, int32_t timeout_ms) {
    if (fd < 0) {
        return -1;
    }
    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int rc;
    do {
        rc = poll(&pfd, 1, timeout_ms);
    } while (rc < 0 && errno == EINTR);
    return (int32_t)rc;
}
