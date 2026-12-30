#!/bin/bash
# Builds the Arch Linux package of Taller with makepkg.
#
# Run as a normal user (not root) on Arch with base-devel and the Qt 6,
# libvterm and git dependencies installed.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
version="${VERSION:-$(sed -n 's/^project(taller VERSION \([^ ]*\).*/\1/p' "$root/CMakeLists.txt")}"
output_dir="${OUTPUT_DIR:-$root/dist}"
work_dir="${BUILD_DIR:-$root/build-arch-pkg}"
pkgdir="$work_dir/taller-$version"

rm -rf "$work_dir"
mkdir -p "$pkgdir" "$output_dir"

# Build the source tarball from the current checkout, so the package always
# matches the commit being released even before a tag exists.
git -C "$root" -c safe.directory='*' archive --format=tar.gz --prefix="taller-$version/" \
  -o "$pkgdir/taller-$version.tar.gz" HEAD
sed "s/^pkgver=.*/pkgver=$version/" "$root/packaging/arch/PKGBUILD" > "$pkgdir/PKGBUILD"

cd "$pkgdir"
makepkg --force --nodeps --noconfirm --cleanbuild --clean
built="$(ls -t taller-"$version"-*.pkg.tar.zst | head -1)"
cp -f "$built" "$output_dir/Taller-$version-x86_64.pkg.tar.zst"
echo "Package written to $output_dir/Taller-$version-x86_64.pkg.tar.zst"
