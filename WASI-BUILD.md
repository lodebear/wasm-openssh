# WASI build

This branch builds the OpenSSH `ssh` client as a WebAssembly component for
WASI Preview 2 (`wasm32-wasip2`), for the Lodebear sandbox. It is upstream
OpenSSH plus a small support layer and one source patch.

## Toolchain

Set `WASI_SDK_PATH` to wasi-sdk 35. Check out `lodebear/wasi-libc` and
`lodebear/openssl-wasm` alongside this repository. The Preview 2 sysroot
defaults to `../wasi-libc/sysroot-wasip2`. Export the same absolute
`WASI_SYSROOT` for every step to change it.

```sh
../wasi-libc/build-wasi-libc.sh
../openssl-wasm/build-wasi-sdk.sh
../wasi-libc/install-openssl-wasm.sh
```

The fork provides shared descriptors for `dup()` and requests a flush after
each successful non-blocking write. This lets ssh stream output to a pipe
before exit, including during Git transfers.

## Build

```sh
WASI_SDK_PATH=/path/to/wasi-sdk ./build-openssh-wasi.sh
```

The result is `build-wasip2/ssh.wasm`. Other settings:

| Variable | Default | Meaning |
| --- | --- | --- |
| `OPENSSH_BUILD_DIR` | `build-wasip2` | Out-of-tree build directory |
| `OPENSSH_PROGRAMS` | `ssh` | Programs to build |
| `WASI_EXIT_WITH_CODE` | `1` | Set to `0` for hosts without numeric exit support |

The configure step runs once per build directory. Delete the directory after
changing the toolchain or configure options.

## What is changed

- `wasi/include/`: POSIX headers that wasi-libc does not install (termios,
  passwd and group, syslog, resolver, `sockaddr_un`, wait status macros and a
  few declarations). Some are adapted from musl; see `MUSL-COPYRIGHT`.
- `wasi/compat.c`: the matching functions. A guest has no terminal, user
  database, syslog, signals or `fork()`. These functions report that, so
  OpenSSH takes its normal "not available" path. The passwd entry comes from
  `USER` (or `LOGNAME`) and `HOME`.
- `packet.c`: `ssh_packet_read_seqnr()` polls again when a read after `poll()`
  returns `EAGAIN`. WASI runtimes can report a socket readable once after a
  read has emptied it.

The default build reports the remote status through
`wasi:cli/exit.exit-with-code`, stable since WASI 0.2.12. Wasmtime 52
supports this by default. Until Lodebear's runtime update lands, use
`WASI_EXIT_WITH_CODE=0` for a host that only supports success or failure.

## Runtime contract

The component imports only standard WASI 0.2 interfaces: `wasi:cli`,
`wasi:io`, `wasi:clocks`, `wasi:filesystem`, `wasi:sockets` (TCP, UDP, name
lookup) and `wasi:random`. It needs:

- `/dev/null`, which ssh opens at start-up;
- `HOME` with the keys and `known_hosts` (or pass `-i` and
  `-o UserKnownHostsFile=`), and `USER` for the default login name;
- TCP access to the server. Input streams must report readiness correctly in
  `poll()`, because ssh waits on the socket and stdin together.

Not available in this build:

- anything that starts a process: `ProxyCommand`, `LocalCommand`,
  `Match exec`, askpass and `ssh -f`;
- Unix sockets: `ssh-agent` (`SSH_AUTH_SOCK`), `ControlMaster` and Unix socket
  forwarding;
- a local terminal: ssh cannot set raw mode, so use non-interactive
  commands;
- PKCS#11, FIDO security keys, SSHFP lookups, zlib compression.

## Test

`wasi/test-ssh-wasi.sh` starts a throwaway `sshd` on 127.0.0.1 as the current
user and runs the component under the wasmtime CLI. It checks a remote
command, unknown and changed host keys, 8 MiB through stdin, 16 MiB through
stdout, output streaming, and git push, clone and fetch over ssh with
protocol v0 and v2.

```sh
WASMTIME=/path/to/wasmtime ./wasi/test-ssh-wasi.sh
# For a build with WASI_EXIT_WITH_CODE=0:
EXPECT_EXIT_CODES=0 WASMTIME=/path/to/wasmtime ./wasi/test-ssh-wasi.sh
```

It needs `sshd`, `ssh-keygen` and `git` on the host. Set `SSHD` if `sshd` is
not at `/usr/sbin/sshd`.
