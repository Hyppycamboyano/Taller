#!/bin/bash
# Builds the Windows setup .exe from an already deployed bundle with NSIS.
#
# Works on Linux (makensis) and in MSYS2, without Windows or Inno Setup. The
# bundle is produced by build-windows.sh (or assembled from a MinGW Qt deploy).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${VERSION:-$(sed -n 's/^project(taller VERSION \([^ ]*\).*/\1/p' "$root/CMakeLists.txt")}"
stage="${STAGE_DIR:-$root/dist/Taller-$version-windows}"
out="${OUT_FILE:-$root/dist/Taller-$version-setup.exe}"

if [ ! -f "$stage/taller.exe" ]; then
  echo "Windows bundle not found in $stage; run build-windows.sh or set STAGE_DIR." >&2
  exit 1
fi
if ! command -v makensis >/dev/null 2>&1; then
  echo "makensis (NSIS) is required to build the installer." >&2
  exit 1
fi

makensis -V2 -DAPP_VERSION="$version" -DSTAGE_DIR="$stage" -DOUT_FILE="$out" \
  "$root/packaging/windows/taller.nsi"
echo "Installer written to $out"
