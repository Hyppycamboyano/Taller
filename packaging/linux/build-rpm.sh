#!/bin/bash
# Builds a Fedora/RHEL/openSUSE .rpm package of Taller with rpmbuild.
#
# Run it on the distribution you are targeting with rpm-build, cmake, a C++
# compiler, Qt 6, libvterm and git installed.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${VERSION:-$(sed -n 's/^project(taller VERSION \([^ ]*\).*/\1/p' "$root/CMakeLists.txt")}"
output_dir="${OUTPUT_DIR:-$root/dist}"
topdir="${BUILD_DIR:-$root/build-rpm}"
srcdir="$topdir/SOURCES"

rm -rf "$topdir"
mkdir -p "$srcdir" "$topdir/SPECS" "$topdir/BUILD" "$topdir/BUILDROOT" "$topdir/RPMS" "$topdir/SRPMS" "$output_dir"

git -C "$root" -c safe.directory='*' archive --format=tar.gz --prefix="taller-$version/" \
  -o "$srcdir/taller-$version.tar.gz" HEAD
cp "$root/packaging/rpm/taller.spec" "$topdir/SPECS/taller.spec"

rpmbuild --define "_topdir $topdir" --define "taller_version $version" \
  -bb "$topdir/SPECS/taller.spec"
built="$(find "$topdir/RPMS" -name "taller-$version-*.rpm" | head -1)"
cp -f "$built" "$output_dir/Taller-$version-x86_64.rpm"
echo "Package written to $output_dir/Taller-$version-x86_64.rpm"
