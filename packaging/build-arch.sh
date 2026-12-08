#!/bin/sh
# builds waytator-arch-<arch>.pkg.tar.zst from the commit checked out here, into the folder given, for Arch
# Linux. it installs build dependencies with pacman and runs makepkg via a temporary non-root user, so it's
# meant for a throwaway container run as root, as in CI
set -eu

mkdir -p "$1"
out=$(cd "$1" && pwd)
repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
version=$(sed -n "s/^  version: '\(.*\)',$/\1/p" "$repo/meson.build")
#meson's version may carry a package revision after a hyphen, 1.7.0-2, which pacman and rpm don't allow inside
#the version itself, so it's split into the upstream version and the release
pkgver=${version%%-*}
case $version in
  *-*) pkgrel=${version#*-} ;;
  *) pkgrel=1 ;;
esac
commit_time=$(git -C "$repo" log -1 --format=%ct)
arch=$(uname -m)

work=$(mktemp -d)
chmod 777 "$work"
src="$work/source"
mkdir -p "$src"
git -C "$repo" archive HEAD | tar -x -C "$src"

cleanup() {
  userdel -r builder 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

pacman -Syu --noconfirm --needed \
  base-devel git meson ninja pkgconf \
  glib2 gtk4 libadwaita gtk4-layer-shell wayland wayland-protocols \
  ffmpeg libva libdrm mesa libglvnd pipewire rubberband dbus

useradd -m -G wheel -s /bin/sh builder
echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/99-builder
chmod 0440 /etc/sudoers.d/99-builder

cat > "$work/PKGBUILD" <<EOF
pkgname=waytator
pkgver=${pkgver}
pkgrel=${pkgrel}
pkgdesc="Wayland screenshot, screen recording, and OCR tool"
arch=('x86_64' 'aarch64')
url="https://github.com/faetalize/waytator"
license=('custom')
depends=(
  glib2 gtk4 libadwaita gtk4-layer-shell wayland
  ffmpeg libva libdrm mesa libglvnd pipewire rubberband dbus
)
makedepends=(meson ninja pkgconf wayland-protocols)
source=()

prepare() {
  cp -a "$src/." "\$srcdir/waytator"
}

build() {
  arch-meson "\$srcdir/waytator" build
  meson compile -C build
}

package() {
  meson install -C build --destdir "\$pkgdir"
}
EOF

chown -R builder:builder "$work"

su - builder -c "cd '$work' && SOURCE_DATE_EPOCH='$commit_time' MAKEFLAGS='-j$(nproc)' makepkg -f --noconfirm"
cp "$work"/waytator-"$pkgver"-"$pkgrel"-"$arch".pkg.tar.* "$out/waytator-arch-$arch.pkg.tar.zst"
