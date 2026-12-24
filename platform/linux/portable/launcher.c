#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern const char launch_script[];
extern const unsigned char player_start[], player_end[];
extern const unsigned char runtime_start[], runtime_end[];

static int write_payload(const unsigned char *start, const unsigned char *end)
{
    size_t remaining = (uintptr_t)end - (uintptr_t)start;
    while (remaining > 0) {
        ssize_t count = write(STDOUT_FILENO, start, remaining);
        if (count < 0 && errno == EINTR)
            continue;
        if (count <= 0) {
            if (count == 0)
                errno = EIO;
            perror("Writing Puffin Bay payload");
            return 1;
        }
        start += count;
        remaining -= (size_t)count;
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "--emit-payload") == 0) {
        if (strcmp(argv[2], "player") == 0)
            return write_payload(player_start, player_end);
        if (strcmp(argv[2], "runtime") == 0)
            return write_payload(runtime_start, runtime_end);
        return 2;
    }
    if (argc == 2 && strcmp(argv[1], "--help") == 0) {
#if PUFFIN_CACHYOS
        puts("Puffin Bay " PUFFIN_REVISION " for CachyOS x86-64\n"
             "Run from a Wayland or X11 desktop, or the active Linux console.\n"
             "Choose a fullscreen trial or install and add a sign-in session.\n"
             "  --add-login-session     Add the sign-in option from a terminal (sudo).\n"
             "  --remove-login-session  Remove the optional sign-in entry (sudo).");
#else
        puts("Puffin Bay " PUFFIN_REVISION " for Fedora 45 x86-64\n"
             "Run from a Wayland desktop. Choose Install for this account to add a Fedora sign-in option.\n"
             "  --add-login-session     Add the sign-in option from a terminal (sudo).\n"
             "  --remove-login-session  Remove the optional sign-in entry (sudo).");
#endif
        return 0;
    }

    char executable[PATH_MAX];
    ssize_t length = readlink("/proc/self/exe", executable, sizeof(executable) - 1);
    if (length < 0 || (size_t)length >= sizeof(executable) - 1) {
        fputs("Could not locate the Puffin Bay executable.\n", stderr);
        return 1;
    }
    executable[length] = '\0';

    char **arguments = calloc((size_t)argc + 4, sizeof(*arguments));
    if (arguments == NULL) {
        perror("Preparing Puffin Bay launcher");
        return 1;
    }
    arguments[0] = "bash";
    arguments[1] = "-c";
    arguments[2] = (char *)launch_script;
    arguments[3] = executable;
    for (int i = 1; i < argc; ++i)
        arguments[i + 3] = argv[i];

    unsetenv("BASH_ENV");
    execv("/bin/bash", arguments);
    perror("Starting Puffin Bay launcher");
    free(arguments);
    return 1;
}
