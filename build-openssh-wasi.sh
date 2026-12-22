#!/usr/bin/env bash
# Build the OpenSSH client as a WASI Preview 2 component for Lodebear.
# See WASI-BUILD.md for the toolchain layout and the runtime contract.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WASI_SDK_PATH="${WASI_SDK_PATH:-${WASI_SDK_ROOT:-}}"
WASI_TARGET="${WASI_TARGET:-wasm32-wasip2}"
# The default is wasi-sdk's own wasi-libc. It needs dup() and reference-
# counted descriptors (wasi-libc, July 2026) for the session's stdio.
SYSROOT="${WASI_SYSROOT:-${WASI_SDK_PATH}/share/wasi-sysroot}"
OPENSSL_WASM_ROOT="${OPENSSL_WASM_ROOT:-${ROOT}/../openssl-wasm}"
# A directory with include/openssl and lib/libcrypto.a for this target.
OPENSSL_PREFIX="${OPENSSL_PREFIX:-${OPENSSL_WASM_ROOT}/precompiled-wasip2}"
BUILD_DIR="${OPENSSH_BUILD_DIR:-${ROOT}/build-wasip2}"
PROGRAMS="${OPENSSH_PROGRAMS:-ssh}"
# 1 keeps wasi-libc's wasi:cli/exit.exit-with-code import, which reports the
# real exit status but does not load in Lodebear's runtime yet.
WASI_EXIT_WITH_CODE="${WASI_EXIT_WITH_CODE:-0}"

if [[ "${WASI_TARGET}" != "wasm32-wasip2" ]]; then
  echo "Only wasm32-wasip2 is supported: the client needs wasi:sockets."
  exit 1
fi

if [[ -z "${WASI_SDK_PATH}" ]]; then
  echo "Set WASI_SDK_PATH (or WASI_SDK_ROOT) to your wasi-sdk install."
  exit 1
fi

if [[ ! -d "${SYSROOT}" ]]; then
  echo "Sysroot not found at ${SYSROOT}."
  exit 1
fi

if [[ ! -f "${OPENSSL_PREFIX}/lib/libcrypto.a" ]]; then
  echo "OpenSSL libcrypto not found in ${OPENSSL_PREFIX}/lib."
  echo "Build lodebear/openssl-wasm for ${WASI_TARGET} with the same sysroot"
  echo "(WASI_TARGET=${WASI_TARGET} ./build-wasi-sdk.sh), or set OPENSSL_PREFIX."
  exit 1
fi

CC="${WASI_SDK_PATH}/bin/clang --target=${WASI_TARGET} --sysroot=${SYSROOT}"
AR="${WASI_SDK_PATH}/bin/llvm-ar"
RANLIB="${WASI_SDK_PATH}/bin/llvm-ranlib"

# wasi/include supplies POSIX headers that wasi-libc does not install.
# wasi/compat.c implements the matching functions; it is linked into every
# program through LIBS. WASI sockets cannot set a traffic class, so use
# OpenSSH's existing switch for platforms without a working IP_TOS.
COMPAT_CPPFLAGS="-I${ROOT}/wasi/include -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_PROCESS_CLOCKS -D_WASI_EMULATED_GETPID -D_WASI_EMULATED_MMAN -DIP_TOS_IS_BROKEN"
COMPAT_LIBS="-lwasi-emulated-signal -lwasi-emulated-process-clocks -lwasi-emulated-getpid -lwasi-emulated-mman"

COMPAT_DEFINES=""
if [[ "${WASI_EXIT_WITH_CODE}" == "1" ]]; then
  COMPAT_DEFINES="-DWASI_COMPAT_EXIT_WITH_CODE"
fi

mkdir -p "${BUILD_DIR}/wasi"
${CC} -O2 ${COMPAT_CPPFLAGS} ${COMPAT_DEFINES} -c "${ROOT}/wasi/compat.c" -o "${BUILD_DIR}/wasi/compat.o"
rm -f "${BUILD_DIR}/wasi/libwasicompat.a"
${AR} rcs "${BUILD_DIR}/wasi/libwasicompat.a" "${BUILD_DIR}/wasi/compat.o"

export CC AR RANLIB

cd "${BUILD_DIR}"
if [[ ! -f Makefile ]]; then
  # A fresh checkout gives configure.ac and configure the same mtime, and
  # configure then asks for autoreconf. The tracked configure is current.
  touch "${ROOT}/aclocal.m4" "${ROOT}/configure" "${ROOT}/config.h.in"
  "${ROOT}/configure" \
    --host="${WASI_TARGET}" \
    --build="$("${ROOT}/config.guess")" \
    --prefix=/ \
    --sysconfdir=/etc/ssh \
    CFLAGS="${CFLAGS:--O2}" \
    CPPFLAGS="${CPPFLAGS:-} ${COMPAT_CPPFLAGS}" \
    LDFLAGS="${LDFLAGS:-} -L${BUILD_DIR}/wasi -Wl,--strip-debug" \
    LIBS="-lwasicompat ${COMPAT_LIBS}" \
    --with-ssl-dir="${OPENSSL_PREFIX}" \
    --without-zlib \
    --without-pam \
    --without-selinux \
    --without-libedit \
    --without-ldns \
    --without-audit \
    --without-shadow \
    --without-sandbox \
    --without-rpath \
    --without-Werror \
    --without-stackprotect \
    --without-hardening \
    --without-retpoline \
    --disable-lastlog \
    --disable-utmp \
    --disable-utmpx \
    --disable-wtmp \
    --disable-wtmpx \
    --disable-pututline \
    --disable-pututxline \
    --disable-pkcs11 \
    --disable-security-key
fi

# The Makefile does not track libwasicompat.a, which this script rebuilds on
# every run, so always relink the programs.
for program in ${PROGRAMS}; do
  rm -f "${program}"
done

make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)" ${PROGRAMS}

for program in ${PROGRAMS}; do
  # The linker already produced a Preview 2 component without debug info.
  cp -f "${BUILD_DIR}/${program}" "${BUILD_DIR}/${program}.wasm"
  echo "Built ${WASI_TARGET} ${program} component: ${BUILD_DIR}/${program}.wasm"
done
