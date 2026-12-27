/* sys/un.h for WASI. wasi-libc declares struct sockaddr_un without
 * sun_path because WASI has no UNIX-domain sockets. OpenSSH compiles code for
 * agents and stream forwards that uses the field, so declare the usual
 * layout here. socket(AF_UNIX, ...) still fails at run time. */
#ifndef _SYS_UN_H
#define _SYS_UN_H

#include <sys/types.h>
#include <__typedef_sa_family_t.h>

/* Keep wasi-libc's partial definition from being used. */
#define __wasilibc___struct_sockaddr_un_h

struct sockaddr_un {
	sa_family_t sun_family;
	char sun_path[108];
};

#endif
