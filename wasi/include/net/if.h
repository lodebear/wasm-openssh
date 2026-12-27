/* net/if.h for WASI: wasi-libc does not install it. WASI does not expose
 * network interfaces, so BindInterface cannot match one.
 * wasi/compat.c implements the functions. */
#ifndef LODEBEAR_WASI_NET_IF_H
#define LODEBEAR_WASI_NET_IF_H

#define IF_NAMESIZE 16
#define IFNAMSIZ IF_NAMESIZE
#define IFF_UP 0x1

unsigned int if_nametoindex(const char *);
char *if_indextoname(unsigned int, char *);

#endif
