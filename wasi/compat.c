/*
 * POSIX functions that OpenSSH needs and wasi-libc does not provide.
 *
 * A Lodebear WASI guest has no terminal, no user database, no syslog and no
 * fork(). Each function here reports that plainly instead of pretending, so
 * OpenSSH takes its normal "not available" path.
 */

#define _GNU_SOURCE

#include <errno.h>
#include <grp.h>
#include <pwd.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <syslog.h>
#include <termios.h>
#include <unistd.h>

/* Terminal control. Guests run without a TTY. */

int tcgetattr(int fd, struct termios *t) {
	(void)fd;
	(void)t;
	errno = ENOTTY;
	return -1;
}

int tcsetattr(int fd, int action, const struct termios *t) {
	(void)fd;
	(void)action;
	(void)t;
	errno = ENOTTY;
	return -1;
}

speed_t cfgetispeed(const struct termios *t) { return t->__c_ispeed; }
speed_t cfgetospeed(const struct termios *t) { return t->__c_ospeed; }

int cfsetispeed(struct termios *t, speed_t speed) {
	t->__c_ispeed = speed;
	return 0;
}

int cfsetospeed(struct termios *t, speed_t speed) {
	t->__c_ospeed = speed;
	return 0;
}

/* Users. The guest runs as one unprivileged user whose name and home come
 * from the environment that the host supplies. */

static char compat_shell[] = "/bin/sh";
static char compat_empty[] = "";
static char compat_default_user[] = "lodebear";
static char compat_default_home[] = "/";

static struct passwd compat_passwd;

static struct passwd *compat_user(void) {
	char *name = getenv("USER");
	char *home = getenv("HOME");

	if (name == NULL || *name == '\0')
		name = getenv("LOGNAME");
	if (name == NULL || *name == '\0')
		name = compat_default_user;
	if (home == NULL || *home == '\0')
		home = compat_default_home;

	compat_passwd.pw_name = name;
	compat_passwd.pw_passwd = compat_empty;
	compat_passwd.pw_uid = getuid();
	compat_passwd.pw_gid = getgid();
	compat_passwd.pw_gecos = compat_empty;
	compat_passwd.pw_dir = home;
	compat_passwd.pw_shell = compat_shell;
	return &compat_passwd;
}

struct passwd *getpwuid(uid_t uid) {
	if (uid != getuid()) {
		errno = ENOENT;
		return NULL;
	}
	return compat_user();
}

struct passwd *getpwnam(const char *name) {
	struct passwd *pw = compat_user();

	if (name == NULL || strcmp(name, pw->pw_name) != 0) {
		errno = ENOENT;
		return NULL;
	}
	return pw;
}

void setpwent(void) {}
void endpwent(void) {}
struct passwd *getpwent(void) { return NULL; }

struct group *getgrgid(gid_t gid) {
	(void)gid;
	errno = ENOENT;
	return NULL;
}

struct group *getgrnam(const char *name) {
	(void)name;
	errno = ENOENT;
	return NULL;
}

void setgrent(void) {}
void endgrent(void) {}
struct group *getgrent(void) { return NULL; }

/* Identity. WASI has no users; report one fixed unprivileged identity so
 * root-only code paths stay off. */

#define COMPAT_UID 1000
#define COMPAT_GID 1000

uid_t getuid(void) { return COMPAT_UID; }
uid_t geteuid(void) { return COMPAT_UID; }
gid_t getgid(void) { return COMPAT_GID; }
gid_t getegid(void) { return COMPAT_GID; }

static int compat_same_id(unsigned int want, unsigned int have) {
	if (want == have)
		return 0;
	errno = EPERM;
	return -1;
}

int setuid(uid_t uid) { return compat_same_id(uid, COMPAT_UID); }
int seteuid(uid_t uid) { return compat_same_id(uid, COMPAT_UID); }
int setgid(gid_t gid) { return compat_same_id(gid, COMPAT_GID); }
int setegid(gid_t gid) { return compat_same_id(gid, COMPAT_GID); }

/* Processes. There is no fork() or exec(). Features that start another
 * program (askpass, ProxyCommand, LocalCommand) fail with ENOSYS until the
 * port uses Lodebear's spawn import. wait has nothing to wait for. */

pid_t fork(void) {
	errno = ENOSYS;
	return -1;
}

int execv(const char *path, char *const argv[]) {
	(void)path;
	(void)argv;
	errno = ENOSYS;
	return -1;
}

int execvp(const char *file, char *const argv[]) {
	(void)file;
	(void)argv;
	errno = ENOSYS;
	return -1;
}

int execve(const char *path, char *const argv[], char *const envp[]) {
	(void)path;
	(void)argv;
	(void)envp;
	errno = ENOSYS;
	return -1;
}

int execl(const char *path, const char *arg, ...) {
	(void)path;
	(void)arg;
	errno = ENOSYS;
	return -1;
}

int execlp(const char *file, const char *arg, ...) {
	(void)file;
	(void)arg;
	errno = ENOSYS;
	return -1;
}

pid_t setsid(void) {
	errno = ENOSYS;
	return -1;
}

/*
 * closefrom(). A native program closes inherited descriptors at start-up.
 * In a WASI guest, descriptors from 3 up are the preopened directories; the
 * guest inherits nothing else. Closing them would cut the program off from
 * its files, so keep them.
 */
void closefrom(int lowfd) { (void)lowfd; }

pid_t getppid(void) { return 1; }
pid_t getpgrp(void) { return getpid(); }

int setpgid(pid_t pid, pid_t pgid) {
	(void)pid;
	(void)pgid;
	errno = ENOSYS;
	return -1;
}

pid_t tcgetpgrp(int fd) {
	(void)fd;
	errno = ENOTTY;
	return -1;
}

pid_t wait(int *status) {
	(void)status;
	errno = ECHILD;
	return -1;
}

pid_t waitpid(pid_t pid, int *status, int options) {
	(void)pid;
	(void)status;
	(void)options;
	errno = ECHILD;
	return -1;
}

/* Syslog. Guests have no log daemon; OpenSSH logs to stderr instead. */

void openlog(const char *ident, int option, int facility) {
	(void)ident;
	(void)option;
	(void)facility;
}

void closelog(void) {}

int setlogmask(int mask) {
	(void)mask;
	return 0;
}

void syslog(int priority, const char *format, ...) {
	(void)priority;
	(void)format;
}

void vsyslog(int priority, const char *format, va_list ap) {
	(void)priority;
	(void)format;
	(void)ap;
}

/* DNS resolver. WASI only offers address lookup, not raw DNS queries, so
 * SSHFP records (VerifyHostKeyDNS) are unavailable. */

#include <netdb.h>
#include <resolv.h>

static struct __res_state compat_res_state;

struct __res_state *__res_state(void) { return &compat_res_state; }

int res_init(void) {
	compat_res_state.options |= RES_INIT;
	return 0;
}

int res_query(const char *name, int class, int type, unsigned char *answer,
    int anslen) {
	(void)name;
	(void)class;
	(void)type;
	(void)answer;
	(void)anslen;
	h_errno = NO_RECOVERY;
	return -1;
}

/* File ownership and creation mask. WASI has neither: files belong to the
 * host, and the host decides their permissions. */

#include <signal.h>
#include <sys/stat.h>

static mode_t compat_umask = 022;

mode_t umask(mode_t mask) {
	mode_t old = compat_umask;

	compat_umask = mask & 0777;
	return old;
}

int chown(const char *path, uid_t owner, gid_t group) {
	(void)path;
	(void)owner;
	(void)group;
	errno = ENOSYS;
	return -1;
}

/* Signals. No other process can signal a WASI guest, and wasi-libc's
 * sigset_t is a one-byte placeholder. Handlers go through the emulated
 * signal() so raise() still reaches them; masks are recorded but have
 * nothing to block. */

static sigset_t compat_sigmask;

int sigemptyset(sigset_t *set) {
	*set = 0;
	return 0;
}

int sigfillset(sigset_t *set) {
	*set = (sigset_t)~0;
	return 0;
}

int sigaddset(sigset_t *set, int sig) {
	if (sig <= 0 || sig >= _NSIG) {
		errno = EINVAL;
		return -1;
	}
	*set = (sigset_t)~0;
	return 0;
}

int sigdelset(sigset_t *set, int sig) {
	if (sig <= 0 || sig >= _NSIG) {
		errno = EINVAL;
		return -1;
	}
	return 0;
}

int sigismember(const sigset_t *set, int sig) {
	if (sig <= 0 || sig >= _NSIG) {
		errno = EINVAL;
		return -1;
	}
	return *set != 0;
}

int sigprocmask(int how, const sigset_t *set, sigset_t *old) {
	if (old != NULL)
		*old = compat_sigmask;
	if (set == NULL)
		return 0;
	switch (how) {
	case SIG_BLOCK:
		compat_sigmask |= *set;
		return 0;
	case SIG_UNBLOCK:
		compat_sigmask &= (sigset_t)~*set;
		return 0;
	case SIG_SETMASK:
		compat_sigmask = *set;
		return 0;
	default:
		errno = EINVAL;
		return -1;
	}
}

int sigaction(int sig, const struct sigaction *act, struct sigaction *old) {
	void (*previous)(int) = SIG_DFL;

	if (act != NULL) {
		previous = signal(sig, act->sa_handler);
		if (previous == SIG_ERR)
			return -1;
	} else if (old != NULL) {
		/* Read the handler by setting it back to what it was. */
		previous = signal(sig, SIG_DFL);
		if (previous == SIG_ERR)
			return -1;
		signal(sig, previous);
	}
	if (old != NULL) {
		old->sa_handler = previous;
		old->sa_mask = 0;
		old->sa_flags = 0;
	}
	return 0;
}

/* A guest cannot signal another process. */
int kill(pid_t pid, int sig) {
	(void)pid;
	(void)sig;
	errno = ESRCH;
	return -1;
}

/* Local process plumbing. socketpair() and popen() connect to another
 * program, which a guest cannot start yet. */

#include <stdio.h>
#include <sys/socket.h>

int socketpair(int domain, int type, int protocol, int sv[2]) {
	(void)domain;
	(void)type;
	(void)protocol;
	(void)sv;
	errno = ENOSYS;
	return -1;
}

FILE *popen(const char *command, const char *mode) {
	(void)command;
	(void)mode;
	errno = ENOSYS;
	return NULL;
}

int pclose(FILE *stream) {
	(void)stream;
	errno = ECHILD;
	return -1;
}

/* Network interfaces. WASI does not expose them. wasi-libc declares
 * getifaddrs() but does not implement it. */

#include <ifaddrs.h>
#include <net/if.h>

int getifaddrs(struct ifaddrs **ifap) {
	*ifap = NULL;
	errno = ENOSYS;
	return -1;
}

void freeifaddrs(struct ifaddrs *ifa) { (void)ifa; }

unsigned int if_nametoindex(const char *name) {
	(void)name;
	errno = ENXIO;
	return 0;
}

char *if_indextoname(unsigned int index, char *name) {
	(void)index;
	(void)name;
	errno = ENXIO;
	return NULL;
}

/* DNS packet helpers that getrrsetbyname() links against. res_query()
 * above never returns a packet, so dn_expand() is never reached; it fails
 * rather than parse. */

#include <arpa/nameser.h>

unsigned ns_get16(const unsigned char *cp) {
	return ((unsigned)cp[0] << 8) | cp[1];
}

unsigned long ns_get32(const unsigned char *cp) {
	return ((unsigned long)cp[0] << 24) | ((unsigned long)cp[1] << 16) |
	    ((unsigned long)cp[2] << 8) | cp[3];
}

int dn_expand(const unsigned char *msg, const unsigned char *eom,
    const unsigned char *src, char *dst, int dstsiz) {
	(void)msg;
	(void)eom;
	(void)src;
	(void)dst;
	(void)dstsiz;
	errno = EMSGSIZE;
	return -1;
}

/* Memory advice. Guest memory is never swapped or dumped by the guest, so
 * there is nothing to advise. */

#include <sys/mman.h>

int madvise(void *addr, size_t len, int advice) {
	(void)addr;
	(void)len;
	(void)advice;
	return 0;
}

/* Supplementary groups and shell commands do not exist in a guest. */

int initgroups(const char *user, gid_t group) {
	(void)user;
	(void)group;
	errno = EPERM;
	return -1;
}

int system(const char *command) {
	/* system(NULL) asks whether a shell is available: it is not. */
	if (command == NULL)
		return 0;
	errno = ENOSYS;
	return -1;
}

/*
 * Process exit. wasi-libc reports a status other than 0 through
 * wasi:cli/exit.exit-with-code, which is stable since WASI 0.2.12.
 * Lodebear's runtime does not provide it yet, so a component that imports
 * it does not load there. By default exit through wasi:cli/exit.exit
 * instead: the host then sees only success or failure (as with the other
 * Lodebear C tools). Build with -DWASI_COMPAT_EXIT_WITH_CODE to keep libc's
 * version, e.g. for the wasmtime CLI (on by default since wasmtime 52).
 * Remove this override once the Lodebear runtime provides exit-with-code.
 */

#ifndef WASI_COMPAT_EXIT_WITH_CODE
#include <wasi/wasip2.h>

_Noreturn void _Exit(int status) {
	exit_result_void_void_t result = { .is_err = status != 0 };
	exit_exit(&result);
}

_Noreturn void _exit(int status) { _Exit(status); }
#endif
