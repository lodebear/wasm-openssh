/* sys/stat.h for WASI: declares umask(), which wasi-libc leaves out.
 * wasi/compat.c implements it. */
#ifndef LODEBEAR_WASI_SYS_STAT_H
#define LODEBEAR_WASI_SYS_STAT_H

#include_next <sys/stat.h>

mode_t umask(mode_t);

#endif
