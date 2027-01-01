#!/usr/bin/env bash
# Build the Blockstorm WPE runtime with Buildroot 2020.02.12 (aarch64, glibc 2.30).
# Usage:
#   scripts/build.sh [--configure-only]
# Environment:
#   BUILDROOT_VERSION     Buildroot version (default 2020.02.12)
#   BUILDROOT_DIR         Existing Buildroot source dir (skips download/extract)
#   BUILDROOT_TARBALL     Existing tarball path (optional)
#   BUILDROOT_SHA256      Expected sha256 for BUILDROOT_TARBALL (optional)
#   JOBS                  Parallel make jobs (default nproc)
#   BUILD_DIR             Work/build directory (default ./work)
#   DL_DIR                Download cache (default ./dl)
#   CCACHE_DIR            ccache directory (default ./ccache)
#   DIST_DIR              Output artifacts (default ./dist)
set -euo pipefail

# Buildroot host packages (e.g. host-tar 1.29 configure) refuse to run as root
# unless this is set; in CI the build runs inside an Ubuntu 20.04 container as root.
if [ "$(id -u)" = "0" ]; then
  export FORCE_UNSAFE_CONFIGURE=1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXTERNAL="$ROOT/br2-external"
VERSION="${BUILDROOT_VERSION:-2020.02.12}"
WORK="${BUILD_DIR:-$ROOT/work}"
BUILD_OUT="${BUILD_OUT:-$WORK/output}"
DL_DIR="${DL_DIR:-$ROOT/dl}"
CCACHE_DIR="${CCACHE_DIR:-$ROOT/ccache}"
DIST_DIR="${DIST_DIR:-$ROOT/dist}"
JOBS="${JOBS:-$(nproc)}"
CONFIGURE_ONLY=0
[ "${1:-}" = "--configure-only" ] && CONFIGURE_ONLY=1

# Known sha256 of the GitHub archive tarball for the tag (primary URL below).
# The official buildroot.org release tarball is a different file and has its
# own hash, so it is only used as a fallback with an explicit BUILDROOT_SHA256.
case "$VERSION" in
  2020.02.12) DEFAULT_SHA256="c2fedeaa0ab7a758aa8d6bd62aefd22af37d566fa03926fcb11ab7789888a34a" ;;
  *) DEFAULT_SHA256="" ;;
esac
EXPECTED_SHA256="${BUILDROOT_SHA256:-$DEFAULT_SHA256}"

BR_DIR="${BUILDROOT_DIR:-$WORK/buildroot-$VERSION}"
if [ ! -f "$BR_DIR/Makefile" ]; then
  TARBALL="${BUILDROOT_TARBALL:-$DL_DIR/buildroot-$VERSION.tar.gz}"
  mkdir -p "$DL_DIR" "$WORK"
  if [ ! -f "$TARBALL" ]; then
    echo "== Downloading Buildroot $VERSION =="
    URL1="https://github.com/buildroot/buildroot/archive/refs/tags/$VERSION.tar.gz"
    URL2="https://buildroot.org/downloads/buildroot-$VERSION.tar.gz"
    if curl -fL --retry 3 --connect-timeout 20 -o "$TARBALL.part" "$URL1"; then
      EXPECTED_SHA256="${BUILDROOT_SHA256:-$DEFAULT_SHA256}"
    else
      echo "GitHub archive failed, trying buildroot.org release tarball..."
      rm -f "$TARBALL.part"
      curl -fL --retry 3 --retry-all-errors --connect-timeout 20 -o "$TARBALL.part" "$URL2"
      # Official release tarball differs from the GitHub archive: only verify
      # it when the caller explicitly supplied its BUILDROOT_SHA256.
      EXPECTED_SHA256="${BUILDROOT_SHA256:-}"
      if [ -z "$EXPECTED_SHA256" ]; then
        echo "WARN: buildroot.org tarball used; skipping hash check (set BUILDROOT_SHA256 to verify)" >&2
      fi
    fi
    mv "$TARBALL.part" "$TARBALL"
  fi
  if [ -n "$EXPECTED_SHA256" ]; then
    echo "$EXPECTED_SHA256  $TARBALL" | sha256sum -c -
  fi
  mkdir -p "$WORK"
  tar -xzf "$TARBALL" -C "$WORK"
  [ -f "$BR_DIR/Makefile" ] || BR_DIR="$WORK/buildroot-$VERSION"
fi

# Buildroot 2020.02.12's host-python 2.7 bundles an old libffi that fails to
# build on aarch64 hosts (missing AARCH64_FFI_WITH_V_BIT / CALL_CONTEXT_SIZE).
# Switch it to the host-libffi package (same as host-python3 and the upstream
# Buildroot fix b31f7bc9587170855cd99769db87a5fb32b6724b).
HOST_PYTHON_MK="$BR_DIR/package/python/python.mk"
HOST_PYTHON_PATCH="$ROOT/patches/buildroot-2020.02.12-host-python-system-libffi.patch"
if [ -f "$HOST_PYTHON_MK" ] && [ -f "$HOST_PYTHON_PATCH" ] \
   && ! grep -q 'HOST_PYTHON_DEPENDENCIES = host-expat host-libffi host-zlib' "$HOST_PYTHON_MK"; then
  echo "== Patching Buildroot: use system libffi for host-python =="
  patch -p1 -d "$BR_DIR" < "$HOST_PYTHON_PATCH"
fi

mkdir -p "$BUILD_OUT" "$DL_DIR" "$CCACHE_DIR" "$DIST_DIR"
MAKE_ARGS=(
  -C "$BR_DIR"
  O="$BUILD_OUT"
  BR2_EXTERNAL="$EXTERNAL"
  BR2_DL_DIR="$DL_DIR"
  BR2_CCACHE_DIR="$CCACHE_DIR"
)

echo "== Buildroot $VERSION: defconfig =="
make "${MAKE_ARGS[@]}" blockstorm_wpe_aarch64_defconfig

if [ "$CONFIGURE_ONLY" = 1 ]; then
  echo "== Configured only: $BUILD_OUT/.config =="
  exit 0
fi

echo "== Building with -j$JOBS (this takes hours on a cold cache) =="
make "${MAKE_ARGS[@]}" -j"$JOBS"

echo "== Packaging runtime =="
"$ROOT/scripts/package-runtime.sh" "$BUILD_OUT" "$DIST_DIR" "${RUNTIME_VERSION:-$(date -u +%Y%m%d)}" "$BR_DIR"
