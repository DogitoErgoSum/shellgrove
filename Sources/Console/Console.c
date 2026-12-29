#include "Console.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <util.h>

// Prepare paths, arguments and environment in the parent. Do no Cocoa work
// on the child side of forkpty, which runs in a multithreaded GUI process.
int start_console(const char *path, const char *cwd, char *const argv[],
                  char *const envp[], int columns, int rows, pid_t *pid) {
    struct winsize size = { .ws_row = rows, .ws_col = columns };
    int master;
    *pid = forkpty(&master, NULL, NULL, &size);
    if (*pid < 0) return -1;
    if (*pid == 0) {
        signal(SIGPIPE, SIG_DFL);
        if (chdir(cwd) == 0) execve(path, argv, envp);
        static const char message[] = "Cannot open folder or start program.\r\n";
        write(STDERR_FILENO, message, sizeof(message) - 1);
        _exit(127);
    }
    fcntl(master, F_SETFD, FD_CLOEXEC);
    return master;
}

void resize_console(int descriptor, int columns, int rows) {
    struct winsize size = { .ws_row = rows, .ws_col = columns };
    ioctl(descriptor, TIOCSWINSZ, &size);
}
