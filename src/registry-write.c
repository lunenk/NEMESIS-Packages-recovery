// Android NEMESIS 1.17.1/1.17.2 queue locks and same-directory registry replacement.
#define _GNU_SOURCE
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/xattr.h>
#include <sys/syscall.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void fail(const char *message) {
    perror(message);
    exit(1);
}

static void lock_queue(const char *name) {
    int fd = open(name, O_RDWR | O_CREAT | O_NOFOLLOW, 0600);
    if (fd < 0 || flock(fd, LOCK_EX | LOCK_NB) < 0) fail(name);
}

static void copy_bytes(int from, int to) {
    char buffer[4096];
    ssize_t n;
    while ((n = read(from, buffer, sizeof(buffer))) > 0) {
        for (ssize_t pos = 0; pos < n;) {
            ssize_t written = write(to, buffer + pos, n - pos);
            if (written <= 0) fail("write");
            pos += written;
        }
    }
    if (n < 0) fail("read");
}

static char temp[] = "packages.db.recovery.XXXXXX";
static int staged;
static void cleanup(void) { if (staged) unlink(temp); }

static void replace(const char *source, const char *missing) {
    struct stat old;
    int original = open("packages.db", O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (original < 0 && (errno != ENOENT || strcmp(missing, "missing"))) fail("packages.db");
    if (original >= 0 && (strcmp(missing, "present") || fstat(original, &old) ||
                         !S_ISREG(old.st_mode))) fail("packages.db changed");
    int input = open(source, O_RDONLY | O_NOFOLLOW);
    if (input < 0) fail("open proposed registry");
    int output = mkstemp(temp);
    if (output < 0) fail("mkstemp");
    staged = 1;
    atexit(cleanup);
    copy_bytes(input, output);
    if (original >= 0) {
        char label[512];
        ssize_t size = syscall(SYS_fgetxattr, original, "security.selinux", label, sizeof(label));
        if (size > 0 && syscall(SYS_fsetxattr, output, "security.selinux", label, size, 0) < 0) {
            char current[512];
            if (syscall(SYS_fgetxattr, output, "security.selinux", current, sizeof(current)) != size ||
                memcmp(label, current, size)) fail("SELinux label");
        }
        if (size < 0 && errno != ENODATA && errno != ENOTSUP) fail("read SELinux label");
        if (fchown(output, old.st_uid, old.st_gid) || fchmod(output, old.st_mode & 0777))
            fail("registry permissions");
        struct stat now;
        if (lstat("packages.db", &now) || old.st_ino != now.st_ino ||
            old.st_dev != now.st_dev || old.st_size != now.st_size ||
            old.st_mtime != now.st_mtime || old.st_ctime != now.st_ctime)
            fail("packages.db changed");
    } else if (fchmod(output, 0644)) fail("registry permissions");
    if (fsync(output) || close(output)) fail("sync registry");
    if (original < 0) {
        struct stat check;
        if (lstat("packages.db", &check) == 0 || errno != ENOENT) fail("packages.db appeared");
    }
    if (rename(temp, "packages.db")) fail("rename registry");
    staged = 0;
    int dir = open(".", O_RDONLY | O_DIRECTORY);
    if (dir >= 0) { fsync(dir); close(dir); }
}

int main(int argc, char **argv) {
    if (argc < 4 || chdir(argv[2])) fail("registry directory");
    if (!strcmp(argv[1], "guard") && argc >= 5) {
        lock_queue("queue/run.lock");
        lock_queue("queue/job.lock");
        execv(argv[3], argv + 3);
        fail("exec");
    }
    if (!strcmp(argv[1], "replace") && argc == 5) { replace(argv[3], argv[4]); return 0; }
    return 2;
}
