#!/usr/bin/env bash
# Package a finished Buildroot output tree into a self-contained runtime archive.
# Usage: scripts/package-runtime.sh [OUTPUT_DIR] [DIST_DIR] [VERSION] [BUILDROOT_DIR]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT/work/output}"
DIST_DIR="${2:-$ROOT/dist}"
VERSION="${3:-$(date -u +%Y%m%d)}"
BR_DIR="${4:-}"
TARGET="$OUT_DIR/target"
NAME="blockstorm-wpe-runtime-aarch64-$VERSION"

[ -d "$TARGET" ] || { echo "ERROR: Buildroot target dir not found: $TARGET" >&2; exit 1; }
[ -x "$TARGET/usr/bin/cog" ] || { echo "ERROR: $TARGET/usr/bin/cog missing (incomplete build?)" >&2; exit 1; }
[ -x "$TARGET/usr/bin/weston" ] || { echo "ERROR: $TARGET/usr/bin/weston missing (incomplete build?)" >&2; exit 1; }

mkdir -p "$DIST_DIR"
STAGE_PARENT="$(mktemp -d "${TMPDIR:-/tmp}/blockstorm-wpe-pkg.XXXXXX")"
STAGE="$STAGE_PARENT/$NAME"
cleanup() { rm -rf "$STAGE_PARENT"; }
trap cleanup EXIT
mkdir -p "$STAGE/rootfs" "$STAGE/licenses"

echo "== Copying rootfs =="
cp -a "$TARGET/." "$STAGE/rootfs/"

# The overlay is normally already in target; enforce it for safety.
mkdir -p "$STAGE/rootfs/usr/bin"
install -m 0755 "$ROOT/br2-external/rootfs-overlay/usr/bin/blockstorm-wpe-launch" \
  "$STAGE/rootfs/usr/bin/blockstorm-wpe-launch"
install -m 0755 "$ROOT/runtime/blockstorm-wpe.sh" "$STAGE/blockstorm-wpe.sh"

{
  echo "Blockstorm WPE runtime (aarch64, glibc 2.30)"
  echo "version=$VERSION"
  echo "buildroot=${BR_DIR:+$(basename "$BR_DIR")}"
  echo "built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "git_commit=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "components=WPE WebKit 2.28.4, Cog 0.4.0, Weston 8.0.0, GStreamer 1.x, glibc 2.30"
  echo "usage=extract, then sudo ./blockstorm-wpe.sh 'http://127.0.0.1:8000/?port=1'"
} > "$STAGE/manifest.txt"

# Collect license/notice files available in package build trees.
echo "== Collecting license files =="
if [ -d "$OUT_DIR/build" ]; then
  for pkgdir in "$OUT_DIR"/build/*/; do
    [ -d "$pkgdir" ] || continue
    pkg="$(basename "$pkgdir")"
    dest="$STAGE/licenses/$pkg"
    for f in "$pkgdir"COPYING "$pkgdir"COPYING.LIB "$pkgdir"LICENSE "$pkgdir"LICENSE.txt \
             "$pkgdir"NOTICE "$pkgdir"COPYING.txt; do
      [ -f "$f" ] || continue
      size=$(wc -c < "$f")
      if [ "$size" -le 524288 ]; then
        mkdir -p "$dest"
        cp "$f" "$dest/" || true
      fi
    done
  done
fi
if [ -n "$BR_DIR" ] && [ -f "$BR_DIR/COPYING" ]; then
  mkdir -p "$STAGE/licenses/buildroot"
  cp "$BR_DIR/COPYING" "$STAGE/licenses/buildroot/COPYING"
fi
cat > "$STAGE/licenses/README.md" <<'EOF'
# Third-party licenses

This archive bundles unmodified binaries built by Buildroot 2020.02.12:
WPE WebKit 2.28.4 (LGPL-2.0+ / BSD), Cog 0.4.0 (MIT), Weston 8.0.0 (MIT),
WPE Backend FDO 1.6.1 (MIT), GStreamer 1.x and plugins (LGPL-2.0+),
glibc 2.30 (LGPL-2.1+), Mesa 19.x (MIT), Cairo, ICU, libsoup, libgcrypt,
Wayland, libinput, eudev, DejaVu fonts and their transitive dependencies.
License texts found in the Buildroot package build trees are collected under
`licenses/<package>/`. This is a personal, non-redistributed prototype build;
before publishing a runtime archive, regenerate a full legal manifest with
`make legal-info` in Buildroot and keep the corresponding source offers.
EOF

echo "== Creating archive =="
ARCHIVE="$DIST_DIR/$NAME.tar.gz"
tar -C "$STAGE_PARENT" --sort=name -czf "$ARCHIVE" "$NAME"
(cd "$DIST_DIR" && sha256sum "$(basename "$ARCHIVE")" > "$(basename "$ARCHIVE").sha256")
echo "Artifact: $ARCHIVE"
ls -lh "$ARCHIVE" "$ARCHIVE.sha256"
