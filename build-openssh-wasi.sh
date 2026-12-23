#!/usr/bin/env bash
# Build the OpenSSH client as a WASI Preview 2 component for Lodebear.
# See WASI-BUILD.md for the toolchain layout and the runtime contract.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${WASI_SDK_PATH:?Set WASI_SDK_PATH to wasi-sdk 35}"
WASI_TARGET="${WASI_TARGET:-wasm32-wasip2}"
SYSROOT="${WASI_SYSROOT:-$ROOT/../wasi-libc/sysroot-wasip2}"
BUILD_DIR="${OPENSSH_BUILD_DIR:-${ROOT}/build-wasip2}"
PROGRAMS="${OPENSSH_PROGRAMS:-ssh}"
# Use standard WASI 0.2.12 exit codes. Keep the existing opt-out until
# Lodebear's runtime update lands.
WASI_EXIT_WITH_CODE="${WASI_EXIT_WITH_CODE:-1}"

if [[ "${WASI_TARGET}" != "wasm32-wasip2" ]]; then
  echo "Only wasm32-wasip2 is supported: the client needs wasi:sockets."
  exit 1
fi

if [[ ! -d "${SYSROOT}" ]]; then
  echo "Sysroot not found at ${SYSROOT}."
  exit 1
fi

if [[ ! -f "$SYSROOT/lib/$WASI_TARGET/libcrypto.a" ]]; then
  echo "Build lodebear/openssl-wasm and run ../wasi-libc/install-openssl-wasm.sh." >&2
  exit 1
fi

CC="$WASI_SDK_PATH/bin/clang --target=$WASI_TARGET --sysroot=$SYSROOT -ffile-prefix-map=$ROOT=/src/openssh -ffile-prefix-map=$SYSROOT=/sysroot"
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

# Configure records the absolute compiler and sysroot in the Makefile.
# Do not silently link against a previously configured SDK sysroot.
if [[ -f "$BUILD_DIR/Makefile" ]] && ! grep -Fqx "CC=$CC" "$BUILD_DIR/Makefile"; then
  echo "Compiler or sysroot changed. Use a fresh OPENSSH_BUILD_DIR." >&2
  exit 1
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
    --with-ssl-dir="$SYSROOT" \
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

make -j"${JOBS:-8}" ${PROGRAMS}

for program in ${PROGRAMS}; do
  # The linker already produced a Preview 2 component without debug info.
  cp -f "${BUILD_DIR}/${program}" "${BUILD_DIR}/${program}.wasm"
  echo "Built ${WASI_TARGET} ${program} component: ${BUILD_DIR}/${program}.wasm"
done
