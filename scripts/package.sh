#!/usr/bin/env bash
set -euo pipefail
cd "$1"
mapfile -t candidates < <(find out -type f -name VBoxManage)
bin=''
for candidate in "${candidates[@]}"; do
  d=$(dirname "$candidate")
  if [[ -f $d/VirtualBox && -f $d/VBoxHeadless ]] && file "$candidate" | grep -qi aarch64; then bin=$d; break; fi
done
[[ -n $bin ]] || { echo 'Complete native binary directory not found'; exit 1; }
for name in VBoxManage VirtualBox VBoxHeadless VBoxIntNetSwitch; do file "$bin/$name" | tee -a /kit/output/architecture.txt; file "$bin/$name" | grep -qi aarch64; done
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/usr/lib/virtualbox" "$stage/usr/bin" "$stage/usr/share/licenses/virtualbox-arm64-kvm"
cp -a "$bin/." "$stage/usr/lib/virtualbox/"
for name in VBoxManage VirtualBox VBoxHeadless; do ln -s "../lib/virtualbox/$name" "$stage/usr/bin/$name"; done
for f in COPYING LICENSE; do if [[ -f $f ]]; then cp "$f" "$stage/usr/share/licenses/virtualbox-arm64-kvm/"; fi; done
version="0.1.r$(git rev-list --count HEAD).$(git rev-parse --short HEAD)-1"
{
 echo 'pkgname = virtualbox-arm64-kvm'; echo 'pkgbase = virtualbox-arm64-kvm'; echo "pkgver = $version"; echo 'pkgdesc = Experimental unhardened ARM64 VirtualBox development build'; echo "builddate = $(date +%s)"; echo 'packager = GitHub Actions'; echo "size = $(du -sb "$stage" | cut -f1)"; echo 'arch = aarch64'; echo 'license = GPL-3.0-only';
 for dep in glibc gcc-libs qt6-base qt6-svg qt6-scxml libx11 libxext libxmu libxt libxinerama libxcursor libxrandr libxi libxfixes libxkbcommon mesa openssl curl libxml2 libxslt libpng zlib alsa-lib libpulse libvpx opus libtpms sdl2 pam; do echo "depend = $dep"; done
} > "$stage/.PKGINFO"
# Basic runtime linkage and CLI check, not a VM boot test.
ldd "$bin/VBoxManage" > /kit/output/linkage.txt
if grep -q 'not found' /kit/output/linkage.txt; then exit 1; fi
LD_LIBRARY_PATH="$(realpath "$bin")" "$bin/VBoxManage" --version > /kit/output/vbox-version.txt
pkg="/kit/output/virtualbox-arm64-kvm-$version-aarch64.pkg.tar.zst"
bsdtar --zstd -cf "$pkg" -C "$stage" .PKGINFO usr
pacman -Qip "$pkg" > /kit/output/package-info.txt
cd /kit/output
sha256sum *.pkg.tar.zst > SHA256SUMS
