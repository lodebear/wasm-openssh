/* sys/ioctl.h for WASI: adds the terminal request numbers that OpenSSH
 * names. wasi-libc's ioctl() rejects them with an error, which matches a
 * guest that has no terminal. Values follow Linux. */
#ifndef LODEBEAR_WASI_SYS_IOCTL_H
#define LODEBEAR_WASI_SYS_IOCTL_H

#include_next <sys/ioctl.h>

#ifndef TIOCGPGRP
#define TIOCGPGRP 0x540F
#endif
#ifndef TIOCGWINSZ
#define TIOCGWINSZ 0x5413
#endif
#ifndef TIOCSWINSZ
#define TIOCSWINSZ 0x5414
#endif

#endif
