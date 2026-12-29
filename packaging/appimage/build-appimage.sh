#!/bin/bash
# Builds a self-contained AppImage of Taller.
#
# Requirements: cmake, ninja or make, a C++ compiler, Qt 6 development
# packages, libvterm, and network access the first time to download
# linuxdeploy and its Qt plugin into packaging/appimage/tools.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
arch="${ARCH:-$(uname -m)}"
if [ "$arch" != "x86_64" ]; then
  echo "This script downloads x86_64 linuxdeploy tools; set ARCH/TOOLS_DIR for another architecture." >&2
  exit 1
fi

build_dir="${BUILD_DIR:-$root/build-appimage}"
appdir="${APPDIR:-$root/packaging/appimage/Taller.AppDir}"
tools_dir="${TOOLS_DIR:-$root/packaging/appimage/tools}"
output_dir="${OUTPUT_DIR:-$root/dist}"
version="$(sed -n 's/.*setApplicationVersion("\([^"]*\)").*/\1/p' "$root/src/main.cpp")"

mkdir -p "$tools_dir" "$output_dir"
export APPIMAGE_EXTRACT_AND_RUN=1

fetch_tool() {
  local name="$1" url="$2"
  if [ ! -x "$tools_dir/$name" ]; then
    echo "Downloading $name…"
    curl -L --fail --retry 3 -o "$tools_dir/$name" "$url"
    chmod +x "$tools_dir/$name"
  fi
}

linuxdeploy="$tools_dir/linuxdeploy-$arch.AppImage"
qt_plugin="$tools_dir/linuxdeploy-plugin-qt-$arch.AppImage"
fetch_tool "linuxdeploy-$arch.AppImage" \
  "https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-$arch.AppImage"
fetch_tool "linuxdeploy-plugin-qt-$arch.AppImage" \
  "https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-$arch.AppImage"

cmake -S "$root" -B "$build_dir" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DTALLER_BUILD_TESTS=OFF
cmake --build "$build_dir" -j"$(nproc)"

rm -rf "$appdir"
DESTDIR="$appdir" cmake --install "$build_dir"

# Make sure libvterm travels with the AppImage even on systems without it.
vterm="$(ldd "$build_dir/taller" | awk '/libvterm/{print $3}')"
if [ -n "$vterm" ] && [ -f "$vterm" ]; then
  mkdir -p "$appdir/usr/lib"
  cp -L "$vterm" "$appdir/usr/lib/"
fi

export QML_SOURCES_PATHS="$root/src"
export EXTRA_QT_PLUGINS="svg;iconengines;imageformats;platforms;wayland"
cd "$output_dir"
"$linuxdeploy" \
  --appdir "$appdir" \
  --plugin qt \
  --desktop-file "$appdir/usr/share/applications/taller.desktop" \
  --icon-file "$appdir/usr/share/icons/hicolor/scalable/apps/taller.svg" \
  --output appimage
generated="$(ls -t Taller-*.AppImage 2>/dev/null | head -1 || true)"
if [ -n "$generated" ] && [ "$generated" != "Taller-$version-$arch.AppImage" ]; then
  mv -f "$generated" "Taller-$version-$arch.AppImage"
fi
echo "AppImage written to $output_dir"
