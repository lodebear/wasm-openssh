/* signal.h for WASI. With _WASI_EMULATED_SIGNAL, wasi-libc offers signal()
 * and raise() only. OpenSSH also installs handlers with sigaction() and
 * blocks signals with sigprocmask(). No other process can signal a WASI
 * guest, so these calls only record what OpenSSH asks for.
 * wasi/compat.c implements them. */
#ifndef LODEBEAR_WASI_SIGNAL_H
#define LODEBEAR_WASI_SIGNAL_H

#include_next <signal.h>
#include <sys/types.h>

#ifndef SIG_BLOCK
#define SIG_BLOCK   0
#define SIG_UNBLOCK 1
#define SIG_SETMASK 2
#endif

#ifndef SA_RESTART
#define SA_NOCLDSTOP 1
#define SA_RESTART   0x10000000
#endif

struct sigaction {
	void (*sa_handler)(int);
	sigset_t sa_mask;
	int sa_flags;
};

int sigaction(int, const struct sigaction *, struct sigaction *);
int sigprocmask(int, const sigset_t *, sigset_t *);
int sigemptyset(sigset_t *);
int sigfillset(sigset_t *);
int sigaddset(sigset_t *, int);
int sigdelset(sigset_t *, int);
int sigismember(const sigset_t *, int);
int kill(pid_t, int);

#endif
