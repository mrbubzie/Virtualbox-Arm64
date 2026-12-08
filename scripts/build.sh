#!/usr/bin/env bash
set -euo pipefail
cd /kit
mkdir -p output work
[[ $(uname -m) == aarch64 ]]
sed -i -E '/^[[:space:]#]*DisableSandbox(Filesystem|Syscalls)?[[:space:]]*$/d' /etc/pacman.conf
sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
pacman-key --init
pacman-key --populate archlinuxarm
pacman -Syu --needed --noconfirm base-devel git curl wget python perl gcc clang llvm lld nasm yasm acpica bison flex libxslt libxml2 openssl zlib libpng libx11 libxext libxmu libxt libxinerama libxcursor libxrandr libxi libxfixes libxkbcommon mesa qt6-base qt6-tools qt6-svg qt6-wayland qt6-scxml sdl2 alsa-lib libpulse libvpx opus libcap linux-api-headers libtpms glslang pam ccache file zip unzip cmake ninja libjpeg-turbo libslirp libssh libvncserver libvorbis libogg xz device-mapper libelf python-setuptools liblzf sdl2_ttf
cc -Wall -Wextra -Werror tests/kvm-probe.c -o output/kvm-probe
pacman -Q > output/build-dependencies.txt
getconf PAGESIZE > output/host-page-size.txt
if [[ -e /dev/kvm ]]; then output/kvm-probe > output/kvm-probe.log 2>&1 || true; else echo 'KVM not exposed to container; runtime untested' > output/kvm-probe.log; fi
git clone --recursive https://github.com/VirtualBox/virtualbox.git work/virtualbox
cd work/virtualbox
if [[ -n ${UPSTREAM_REF:-} ]]; then git checkout "$UPSTREAM_REF"; git submodule update --init --recursive; fi
git rev-parse HEAD > /kit/output/upstream-commit.txt
trap 'for f in configure.log AutoConfig.kmk LocalConfig.kmk; do [[ ! -f "$f" ]] || cp "$f" /kit/output/; done' EXIT
shopt -s nullglob
for p in /kit/patches/*.patch; do git apply --check "$p"; git apply "$p"; done
git diff > /kit/output/applied-changes.diff
echo '=== Preparing native kBuild ==='
export KBUILD_HOST=linux KBUILD_HOST_ARCH=arm64
export KBUILD_TARGET=linux KBUILD_TARGET_ARCH=arm64 KBUILD_TYPE=release
export KBUILD_PATH="$PWD/kBuild"
export PATH="$KBUILD_PATH/bin/linux.arm64:$PATH"
if [[ ! -x "$KBUILD_PATH/bin/linux.arm64/kmk" ]]; then
  (cd "$KBUILD_PATH"; make -f bootstrap.gmk CC="gcc -std=gnu17" CFLAGS="-O2 -g -std=gnu17") 2>&1 | tee /kit/output/kbuild-bootstrap.log
fi
if [[ ! -x "$KBUILD_PATH/bin/linux.arm64/kmk" ]]; then
  find "$KBUILD_PATH" -name kmk -type f | tee /kit/output/kbuild-locations.txt
  echo 'Native kBuild bootstrap did not produce expected executable'; exit 1
fi
file "$KBUILD_PATH/bin/linux.arm64/kmk" | tee /kit/output/kbuild-architecture.txt
kmk --version
if [[ -f configure.py ]]; then cfg=(python3 configure.py); else cfg=(./configure); fi
"${cfg[@]}" --help > /kit/output/configure-help.txt 2>&1 || true
grep -RInE 'KVM_ARM_VCPU_INIT|KVM_ARM_PREFERRED_TARGET|KVM_GET_ONE_REG|KVM_SET_ONE_REG|KVM_RUN' src/VBox/VMM > /kit/output/kvm-audit.txt || true
opts=()
for opt in --disable-java --disable-openwatcom --disable-gsoap --disable-gsoapsources --disable-makeself --disable-docs --disable-hardening --disable-additions --disable-validationkit --disable-dtrace --disable-kmods --with-kvm; do
  if grep -Fq -- "$opt" /kit/output/configure-help.txt; then opts+=("$opt"); fi
done
opts+=("--with-kbuild-path=$KBUILD_PATH")
"${cfg[@]}" "${opts[@]}" 2>&1 | tee /kit/output/configure-output.log
cat >> LocalConfig.kmk <<'CONFIG'
VBOX_WITH_NATIVE_NEM = 1
VBOX_WITH_DRIVERLESS_NEM_FALLBACK = 1
VBOX_WITH_DRIVERLESS_FORCED = 1
VBOX_WITH_INTNET_SERVICE_IN_R3 = 1
CONFIG
set +u
source ./env.sh
set -u
jobs=${BUILD_JOBS:-2}; [[ $jobs =~ ^[0-9]+$ ]]; if [[ $jobs == 0 ]]; then jobs=$(nproc); fi
kmk -j"$jobs" 2>&1 | tee /kit/output/compile.log
bash /kit/scripts/package.sh "$PWD"
