#!/usr/bin/env bash
# End-to-end checks for the WASI ssh component under the wasmtime CLI.
#
# Starts a throwaway sshd on 127.0.0.1 as the current user, then checks remote
# commands, host key verification, stdin/stdout transfers, output streaming
# and git over ssh. Everything lives in a temporary directory that is removed
# on exit.
#
# Environment:
#   SSH_WASM            component to test (default: build-wasip2/ssh.wasm)
#   WASMTIME            wasmtime CLI (default: wasmtime on PATH)
#   SSHD                sshd binary (default: /usr/sbin/sshd)
#   EXPECT_EXIT_CODES   0 for a build with WASI_EXIT_WITH_CODE=0 (default 1)
#   SSH_TIMEOUT         seconds before one ssh run counts as stalled (default 60)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SSH_WASM="${SSH_WASM:-${ROOT}/build-wasip2/ssh.wasm}"
WASMTIME="${WASMTIME:-wasmtime}"
SSHD="${SSHD:-/usr/sbin/sshd}"
EXPECT_EXIT_CODES="${EXPECT_EXIT_CODES:-1}"

for tool in "${WASMTIME}" "${SSHD}" ssh-keygen git sha256sum timeout; do
  command -v "${tool}" >/dev/null || { echo "Missing ${tool}"; exit 1; }
done
[[ -f "${SSH_WASM}" ]] || { echo "Missing ${SSH_WASM}; run ./build-openssh-wasi.sh"; exit 1; }

T="$(mktemp -d)"
SSHD_PID=""
cleanup() {
  [[ -n "${SSHD_PID}" ]] && kill "${SSHD_PID}" 2>/dev/null || true
  rm -rf "${T}"
}
trap cleanup EXIT

mkdir -p "${T}/server" "${T}/guest" "${T}/bin"
ssh-keygen -q -t ed25519 -N "" -f "${T}/server/host_ed25519"
ssh-keygen -q -t ed25519 -N "" -f "${T}/guest/id_ed25519"
cp "${T}/guest/id_ed25519.pub" "${T}/server/authorized_keys"
PORT=$((20000 + RANDOM % 20000))
cat >"${T}/server/sshd_config" <<EOF
ListenAddress 127.0.0.1:${PORT}
HostKey ${T}/server/host_ed25519
AuthorizedKeysFile ${T}/server/authorized_keys
PidFile ${T}/server/sshd.pid
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
EOF
"${SSHD}" -D -e -f "${T}/server/sshd_config" 2>"${T}/server/sshd.log" &
SSHD_PID=$!
for _ in $(seq 50); do
  grep -q "Server listening" "${T}/server/sshd.log" 2>/dev/null && break
  sleep 0.1
done

echo "[127.0.0.1]:${PORT} $(cut -d' ' -f1-2 "${T}/server/host_ed25519.pub")" >"${T}/guest/known_hosts"
: >"${T}/guest/empty_known_hosts"
ssh-keygen -q -t ed25519 -N "" -f "${T}/other"
echo "[127.0.0.1]:${PORT} $(cut -d' ' -f1-2 "${T}/other.pub")" >"${T}/guest/wrong_known_hosts"

# One wrapper per known_hosts file; git also uses the first one as its ssh.
# The time limit turns a stalled session into a failed check.
WASMTIME_FLAGS=(-S inherit-network -S allow-ip-name-lookup)
[[ "${EXPECT_EXIT_CODES}" == "1" ]] && WASMTIME_FLAGS+=(-S cli-exit-with-code)
for kh in known_hosts empty_known_hosts wrong_known_hosts; do
  cat >"${T}/bin/ssh-${kh}" <<EOF
#!/bin/sh
exec timeout ${SSH_TIMEOUT:-60} "${WASMTIME}" run ${WASMTIME_FLAGS[*]} --dir /dev::/dev --dir "${T}/guest::/g" \\
  --env HOME=/g --env USER="$(id -un)" "${SSH_WASM}" \\
  -i /g/id_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=yes \\
  -o UserKnownHostsFile=/g/${kh} "\$@"
EOF
  chmod +x "${T}/bin/ssh-${kh}"
done
SSH="${T}/bin/ssh-known_hosts"

failures=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

# Remote command: stdout, stderr and exit status.
set +e
out="$("${SSH}" -p "${PORT}" 127.0.0.1 'echo out; echo err >&2; exit 7' 2>"${T}/err")"
code=$?
set -e
want=1
[[ "${EXPECT_EXIT_CODES}" == "1" ]] && want=7
if [[ "${out}" == "out" ]] && grep -q '^err' "${T}/err" && [[ ${code} -eq ${want} ]]; then
  pass "remote command (exit ${code})"
else
  fail "remote command: stdout=${out} exit=${code}"
fi

# Unknown and changed host keys fail before the command runs.
want=1
[[ "${EXPECT_EXIT_CODES}" == "1" ]] && want=255
for kh in empty_known_hosts wrong_known_hosts; do
  set +e
  out="$("${T}/bin/ssh-${kh}" -p "${PORT}" 127.0.0.1 'echo RAN' 2>"${T}/err")"
  code=$?
  set -e
  if [[ ${code} -eq ${want} && "${out}" != *RAN* ]] && grep -q "Host key verification failed" "${T}/err"; then
    pass "${kh}: host key verification failed (exit ${code})"
  else
    fail "${kh}: exit=${code} stdout=${out}"
  fi
done

# Bulk data in both directions.
head -c $((8 << 20)) /dev/urandom >"${T}/up.bin"
local_sum="$(sha256sum <"${T}/up.bin" | cut -d' ' -f1)"
remote_sum="$("${SSH}" -p "${PORT}" 127.0.0.1 "sha256sum | cut -d' ' -f1" <"${T}/up.bin")"
[[ "${local_sum}" == "${remote_sum}" ]] && pass "8 MiB stdin upload" || fail "stdin upload checksum"

remote_sum="$("${SSH}" -p "${PORT}" 127.0.0.1 "head -c $((16 << 20)) /dev/urandom | tee ${T}/down.bin" | sha256sum | cut -d' ' -f1)"
[[ "$(sha256sum <"${T}/down.bin" | cut -d' ' -f1)" == "${remote_sum}" ]] && pass "16 MiB stdout download" || fail "stdout download checksum"

# Output must reach a pipe while the session is still open (git depends on it).
exec 3< <(sleep 8 | "${SSH}" -p "${PORT}" 127.0.0.1 'printf A; sleep 6')
if IFS= read -r -t 5 -n 1 first <&3 && [[ "${first}" == "A" ]]; then
  pass "stdout streams before exit"
else
  fail "stdout held back until exit"
fi
exec 3<&-

# git over ssh: push, ls-remote, clone and fetch with protocol v0 and v2.
export GIT_SSH_COMMAND="${SSH}" GIT_SSH_VARIANT=ssh
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
REMOTE="ssh://127.0.0.1:${PORT}${T}/server/repo.git"
git init -q --bare -b main "${T}/server/repo.git"
git init -q -b main "${T}/work"
head -c $((3 << 20)) /dev/urandom >"${T}/work/blob.bin"
git -C "${T}/work" add blob.bin
git -C "${T}/work" commit -qm first
git -C "${T}/work" push -q "${REMOTE}" main && pass "git push" || fail "git push"
[[ "$(git ls-remote "${REMOTE}" refs/heads/main | cut -f1)" == "$(git -C "${T}/work" rev-parse HEAD)" ]] \
  && pass "git ls-remote" || fail "git ls-remote"
for v in 0 2; do
  if git -c protocol.version=${v} clone -q "${REMOTE}" "${T}/clone-v${v}" &&
    cmp -s "${T}/work/blob.bin" "${T}/clone-v${v}/blob.bin" &&
    git -C "${T}/clone-v${v}" fsck --full >/dev/null 2>&1; then
    pass "git clone (protocol v${v})"
  else
    fail "git clone (protocol v${v})"
  fi
done
echo change >"${T}/work/change.txt"
git -C "${T}/work" add change.txt
git -C "${T}/work" commit -qm change
git -C "${T}/work" push -q "${REMOTE}" main || fail "git push (second commit)"
for v in 0 2; do
  if git -C "${T}/clone-v${v}" -c protocol.version=${v} pull -q --ff-only &&
    [[ "$(git -C "${T}/clone-v${v}" rev-parse HEAD)" == "$(git -C "${T}/work" rev-parse HEAD)" ]]; then
    pass "git fetch (protocol v${v})"
  else
    fail "git fetch (protocol v${v})"
  fi
done

if [[ ${failures} -ne 0 ]]; then
  echo "${failures} check(s) failed"
  exit 1
fi
echo "All checks passed"
