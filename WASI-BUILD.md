# WASI build

This branch builds the OpenSSH `ssh` client as a WebAssembly component for
WASI Preview 2 (`wasm32-wasip2`), for the Lodebear sandbox. It is upstream
OpenSSH plus a small support layer and two source patches.

## Toolchain

- wasi-sdk 35 or later. The build uses the wasi-libc that ships with it
  (`$WASI_SDK_PATH/share/wasi-sysroot`). ssh needs `dup()` and shared,
  reference-counted descriptors for the session's stdin, stdout and stderr.
  These came to wasi-libc in July 2026, after the base of the
  `lodebear/wasi-libc` fork. Set `WASI_SYSROOT` to use another sysroot.
- OpenSSL libcrypto for `wasm32-wasip2` from `lodebear/openssl-wasm`, built
  with the same sysroot. Check it out next to this repository:

  ```sh
  cd ../openssl-wasm
  WASI_TARGET=wasm32-wasip2 WASI_SYSROOT="$WASI_SDK_PATH/share/wasi-sysroot" \
    ./build-wasi-sdk.sh
  ```

  This writes `../openssl-wasm/precompiled-wasip2`. Set `OPENSSL_PREFIX` to use
  another directory with `include/openssl` and `lib/libcrypto.a`.

## Build

```sh
WASI_SDK_PATH=/path/to/wasi-sdk ./build-openssh-wasi.sh
```

The result is `build-wasip2/ssh.wasm`. Other settings:

| Variable | Default | Meaning |
| --- | --- | --- |
| `OPENSSH_BUILD_DIR` | `build-wasip2` | Out-of-tree build directory |
| `OPENSSH_PROGRAMS` | `ssh` | Programs to build |
| `WASI_EXIT_WITH_CODE` | `0` | `1` keeps the real exit status (see below) |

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
- `channels.c`: on WASI, stdout and stderr stay in blocking mode. wasi-libc
  does not flush non-blocking writes to WASI output streams, so a host that
  buffers until flush (for example the wasmtime CLI) held the output back
  until exit. git over ssh stalled on this. **Temporary:** the real fix
  belongs in wasi-libc (start a flush after each non-blocking write). A
  follow-up adds it to `lodebear/wasi-libc`, moves this build to that libc
  and reverts this patch. Keep the patch until then.

Exit status: wasi-libc reports a status other than 0 through
`wasi:cli/exit.exit-with-code`, which is stable since WASI 0.2.12.
Lodebear's runtime does not provide it yet, so by default `compat.c` exits
through `wasi:cli/exit.exit` and the host sees only success or failure. Build
with `WASI_EXIT_WITH_CODE=1` for hosts that support it, for example the
wasmtime CLI (always on since wasmtime 52; older versions need
`-S cli-exit-with-code`). Remove the override once the Lodebear runtime
provides the function.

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
# For a build with WASI_EXIT_WITH_CODE=1:
EXPECT_EXIT_CODES=1 WASMTIME=/path/to/wasmtime ./wasi/test-ssh-wasi.sh
```

It needs `sshd`, `ssh-keygen` and `git` on the host. Set `SSHD` if `sshd` is
not at `/usr/sbin/sshd`.
