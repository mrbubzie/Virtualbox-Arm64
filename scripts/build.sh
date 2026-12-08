#!/usr/bin/env bash
set -euo pipefail
[[ $(uname -m) == aarch64 ]] || { echo 'Native ARM64 required'; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/output" "$root/work"
exec > >(tee "$root/output/build.log") 2>&1
cd "$root/work"
version=${VBOX_VERSION:-7.2.22}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
base=https://download.virtualbox.org/virtualbox/$version
archive=VirtualBox-$version.tar.bz2
curl -fL --retry 3 -o "$archive" "$base/$archive"
curl -fL --retry 3 -o SHA256SUMS "$base/SHA256SUMS"
grep -E "[ *]${archive//./\\.}$" SHA256SUMS > source.sha256
sha256sum -c source.sha256
tar -xf "$archive"
cd "VirtualBox-$version"
find src/VBox/VMM -iname '*NEM*' -o -iname '*arm*' > "$root/output/backend-files.txt"
./configure --help > "$root/output/configure-help.txt"
./configure --disable-hardening --disable-docs --disable-java 2>&1 | tee "$root/output/configure.log"
set +u
source ./env.sh
set -u
kmk -j"${BUILD_JOBS:-2}" 2>&1 | tee "$root/output/compile.log"
find out -type f -name VBoxManage -exec file {} \; | tee "$root/output/binaries.txt"
