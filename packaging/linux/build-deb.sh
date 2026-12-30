#!/bin/bash
# Builds a Debian/Ubuntu .deb package of Taller.
#
# Run it on the distribution you are targeting (for example Ubuntu 24.04) with
# the Qt 6, libvterm and dpkg-dev build dependencies installed.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${VERSION:-$(sed -n 's/^project(taller VERSION \([^ ]*\).*/\1/p' "$root/CMakeLists.txt")}"
arch="${DEB_ARCH:-amd64}"
build_dir="${BUILD_DIR:-$root/build-deb}"
stage="$build_dir/stage"
output_dir="${OUTPUT_DIR:-$root/dist}"
deb="$output_dir/Taller-$version-$arch.deb"

cmake -S "$root" -B "$build_dir" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=/usr \
  -DTALLER_BUILD_TESTS=OFF
cmake --build "$build_dir" -j"$(nproc)"

rm -rf "$stage"
mkdir -p "$stage/DEBIAN"
DESTDIR="$stage" cmake --install "$build_dir"
install -d "$stage/usr/share/doc/taller"
install -m644 "$root/LICENSE" "$stage/usr/share/doc/taller/copyright"

shlibs=""
if command -v dpkg-shlibdeps >/dev/null 2>&1; then
  deps_dir="$build_dir/deb-shlibdeps"
  rm -rf "$deps_dir"
  mkdir -p "$deps_dir/debian"
  printf 'Source: taller\n\nPackage: taller\nArchitecture: any\n' > "$deps_dir/debian/control"
  shlibs="$(cd "$deps_dir" && dpkg-shlibdeps -O "$stage/usr/bin/taller" 2>/dev/null \
            | sed -n 's/^shlibs:Depends=//p')"
fi
if [ -z "$shlibs" ]; then
  echo "dpkg-shlibdeps did not report the shared-library dependencies." >&2
  exit 1
fi

# What the binary links against does not cover the QML modules and plugins it
# loads at runtime.
qml_deps="qml6-module-qtqml, qml6-module-qtqml-models, qml6-module-qtqml-workerscript, qml6-module-qtquick, qml6-module-qtquick-controls, qml6-module-qtquick-layouts, qml6-module-qtquick-window, qml6-module-qtquick-templates, qt6-qpa-plugins, libqt6svg6"
depends="$shlibs, $qml_deps, git"
installed_size="$(du -sk "$stage/usr" | awk '{print $1}')"

cat > "$stage/DEBIAN/control" <<EOF
Package: taller
Version: $version
Section: editors
Priority: optional
Architecture: $arch
Maintainer: Hyppycamboyano <hyppycamboyano@users.noreply.github.com>
Installed-Size: $installed_size
Depends: $depends
Recommends: poppler-utils
Homepage: https://github.com/Hyppycamboyano/Taller
Description: Work on local and GitHub projects with git, editor, terminal and opencode
 Taller is a desktop workspace for local and GitHub projects: file explorer
 and tabbed editor with syntax highlighting, search and replace, optional
 split view, Markdown/HTML/image/PDF preview, git, GitHub integration, tasks,
 and a bottom dock with terminal and opencode.
EOF

install -d "$output_dir"
dpkg-deb --root-owner-group --build "$stage" "$deb"
echo "Package written to $deb"
