/* sys/socket.h for WASI: wasi-libc names AF_UNIX but not PF_UNIX, and has
 * no socketpair(). socket(AF_UNIX, ...) still fails at run time, and
 * socketpair() in wasi/compat.c fails with ENOSYS. */
#ifndef LODEBEAR_WASI_SYS_SOCKET_H
#define LODEBEAR_WASI_SYS_SOCKET_H

#include_next <sys/socket.h>

#if defined(AF_UNIX) && !defined(PF_UNIX)
#define PF_UNIX AF_UNIX
#endif

int socketpair(int, int, int, int [2]);

#endif
