#!/bin/bash
# Builds and deploys the Windows bundle of Taller. Run it from an MSYS2 MINGW64
# shell with the Qt 6, libvterm, CMake, Ninja and GCC packages installed.
#
# The result is a ready-to-run folder in dist/Taller-<version>-windows/, which
# packaging/windows/taller.iss turns into the setup .exe with Inno Setup.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${VERSION:-$(sed -n 's/^project(taller VERSION \([^ ]*\).*/\1/p' "$root/CMakeLists.txt")}"
build_dir="${BUILD_DIR:-$root/build-win-pkg}"
stage="${STAGE_DIR:-$root/dist/Taller-$version-windows}"

cmake -S "$root" -B "$build_dir" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DTALLER_BUILD_TESTS=OFF
cmake --build "$build_dir"

rm -rf "$stage"
mkdir -p "$stage"
cp "$build_dir/taller.exe" "$stage/"

windeployqt --release --no-translations --qmldir "$root/src" "$stage/taller.exe"

# windeployqt handles Qt itself; bring along the MinGW runtime and any other
# DLL from the toolchain that the executable needs (for example libvterm).
ldd "$stage/taller.exe" | while read -r line; do
  dll="$(awk '{for (i = 1; i <= NF; i++) if ($i ~ /\.dll$/i) { print $i; exit }}' <<<"$line")"
  path="$(awk '{for (i = 1; i <= NF; i++) if ($i ~ /^\//) { print $i; exit }}' <<<"$line")"
  [ -n "$dll" ] && [ -n "$path" ] && [ -f "$path" ] || continue
  lower="$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    /c/windows/*|/c/program\ files*) continue ;;
  esac
  cp -Lf "$path" "$stage/$dll"
done

echo "Windows bundle written to $stage"
