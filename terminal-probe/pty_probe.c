#include <errno.h>
#include <poll.h>
#include <fcntl.h>
#include <util.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t resized;
static void on_winch(int sig) { (void)sig; resized = 1; }
int venule_pty_probe(void) {
    struct termios saved, raw;
    struct winsize ws = { .ws_row = 24, .ws_col = 80 };
    if (!isatty(STDIN_FILENO) || tcgetattr(STDIN_FILENO, &saved)) return 2;
    raw = saved; cfmakeraw(&raw);
    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)) return 3;
    int master = posix_openpt(O_RDWR | O_NOCTTY);
    if (master < 0 || grantpt(master) || unlockpt(master)) { tcsetattr(0,TCSAFLUSH,&saved); return 4; }
    char *slave = ptsname(master);
    pid_t pid = fork();
    if (pid == 0) { setsid(); int s = open(slave,O_RDWR); ioctl(s,TIOCSCTTY,0); dup2(s,0); dup2(s,1); dup2(s,2); execl(getenv("SHELL") ?: "/bin/zsh", "zsh", "-i", NULL); _exit(127); }
    if (pid < 0) { close(master); tcsetattr(0,TCSAFLUSH,&saved); return 5; }
    struct sigaction sa = { .sa_handler = on_winch }; sigemptyset(&sa.sa_mask); sigaction(SIGWINCH,&sa,NULL);
    fprintf(stderr,"\033[2J\033[H+----------------------+----------------------+\n| left PTY             | right pane           |\n+----------------------+----------------------+\n| status: q quits; resize tracked     |\n+-------------------------------------+\n");
    char buf[4096]; int done=0;
    while (!done) { struct pollfd f[2]={{0,POLLIN,0},{master,POLLIN,0}}; poll(f,2,100);
        if (resized) { ioctl(0,TIOCGWINSZ,&ws); ioctl(master,TIOCSWINSZ,&ws); resized=0; dprintf(2,"\033[Hresize handled %ux%u\n",ws.ws_col,ws.ws_row); }
        if (f[0].revents & POLLIN) { ssize_t n=read(0,buf,sizeof buf); for(ssize_t i=0;i<n;i++) if(buf[i]=='q') done=1; else write(master,buf+i,1); }
        if (f[1].revents & POLLIN) { ssize_t n=read(master,buf,sizeof buf); if(n>0) write(2,buf,n); }
        if (waitpid(pid,NULL,WNOHANG)==pid) done=1;
    }
    kill(pid,SIGHUP); waitpid(pid,NULL,0); close(master); tcsetattr(0,TCSAFLUSH,&saved); write(2,"\033[0m\n",5); return 0;
}
