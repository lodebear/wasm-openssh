/* sys/wait.h for WASI: wasi-libc does not install it. A WASI guest cannot
 * fork, so waitpid() in wasi/compat.c always fails with ECHILD. The status
 * macros follow musl (MIT licence, see musl COPYRIGHT). */
#ifndef _SYS_WAIT_H
#define _SYS_WAIT_H

#include <sys/types.h>

#define WNOHANG    1
#define WUNTRACED  2

#define WEXITSTATUS(s) (((s) & 0xff00) >> 8)
#define WTERMSIG(s) ((s) & 0x7f)
#define WSTOPSIG(s) WEXITSTATUS(s)
#define WIFEXITED(s) (!WTERMSIG(s))
#define WIFSTOPPED(s) ((short)((((s)&0xffff)*0x10001U)>>8) > 0x7f00)
#define WIFSIGNALED(s) (((s)&0xffff)-1U < 0xffu)

pid_t wait(int *);
pid_t waitpid(pid_t, int *, int);

#endif
