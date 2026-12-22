/* stdio.h for WASI: declares popen() and pclose(), which wasi-libc leaves
 * out. A guest cannot start a shell command yet, so wasi/compat.c fails
 * them with ENOSYS (xauth for X11 forwarding uses them). */
#ifndef LODEBEAR_WASI_STDIO_H
#define LODEBEAR_WASI_STDIO_H

#include_next <stdio.h>

FILE *popen(const char *, const char *);
int pclose(FILE *);

#endif
