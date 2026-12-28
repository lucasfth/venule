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
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t g_resized;
static struct termios g_saved;
static int g_inited;
// P6j item 3: modifyOtherKeys was enabled at init (herdr's env gate);
// term_restore resets it only when it was on (terminal_setup.rs:691-694).
static int g_modify_other_keys;

static void venule_on_winch(int sig) { (void)sig; g_resized = 1; }

// P6j item 3: herdr's modifyOtherKeys host gate (input/model.rs:296-335):
// TMUX -> Mode2; WEZTERM_PANE / ALACRITTY_WINDOW_ID / TERM_PROGRAM=wezterm
// (case-insensitive) -> Mode1; otherwise none. getenv in C is the shim-
// native equivalent of herdr's std::env checks.
static int venule_env_set(const char *name) {
    const char *v = getenv(name);
    return v != NULL && v[0] != '\0';
}

static int venule_term_program_is_wezterm(void) {
    const char *v = getenv("TERM_PROGRAM");
    if (v == NULL) return 0;
    for (const char *p = v; *p != '\0'; p++) {
        char c = *p;
        if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
        if (c == 'w' || c == 'W') {
            const char *rest = "ezterm";
            for (int k = 0; k < 6; k++) {
                char r = rest[k];
                char q = p[1 + k];
                if (q >= 'A' && q <= 'Z') q = (char)(q + 32);
                if (q != r) return 0;
            }
            return p[6] == '\0';
        }
    }
    return 0;
}

int venule_term_init(void) {
    if (g_inited) return 0;
    if (!isatty(STDIN_FILENO)) return 2;
    if (tcgetattr(STDIN_FILENO, &g_saved)) return 2;
    struct termios raw = g_saved;
    cfmakeraw(&raw);
    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)) return 3;
    (void)!write(STDOUT_FILENO, "\x1b[?2004h", 8);
    // P6j item 3: kitty keyboard protocol — herdr pushes the ime-compatible
    // enhancement flags (DISAMBIGUATE_ESCAPE_CODES|REPORT_EVENT_TYPES|
    // REPORT_ALTERNATE_KEYS = 7) at setup (terminal_setup.rs:76-80,86;
    // input/model.rs:279-284 -> crossterm PushKeyboardEnhancementFlags ->
    // \x1b[>7u). The host then REPORTS kitty key sequences (explicit
    // modifiers, shifted alternates, event types) that keymaps.decode_keys
    // parses with herdr's parse.rs fidelity. Best-effort; popped in restore.
    (void)!write(STDOUT_FILENO, "\x1b[>7u", 5);
    // modifyOtherKeys for the hosts herdr gates on (model.rs:296-335).
    if (venule_env_set("TMUX")) {
        g_modify_other_keys = 2;
        (void)!write(STDOUT_FILENO, "\x1b[>4;2m", 7);
    } else if (venule_env_set("WEZTERM_PANE") || venule_env_set("ALACRITTY_WINDOW_ID")
        || venule_term_program_is_wezterm()) {
        g_modify_other_keys = 1;
        (void)!write(STDOUT_FILENO, "\x1b[>4;1m", 7);
    }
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
    // P6j item 3: pop the kitty keyboard enhancement stack entry and reset
    // modifyOtherKeys iff we enabled it (herdr terminal_setup.rs:685-700:
    // PopKeyboardEnhancementFlags -> \x1b[<1u; reset_modify_other_keys ->
    // \x1b[>4;0m).
    (void)!write(STDOUT_FILENO, "\x1b[<1u", 5);
    if (g_modify_other_keys != 0) {
        (void)!write(STDOUT_FILENO, "\x1b[>4;0m", 7);
        g_modify_other_keys = 0;
    }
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
// P10/UG12: the --remote ssh bridge (herdr remote/attach.rs:3050-3070
// parity: "ssh -T <target> herdr remote-client-bridge" with piped stdio).
// venule dups a socketpair into the child's stdin/stdout and returns the
// parent end as the endpoint fd — a real stream socket, so the endpoint
// codec (std.sys.Net) works unchanged; no copy thread (venule's loop is
// single-threaded). Divergences (DESIGN-p10 §3.4): stderr goes to
// /dev/null (herdr inherits it into its own stderr). Returns -1 on
// failure; the child exits on stdin EOF when venule closes the socket.
int venule_term_ssh_bridge(const char *target, size_t len) {
    char tgt[1024];
    if (len == 0 || len >= sizeof(tgt)) {
        return -1;
    }
    memcpy(tgt, target, len);
    tgt[len] = '\0';
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) {
        return -1;
    }
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions) != 0) {
        close(fds[0]);
        close(fds[1]);
        return -1;
    }
    posix_spawn_file_actions_adddup2(&actions, fds[0], 0);
    posix_spawn_file_actions_adddup2(&actions, fds[0], 1);
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0);
    char *const argv[] = { "ssh", "-T", tgt, "herdr remote-client-bridge", NULL };
    extern char **environ;
    pid_t pid;
    int rc = posix_spawnp(&pid, "ssh", &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    if (rc != 0) {
        close(fds[0]);
        close(fds[1]);
        return -1;
    }
    close(fds[0]); /* the parent's copy; ssh holds the dup'd ends */
    return fds[1];
}
