#!/usr/bin/env bash
set -euo pipefail

cd /kit
mkdir -p output work

echo "=== Checking host architecture ==="

[[ $(uname -m) == aarch64 ]]

echo "=== Fixing pacman sandbox for Docker ==="

sed -i -E \
  '/^[[:space:]#]*DisableSandbox(Filesystem|Syscalls)?[[:space:]]*$/d' \
  /etc/pacman.conf

sed -i '/^\[options\]/a DisableSandbox' \
  /etc/pacman.conf

echo "=== Initializing Arch Linux ARM keyring ==="

pacman-key --init
pacman-key --populate archlinuxarm

echo "=== Installing build dependencies ==="

pacman -Syu --needed --noconfirm \
  base-devel \
  git \
  curl \
  wget \
  python \
  perl \
  gcc \
  clang \
  llvm \
  lld \
  nasm \
  yasm \
  acpica \
  bison \
  flex \
  libxslt \
  libxml2 \
  openssl \
  zlib \
  libpng \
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
  qt6-base \
  qt6-tools \
  qt6-svg \
  qt6-wayland \
  qt6-scxml \
  sdl2 \
  alsa-lib \
  libpulse \
  libvpx \
  opus \
  libcap \
  linux-api-headers \
  libtpms \
  glslang \
  pam \
  ccache \
  file \
  zip \
  unzip

echo "=== Building ARM64 KVM diagnostic utility ==="

cc -Wall -Wextra -Werror \
  tests/kvm-probe.c \
  -o output/kvm-probe

pacman -Q > output/build-dependencies.txt

getconf PAGESIZE > output/host-page-size.txt

echo "=== Checking KVM availability ==="

if [[ -e /dev/kvm ]]; then
  output/kvm-probe \
    > output/kvm-probe.log 2>&1 || true
else
  echo 'KVM not exposed to container; runtime untested' \
    > output/kvm-probe.log
fi

echo "=== Downloading Oracle VirtualBox source ==="

git clone --recursive \
  https://github.com/VirtualBox/virtualbox.git \
  work/virtualbox

cd work/virtualbox

if [[ -n ${UPSTREAM_REF:-} ]]; then
  git checkout "$UPSTREAM_REF"
  git submodule update --init --recursive
fi

git rev-parse HEAD \
  > /kit/output/upstream-commit.txt

echo "=== Upstream revision ==="

git rev-parse HEAD

collect_diagnostics() {
  local rc=$?

  for f in configure.log AutoConfig.kmk LocalConfig.kmk; do
    if [[ -f "$f" ]]; then
      cp "$f" /kit/output/ || true
    fi
  done

  echo "=== Build exit status: $rc ==="

  exit "$rc"
}

trap collect_diagnostics EXIT

echo "=== Applying ARM64 port patches ==="

shopt -s nullglob

for p in /kit/patches/*.patch; do
  echo "Applying $p"
  git apply --check "$p"
  git apply "$p"
done

git diff > /kit/output/applied-changes.diff

echo "=== Auditing upstream configure options ==="

if ./configure --help \
    > /kit/output/configure-help.txt 2>&1; then

  echo "Configure help completed successfully."

else

  rc=$?
  echo "Configure help returned exit code $rc."
  echo "Continuing to actual configuration."

fi

cat /kit/output/configure-help.txt

echo "=== Auditing ARM64 KVM implementation ==="

grep -RInE \
  'KVM_ARM_VCPU_INIT|KVM_ARM_PREFERRED_TARGET|KVM_GET_ONE_REG|KVM_SET_ONE_REG|KVM_CAP_ARM_VM_IPA_SIZE|KVM_RUN' \
  src/VBox/VMM \
  > /kit/output/kvm-audit.txt || true

echo "=== Configuring VirtualBox ==="

opts=(
  --disable-kmods
  --disable-docs
  --disable-java
  --disable-hardening
)

if grep -q -- '--with-kvm' \
  /kit/output/configure-help.txt; then

  opts+=(--with-kvm)

fi

printf 'Configure arguments: %s\n' "${opts[*]}"

if ./configure "${opts[@]}" \
    2>&1 | tee /kit/output/configure-output.log; then

  echo "VirtualBox configuration completed."

else

  echo "=== VIRTUALBOX CONFIGURATION FAILED ==="

  if [[ -f configure.log ]]; then
    echo "=== Last 150 lines of configure.log ==="
    tail -n 150 configure.log
  fi

  exit 1

fi

echo "=== Configuring native execution backend ==="

cat >> LocalConfig.kmk <<'CONFIG'
VBOX_WITH_NATIVE_NEM = 1
VBOX_WITH_DRIVERLESS_NEM_FALLBACK = 1
VBOX_WITH_DRIVERLESS_FORCED = 1
VBOX_WITH_INTNET_SERVICE_IN_R3 = 1
CONFIG

echo "=== LocalConfig.kmk ==="

cat LocalConfig.kmk

echo "=== Loading kBuild environment ==="

set +u
source ./env.sh
set -u

jobs=${BUILD_JOBS:-8}

[[ $jobs =~ ^[0-9]+$ ]]

if [[ $jobs == 0 ]]; then
  jobs=$(nproc)
fi

echo "=== Build configuration ==="

echo "Architecture: $(uname -m)"
echo "CPU cores: $(nproc)"
echo "Build jobs: $jobs"
echo "Page size: $(getconf PAGESIZE)"

free -h
df -h /kit

echo "=== Checking kBuild ==="

command -v kmk
kmk --version

echo "=== Compiling VirtualBox ARM64 ==="

if kmk -j"$jobs" \
    2>&1 | tee /kit/output/compile.log; then

  echo "=== Compilation completed successfully ==="

else

  echo "=== VIRTUALBOX COMPILATION FAILED ==="

  grep -nEi \
    'error:|fatal error:|undefined reference|Error [0-9]+|No rule to make target' \
    /kit/output/compile.log \
    > /kit/output/compile-errors.txt || true

  tail -n 150 /kit/output/compile.log

  exit 1

fi

echo "=== Generating Arch Linux ARM package ==="

bash /kit/scripts/package.sh "$PWD"

echo "=== Build completed ==="

ls -lh /kit/output/
