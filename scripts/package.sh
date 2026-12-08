#!/usr/bin/env bash

set -Eeuo pipefail

export LC_ALL=C

OUT=/kit/output

cd "${1:?VirtualBox source directory required}"

SRC="$PWD"

mkdir -p "$OUT"

echo "=== Locating compiled ARM64 binaries ==="

bin=""

while IFS= read -r candidate; do

    d="$(dirname "$candidate")"

    if [[ -f "$d/VirtualBox" ]] &&
       [[ -f "$d/VBoxHeadless" ]] &&
       file "$candidate" | grep -qi aarch64
    then
        bin="$d"
        break
    fi

done < <(find "$SRC/out" -type f -name VBoxManage)

if [[ -z "$bin" ]]; then
    echo "ERROR: Complete native ARM64 binary directory not found."
    exit 1
fi

echo "Binary directory: $bin"

echo "=== Verifying binary architecture ==="

: > "$OUT/architecture.txt"

for name in VirtualBox VBoxManage VBoxHeadless; do

    file "$bin/$name" \
        | tee -a "$OUT/architecture.txt"

    if ! file "$bin/$name" | grep -qi aarch64; then
        echo "ERROR: $name is not an ARM64 binary."
        exit 1
    fi

done

echo "=== Checking shared library dependencies ==="

export LD_LIBRARY_PATH="$bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

: > "$OUT/linkage.txt"

for name in VirtualBox VBoxManage VBoxHeadless; do

    echo "=== $name ===" >> "$OUT/linkage.txt"

    ldd "$bin/$name" >> "$OUT/linkage.txt"

done

if grep -q 'not found' "$OUT/linkage.txt"; then
    cat "$OUT/linkage.txt"
    echo "ERROR: Missing runtime libraries."
    exit 1
fi

echo "=== Testing VBoxManage ==="

"$bin/VBoxManage" --version \
    | tee "$OUT/vbox-version.txt"

echo "=== Preparing package directory ==="

stage="$(mktemp -d)"

trap 'rm -rf "$stage"' EXIT

mkdir -p \
    "$stage/usr/lib/virtualbox" \
    "$stage/usr/bin" \
    "$stage/usr/share/applications" \
    "$stage/usr/share/licenses/virtualbox-arm64-kvm"

cp -a "$bin/." "$stage/usr/lib/virtualbox/"

for name in VirtualBox VBoxManage VBoxHeadless; do

    cat > "$stage/usr/bin/$name" <<EOF
#!/bin/sh
export LD_LIBRARY_PATH="/usr/lib/virtualbox\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
exec /usr/lib/virtualbox/$name "\$@"
EOF

    chmod 755 "$stage/usr/bin/$name"

done

echo "=== Installing desktop launcher ==="

cat > "$stage/usr/share/applications/virtualbox.desktop" <<'DESKTOP'
[Desktop Entry]
Name=VirtualBox
GenericName=Virtual Machine Manager
Comment=Run and manage virtual machines
Exec=VirtualBox %U
Icon=virtualbox
Terminal=false
Type=Application
Categories=System;Emulator;
StartupNotify=true
DESKTOP

echo "=== Installing application icon ==="

icon="$(find "$SRC/src/VBox/Frontends/VirtualBox" \
    -type f \
    -name 'VirtualBox_48px.png' \
    -print -quit)"

if [[ -n "$icon" ]]; then

    install -Dm644 "$icon" \
        "$stage/usr/share/icons/hicolor/48x48/apps/virtualbox.png"

fi

echo "=== Installing licenses ==="

for license in COPYING LICENSE COPYING.GPL; do

    if [[ -f "$SRC/$license" ]]; then

        cp "$SRC/$license" \
            "$stage/usr/share/licenses/virtualbox-arm64-kvm/"

    fi

done

echo "=== Generating package metadata ==="

commit="$(git rev-parse --short HEAD)"

revision="$(git rev-list --count HEAD)"

pkgname="virtualbox-arm64-kvm"

pkgver="0.1.r${revision}.${commit}"

pkgrel="1"

version="${pkgver}-${pkgrel}"

size="$(du -sb "$stage" | cut -f1)"

{
    echo "pkgname = $pkgname"
    echo "pkgbase = $pkgname"
    echo "pkgver = $version"
    echo "pkgdesc = Experimental native ARM64 VirtualBox development build"
    echo "url = https://www.virtualbox.org/"
    echo "builddate = $(date +%s)"
    echo "packager = GitHub Actions"
    echo "size = $size"
    echo "arch = aarch64"
    echo "license = GPL-3.0-only"
    echo "conflict = virtualbox"

    for dep in \
        glibc \
        gcc-libs \
        qt6-base \
        qt6-svg \
        qt6-scxml \
        libx11 \
        libxext \
        libxmu \
        libxt \
        libxinerama \
        libxcursor \
        libxrandr \
        libxi \
        libxfixes \
        libxkbcommon \
        mesa \
        openssl \
        openssl-3 \
        curl \
        libxml2 \
        libxslt \
        libpng \
        libjpeg-turbo \
        zlib \
        alsa-lib \
        libpulse \
        libvpx \
        opus \
        libtpms \
        libslirp \
        libssh \
        libvorbis \
        libogg \
        libcap \
        device-mapper \
        sdl2-compat \
        pam
    do

        echo "depend = $dep"

    done

} > "$stage/.PKGINFO"

echo "=== Creating Arch Linux package ==="

pkg="$OUT/${pkgname}-${version}-aarch64.pkg.tar.zst"

bsdtar --zstd \
    -cf "$pkg" \
    -C "$stage" \
    .PKGINFO usr

echo "=== Verifying generated package ==="

pacman -Qip "$pkg" \
    | tee "$OUT/package-info.txt"

echo "=== Generating package checksums ==="

cd "$OUT"

sha256sum ./*.pkg.tar.zst > SHA256SUMS

echo "=== Package successfully created ==="

ls -lh "$pkg"

cat SHA256SUMS