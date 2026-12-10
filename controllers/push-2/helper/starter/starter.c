// starter.c - push2-helper.so: lets the Push 2 script start the display helper.
//
// A controller script on the MPC has no way to run a program (no os, no io), and nothing else
// on the MPC starts the helper after a power-on. A script can load a library, though:
//
//     local start = package.loadlib(folder .. "push2-helper.so", "push2_start")
//     start()
//
// push2_start runs `sh <this library's folder>/push2-helper.sh start`, which starts the helper
// as a service of systemd's unless it is running. That is all this library does.
//
// It runs inside the MPC software, so it is kept to what cannot disturb it:
//   - it never touches the Lua state it is handed, and returns no values;
//   - no memory is allocated and nothing is kept: no global, no constructor, no destructor,
//     no atexit handler (the MPC software crashes at exit over a library that leaves one);
//   - the child is made with posix_spawn, which does not copy the MPC software's memory, in a
//     session of its own, with the MPC software's open files closed, its signal settings put
//     back to the defaults, and an environment without the MPC software's LD_PRELOAD;
//   - it does not wait for the helper: the shell it starts hands the work to a second one and
//     ends at once, so the wait below is for a few milliseconds.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>

#define RUNNER "push2-helper.sh"

// Called by Lua as a C function, int (*)(lua_State *). Returns the number of Lua results: 0.
__attribute__((visibility("default")))
int push2_start(void *lua)
{
    (void)lua;

    // The runner is beside this library: take the folder from the path it was loaded by.
    Dl_info self;
    char runner[1024];
    if (!dladdr((void *)&push2_start, &self) || !self.dli_fname) return 0;
    const char *slash = strrchr(self.dli_fname, '/');
    if (!slash) return 0;
    size_t folder = (size_t)(slash - self.dli_fname) + 1;
    if (folder + sizeof RUNNER > sizeof runner) return 0;
    memcpy(runner, self.dli_fname, folder);
    memcpy(runner + folder, RUNNER, sizeof RUNNER);

    posix_spawn_file_actions_t files;
    posix_spawnattr_t how;
    if (posix_spawn_file_actions_init(&files) != 0) return 0;
    if (posix_spawnattr_init(&how) != 0) { posix_spawn_file_actions_destroy(&files); return 0; }

    sigset_t none, all;
    sigemptyset(&none);
    sigfillset(&all);
    int ready =
        posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0) == 0 &&
        posix_spawn_file_actions_addopen(&files, 1, "/dev/null", O_WRONLY, 0) == 0 &&
        posix_spawn_file_actions_addopen(&files, 2, "/dev/null", O_WRONLY, 0) == 0 &&
        posix_spawn_file_actions_addclosefrom_np(&files, 3) == 0 &&
        posix_spawnattr_setsigmask(&how, &none) == 0 &&
        posix_spawnattr_setsigdefault(&how, &all) == 0 &&
        posix_spawnattr_setflags(&how, POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF) == 0;

    if (ready) {
        // $0 is the runner: the path is never part of the command text.
        char *const argv[] = { "sh", "-c", "sh \"$0\" start &", runner, NULL };
        char *const envp[] = { "PATH=/usr/sbin:/usr/bin:/sbin:/bin", "HOME=/root", "LANG=C", NULL };
        pid_t child;
        if (posix_spawn(&child, "/bin/sh", &files, &how, argv, envp) == 0) {
            // Collect the first shell, so that it is not left as a zombie. If the MPC software
            // collects its children itself this fails with ECHILD, which is as good.
            int status;
            while (waitpid(child, &status, 0) < 0 && errno == EINTR) { }
        }
    }
    posix_spawnattr_destroy(&how);
    posix_spawn_file_actions_destroy(&files);
    return 0;
}
