/* unistd.h for WASI. wasi-libc's unistd.h hides the process and identity
 * functions because WASI has no processes or users. OpenSSH calls them on
 * paths that this port does not support, so declare them here.
 * wasi/compat.c (and, for pipe/dup2, the Lodebear wasi-libc fork) implement
 * them as clear failures, or as a fixed unprivileged identity. */
#ifndef LODEBEAR_WASI_UNISTD_H
#define LODEBEAR_WASI_UNISTD_H

#include_next <unistd.h>
#include <sys/types.h>

uid_t getuid(void);
uid_t geteuid(void);
gid_t getgid(void);
gid_t getegid(void);
int setuid(uid_t);
int seteuid(uid_t);
int setgid(gid_t);
int setegid(gid_t);
int chown(const char *, uid_t, gid_t);

pid_t fork(void);
int execl(const char *, const char *, ...);
int execlp(const char *, const char *, ...);
int execv(const char *, char *const []);
int execvp(const char *, char *const []);
int execve(const char *, char *const [], char *const []);
int pipe(int [2]);
int dup2(int, int);
pid_t setsid(void);
pid_t getppid(void);
pid_t getpgrp(void);
int setpgid(pid_t, pid_t);
pid_t tcgetpgrp(int);
void closefrom(int);

#endif
