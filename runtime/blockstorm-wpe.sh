#!/bin/sh
# Outer launcher for the extracted Blockstorm WPE runtime archive.
#   ./blockstorm-wpe.sh [URL]
# If root/sudo is available (passwordless sudo, as on ArkOS/PortMaster), it
# enters a chroot with /dev, /proc, /sys and /tmp bind-mounted and stages the
# device Mali libraries in rootfs/opt/mali. Otherwise it falls back to env mode
# (LD_LIBRARY_PATH etc.) inside the same rootfs; set BLOCKSTORM_WPE_CHROOT=1 to
# require chroot mode, BLOCKSTORM_WPE_CHROOT=0 to force env mode.
set -eu

SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOTFS="${BLOCKSTORM_WPE_ROOTFS:-$SELF_DIR/rootfs}"
[ -x "$ROOTFS/usr/bin/blockstorm-wpe-launch" ] || {
  echo "[blockstorm-wpe] incomplete runtime: $ROOTFS/usr/bin/blockstorm-wpe-launch missing" >&2
  exit 1
}

want_chroot() {
  [ "${BLOCKSTORM_WPE_CHROOT:-auto}" = 1 ] && return 0
  [ "${BLOCKSTORM_WPE_CHROOT:-auto}" = 0 ] && return 1
  [ "$(id -u)" = 0 ] && return 0
  command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null
}

if ! want_chroot; then
  echo "[blockstorm-wpe] env mode (rootfs=$ROOTFS)" >&2
  export BLOCKSTORM_WPE_ROOTFS="$ROOTFS"
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/blockstorm-wpe-$(id -u)}"
  exec "$ROOTFS/usr/bin/blockstorm-wpe-launch" "$@"
fi

if [ "$(id -u)" != 0 ]; then
  # Re-run this script as root; -E keeps BLOCKSTORM_WPE_* and display vars.
  exec sudo -E BLOCKSTORM_WPE_CHROOT=1 "$0" "$@"
fi

# --- chroot mode (root) ---
export XDG_RUNTIME_DIR="/tmp/blockstorm-wpe-runtime"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR" 2>/dev/null || true

# Stage vendor Mali EGL/GLES/GBM from the device (never redistributed).
stage_mali() {
  dst="$ROOTFS/opt/mali"
  rm -rf "$dst"
  mkdir -p "$dst"
  found=0
  for dir in /usr/local/lib/aarch64-linux-gnu /lib/aarch64-linux-gnu /usr/lib/aarch64-linux-gnu; do
    [ -d "$dir" ] || continue
    for name in libEGL.so.1 libGLESv2.so.2 libGLESv1_CM.so.1 libgbm.so.1 \
                libmali-bifrost-g31-rxp0-wayland-gbm.so libmali-bifrost-g31-rxp0-gbm.so; do
      if [ -e "$dir/$name" ]; then
        cp -L "$dir/$name" "$dst/$name" 2>/dev/null || true
        found=1
      fi
    done
  done
  [ "$found" = 1 ] && echo "[blockstorm-wpe] staged device Mali libs in $dst" >&2 \
    || echo "[blockstorm-wpe] WARN: no device Mali libs found, using bundled Mesa (slow)" >&2
}
stage_mali

MOUNTS=""
mount_one() {
  src="$1"; dst="$2"; fstype="${3:-}"
  [ -e "$src" ] || return 0
  mkdir -p "$dst"
  if [ -n "$fstype" ]; then
    mount -t "$fstype" "$src" "$dst" 2>/dev/null || true
  else
    mount --bind "$src" "$dst" 2>/dev/null || true
  fi
  MOUNTS="$dst $MOUNTS"
}
cleanup_mounts() {
  for m in $MOUNTS; do umount "$m" 2>/dev/null || true; done
}
trap cleanup_mounts EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mount_one /dev "$ROOTFS/dev"
[ -d /dev/shm ] && mount_one /dev/shm "$ROOTFS/dev/shm"
mount_one /proc "$ROOTFS/proc" proc
mount_one /sys "$ROOTFS/sys"
mount_one /tmp "$ROOTFS/tmp"
mkdir -p "$ROOTFS/run" "$ROOTFS/root"

set +e
env -u LD_LIBRARY_PATH -u LD_PRELOAD -u PYTHONPATH -u PERL5LIB \
  HOME=/root XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
  chroot "$ROOTFS" /usr/bin/blockstorm-wpe-launch "$@"
rc=$?
set -e
exit "$rc"
