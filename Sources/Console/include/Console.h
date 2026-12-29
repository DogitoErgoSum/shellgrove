#include <sys/types.h>

int start_console(const char *path, const char *cwd, char *const argv[],
                  char *const envp[], int columns, int rows, pid_t *pid);
void resize_console(int descriptor, int columns, int rows);
