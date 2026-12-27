/* errno.h for WASI: adds EPFNOSUPPORT, which OpenSSH's bindresvport
 * fallback names. The value follows Linux. */
#ifndef LODEBEAR_WASI_ERRNO_H
#define LODEBEAR_WASI_ERRNO_H

#include_next <errno.h>

#ifndef EPFNOSUPPORT
#define EPFNOSUPPORT 96
#endif

#endif
