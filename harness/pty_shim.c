// pty_shim.c — venule staged-PTY harness shim (P5).
//
// Port of harness/pty_harness.py: the event loop, scheduling, logging and
// raw capture live in Blood (harness/pty_harness.blood); this shim exposes
// only the OS primitives Blood 0.0.25's stdlib lacks for a staged PTY run
// (PROGRESS.md "Blood gaps": no PTY API, no poll-on-arbitrary-fd):
//
//   venule_harness_spawn(rows, cols, argv_blob, blob_len)
//       posix_openpt/grantpt/unlockpt, TIOCSWINSZ on the master BEFORE the
//       fork (removes the Python post-fork race), fork, setsid + TIOCSCTTY +
//       dup2 x3 in the child, execvp. Returns (master << 32) | pid, or -1.
//       argv_blob is NUL-separated argv with a final NUL appended.
//   venule_harness_set_winsize(master, rows, cols) -> 0 / -1   (TIOCSWINSZ)
//   venule_harness_kill(pid, sig) -> 0 / -1
//   venule_harness_write(fd, data, len) -> bytes written / -1
//       (the PTY master and the log/raw capture fds; plain write(2),
//       EINTR retried)
//   venule_harness_close(fd) -> 0 / -1
//   venule_harness_read(master, buf, cap, timeout_ms)
//       poll(POLLIN, timeout) + one read: >0 bytes, 0 timeout-or-EOF,
//       -1 error (EIO once the slave side is gone, mirroring Python's
//       OSError break). EINTR is retried inside.
//   venule_harness_reap(pid, blocking)
//       waitpid WNOHANG (blocking=0) or blocking (blocking=1, EINTR
//       retried). -1 = not reaped yet / ECHILD / error. Otherwise packed:
//       (1<<32)|exit_code, (2<<32)|signal, (3<<32) = stopped (Python's
//       WIFEXITED/WIFSIGNALED neither branch, i.e. its "None" path).
//
// Adapted from terminal-probe/pty_probe.c (openpt/setsid/TIOCSCTTY/dup2
// pattern) and client/host_term.c (poll/read, unbuffered write patterns).
// macOS arm64 only, like the rest of the repo.

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

long long venule_harness_spawn(int rows, int cols, const char *argv_blob, size_t blob_len) {
    if (blob_len == 0 || argv_blob[0] == '\0') return -1;
    // Count the NUL-separated argv segments, then build the argv array.
    int argc = 0;
    for (size_t i = 0; i < blob_len;) {
        argc++;
        while (i < blob_len && argv_blob[i] != '\0') i++;
        i++;
    }
    char **argv = (char **)malloc(sizeof(char *) * (size_t)(argc + 1));
    if (argv == NULL) return -1;
    int n = 0;
    for (size_t i = 0; i < blob_len;) {
        argv[n++] = (char *)(argv_blob + i);
        while (i < blob_len && argv_blob[i] != '\0') i++;
        i++;
    }
    argv[n] = NULL;

    int master = posix_openpt(O_RDWR | O_NOCTTY);
    if (master < 0) { free(argv); return -1; }
    if (grantpt(master) != 0 || unlockpt(master) != 0) { close(master); free(argv); return -1; }
    char *slave = ptsname(master);
    struct winsize ws;
    ws.ws_row = (unsigned short)rows;
    ws.ws_col = (unsigned short)cols;
    ws.ws_xpixel = 0;
    ws.ws_ypixel = 0;
    ioctl(master, TIOCSWINSZ, &ws); // best-effort pre-fork; macOS only accepts
                                    // TIOCSWINSZ on the master once the slave
                                    // has been opened, so the harness also
                                    // sets the size post-fork (Python parity).
    pid_t pid = fork();
    if (pid == 0) {
        setsid();
        int s = open(slave, O_RDWR);
        if (s >= 0) {
            ioctl(s, TIOCSCTTY, 0);
            // Set the grid on the slave now that it is open: macOS only
            // honours TIOCSWINSZ once the slave exists, and the parent's
            // post-fork set races this open. Without it a child that queries
            // its size immediately (e.g. herdr/crossterm) reads 0x0 and
            // refuses to attach. Best-effort; the parent re-asserts on resize.
            ioctl(s, TIOCSWINSZ, &ws);
            dup2(s, 0);
            dup2(s, 1);
            dup2(s, 2);
            if (s > 2) close(s);
        }
        close(master); // the parent keeps the master; the child needs no copy
        // Normalize inherited signal state before exec (Python's child
        // inherits CPython's near-default dispositions; the Blood runtime
        // may differ). Unblock everything (mask bits are BLOCKED signals:
        // sigfillset+SIG_UNBLOCK is the unblock-all idiom — sigfillset+
        // SIG_SETMASK would block all, verified empirically on macOS) and
        // restore defaults for the signals a PTY child should see defaulted.
        // The client re-installs its own SIGWINCH handler in term_init.
        sigset_t all;
        sigfillset(&all);
        sigprocmask(SIG_UNBLOCK, &all, NULL);
        struct sigaction dfl;
        memset(&dfl, 0, sizeof(dfl));
        dfl.sa_handler = SIG_DFL;
        sigemptyset(&dfl.sa_mask);
        static const int reset_sigs[] = { SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGALRM, SIGTERM, SIGCHLD };
        for (size_t i = 0; i < sizeof(reset_sigs) / sizeof(reset_sigs[0]); i++) {
            sigaction(reset_sigs[i], &dfl, NULL);
        }
        execvp(argv[0], argv);
        _exit(127);
    }
    free(argv);
    if (pid < 0) { close(master); return -1; }
    return ((long long)master << 32) | (long long)(pid & 0x7fffffff);
}

int venule_harness_set_winsize(int master, int rows, int cols) {
    struct winsize ws;
    ws.ws_row = (unsigned short)rows;
    ws.ws_col = (unsigned short)cols;
    ws.ws_xpixel = 0;
    ws.ws_ypixel = 0;
    return ioctl(master, TIOCSWINSZ, &ws) == 0 ? 0 : -1;
}

int venule_harness_kill(int pid, int sig) {
    return kill((pid_t)pid, sig) == 0 ? 0 : -1; // ESRCH -> -1 (Python's ProcessLookupError pass)
}

int venule_harness_close(int fd) {
    return close(fd) == 0 ? 0 : -1;
}

long long venule_harness_write(int master, const char *data, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(master, data + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return (long long)len;
}

long long venule_harness_read(int master, unsigned char *buf, size_t cap, int timeout_ms) {
    struct pollfd p;
    p.fd = master;
    p.events = POLLIN;
    p.revents = 0;
    int r;
    do {
        r = poll(&p, 1, timeout_ms);
    } while (r < 0 && errno == EINTR);
    if (r < 0) return -1;
    if (r == 0) return 0; // timeout
    if ((p.revents & (POLLERR | POLLNVAL)) != 0) return -1;
    ssize_t n = read(master, buf, cap);
    if (n < 0) return -1; // EIO once the slave side is gone (Python's OSError break)
    return (long long)n;  // 0 = slave side closed (Python's empty-read break)
}

long long venule_harness_reap(int pid, int blocking) {
    int status = 0;
    pid_t r;
    do {
        r = waitpid((pid_t)pid, &status, blocking ? 0 : WNOHANG);
    } while (r < 0 && errno == EINTR);
    if (r <= 0) return -1; // WNOHANG: not reaped yet; blocking: ECHILD/error
    if (WIFEXITED(status)) return (1LL << 32) | (long long)WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return (2LL << 32) | (long long)WTERMSIG(status);
    return 3LL << 32; // stopped: mirrors Python leaving exit_code None
}