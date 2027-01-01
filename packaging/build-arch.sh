#!/bin/sh

set -eu

mkdir -p "$1"
out=$(cd "$1" && pwd)
repo=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
version=$(sed -n "s/^  version: '\(.*\)',$/\1/p" "$repo/meson.build")

base=${version%%-*}
case $version in
  *-*) pkgrel=${version#*-} ;;
  *) pkgrel=1 ;;
esac

if [ "$(git -C "$repo" rev-parse --is-shallow-repository)" = true ]; then
  echo "$0: needs the full git history, this clone is shallow" >&2
  exit 1
fi
commits=$(git -C "$repo" rev-list --count HEAD)
hash=$(git -C "$repo" rev-parse --short=7 HEAD)
pkgver=$base.r$commits.g$hash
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
cp "$work"/waytator-"$pkgver"-"$pkgrel"-"$arch".pkg.tar.zst "$out/"
