// host_term.c — venule host-terminal shim (P2).
//
// The herdr server holds the real PTYs; venule renders server pane screens
// to the user's terminal. Blood 0.0.25's stdlib has no raw-mode/resize/poll
// API (PROGRESS.md "Blood gaps"), so this shim exposes the host-terminal
// primitives the Blood main loop calls per tick:
//
//   venule_term_init         raw mode + SIGWINCH handler (idempotent)
//   venule_term_restore     tcsetattr back to the saved state (idempotent)
//   venule_term_poll_key    non-blocking key poll; doubles as the tick sleep
//   venule_term_resize_check 1 once per SIGWINCH since the last call
//   venule_term_size        packed (rows<<32)|cols, -1 if the ioctl fails
//   venule_term_write       unbuffered write to stdout (the render path)
//
// Adapted from terminal-probe/pty_probe.c WITHOUT the inner PTY/shell:
// tcgetattr/cfmakeraw/tcsetattr + restore, SIGWINCH handler, poll loop,
// size query are kept; posix_openpt/grantpt/fork/exec are not needed.
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t g_resized;
static struct termios g_saved;
static int g_inited;

static void venule_on_winch(int sig) { (void)sig; g_resized = 1; }

int venule_term_init(void) {
    if (g_inited) return 0;
    if (!isatty(STDIN_FILENO)) return 2;
    if (tcgetattr(STDIN_FILENO, &g_saved)) return 2;
    struct termios raw = g_saved;
    cfmakeraw(&raw);
    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)) return 3;
    // P6i item 2: bracketed paste — the host terminal then wraps pastes in
    // \x1b[200~ … \x1b[201~ so venule can forward them as one paste event
    // (herdr raw_input.rs:57-70). Best-effort; cleared in term_restore.
    (void)!write(STDOUT_FILENO, "\x1b[?2004h", 8);
    struct sigaction sa;
    sa.sa_handler = venule_on_winch;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = SA_RESTART;
    if (sigaction(SIGWINCH, &sa, NULL)) return 4;
    g_inited = 1;
    return 0;
}

int venule_term_restore(void) {
    if (!g_inited) return 0;
    g_inited = 0;
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &g_saved);
    // P6i item 2: leave bracketed paste mode.
    (void)!write(STDOUT_FILENO, "\x1b[?2004l", 8);
    return 0;
}

// Returns bytes read into buf (caller inspects), 0 on timeout/EINTR,
// -1 on read error.
int venule_term_poll_key(unsigned char *buf, size_t cap, int timeout_ms) {
    struct pollfd f;
    f.fd = STDIN_FILENO;
    f.events = POLLIN;
    f.revents = 0;
    int r = poll(&f, 1, timeout_ms);
    if (r < 0) return (errno == EINTR) ? 0 : -1;
    if (r == 0) return 0;
    ssize_t n = read(STDIN_FILENO, buf, cap);
    if (n < 0) return -1;
    return (int)n;
}

int venule_term_resize_check(void) {
    if (g_resized) { g_resized = 0; return 1; }
    return 0;
}

long long venule_term_size(void) {
    struct winsize ws;
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0 && ws.ws_row > 0 && ws.ws_col > 0) {
        return ((long long)ws.ws_row << 32) | (unsigned int)ws.ws_col;
    }
    return -1;
}

// Machine identity for the agent sidebar (P3a): the hostname of the host
// venule runs on. The herdr server holds the real machine; venule connects
// to the local server, so the local hostname is the server's machine label
// (verified against `hostname` in the P3a evidence note).
int venule_term_host(char *buf, size_t cap) {
    if (cap == 0) return -1;
    if (gethostname(buf, cap - 1) != 0) return -1;
    buf[cap - 1] = '\0';
    return (int)strlen(buf);
}

int venule_term_write(const char *data, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(STDOUT_FILENO, data + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return (int)len;
}