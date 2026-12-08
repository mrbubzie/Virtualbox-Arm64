#!/usr/bin/env bash
set -euo pipefail
cd /kit
mkdir -p output work
[[ $(uname -m) == aarch64 ]]
sed -i -E '/^[[:space:]#]*DisableSandbox(Filesystem|Syscalls)?[[:space:]]*$/d' /etc/pacman.conf
sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
pacman-key --init
pacman-key --populate archlinuxarm
pacman -Syu --needed --noconfirm base-devel git curl wget python perl gcc clang llvm lld nasm yasm acpica bison flex libxslt libxml2 openssl zlib libpng libx11 libxext libxmu libxt libxinerama libxcursor libxrandr libxi libxfixes libxkbcommon mesa qt6-base qt6-tools qt6-svg qt6-wayland qt6-scxml sdl2-compat openssl-3 alsa-lib libpulse libvpx opus libcap linux-api-headers libtpms glslang pam ccache file zip unzip cmake ninja libjpeg-turbo libslirp libssh libvncserver libvorbis libogg xz device-mapper libelf python-setuptools liblzf sdl2_ttf docbook-xml docbook-xsl
# Arch Qt6 may install host tools in libexec rather than bin.
echo '=== Resolving Qt6 host tools ==='
mkdir -p /usr/lib/qt6/bin
for tool in rcc moc uic lrelease lupdate qmlcachegen qmltyperegistrar qmake qdbusxml2cpp qdbuscpp2xml; do
  dest="/usr/lib/qt6/bin/$tool"
  if [[ ! -x "$dest" ]]; then
    for candidate in "/usr/lib/qt6/$tool" "/usr/lib/qt6/libexec/$tool" "/usr/bin/$tool-qt6" "/usr/bin/qt6-$tool"; do
      if [[ -x "$candidate" ]]; then
        ln -sfn "$candidate" "$dest"
        break
      fi
    done
  fi
  if [[ -x "$dest" ]]; then printf '%s -> %s\n' "$dest" "$(readlink -f "$dest")"; fi
done | tee output/qt6-tools.txt
for tool in rcc moc uic lrelease; do
  test -x "/usr/lib/qt6/bin/$tool" || { echo "Missing Qt6 tool: $tool"; pacman -Ql qt6-base qt6-tools | grep -E "/(rcc|moc|uic|lrelease)$" || true; exit 1; }
  version_flag=--version
  [[ "$tool" != lrelease ]] || version_flag=-version
  if ! "/usr/lib/qt6/bin/$tool" "$version_flag" 2>&1 | tee -a output/qt6-tools.txt; then
    printf 'Warning: %s version diagnostic failed; executable exists\n' "$tool" | tee -a output/qt6-tools.txt
  fi
done
cc -Wall -Wextra -Werror tests/kvm-probe.c -o output/kvm-probe
pacman -Q > output/build-dependencies.txt
getconf PAGESIZE > output/host-page-size.txt
if [[ -c /dev/kvm ]]; then
  if output/kvm-probe > output/kvm-probe.log 2>&1; then echo PASS; else echo FAIL; fi > output/kvm-status.txt
else echo SKIPPED > output/kvm-status.txt; echo "KVM unavailable; runtime untested" > output/kvm-probe.log; fi
git clone --recursive https://github.com/VirtualBox/virtualbox.git work/virtualbox
cd work/virtualbox
git checkout "${UPSTREAM_REF:-b6bea72111fcff48f31c57c9f66365b1d3301bb9}"
git submodule update --init --recursive
git rev-parse HEAD > /kit/output/upstream-commit.txt
git submodule status --recursive > /kit/output/submodules.txt
{
  gcc --version || echo 'Warning: GCC version query failed'
  clang --version || echo 'Warning: Clang version query failed'
  pkg-config --modversion openssl || echo 'Warning: OpenSSL pkg-config query failed'
  pacman -Ql openssl-3 || echo 'Warning: OpenSSL 3 inventory failed'
} > /kit/output/toolchain.txt 2>&1
trap 'for f in configure.log AutoConfig.kmk LocalConfig.kmk; do [[ ! -f "$f" ]] || cp "$f" /kit/output/; done' EXIT
shopt -s nullglob
for p in /kit/patches/*.patch; do git apply --check "$p"; git apply "$p"; done
git diff > /kit/output/applied-changes.diff
echo '=== Preparing native kBuild ==='
export KBUILD_HOST=linux KBUILD_HOST_ARCH=arm64
export KBUILD_TARGET=linux KBUILD_TARGET_ARCH=arm64 KBUILD_TYPE=release
# Locate the actual makefile root, not the outer Git repository.
repo="$PWD/kBuild"
export KBUILD_PATH=""
for candidate in "$repo/kBuild" "$repo" /kit/bootstrap/usr/share/kBuild /kit/bootstrap/usr/share/kbuild; do
  if [[ -f "$candidate/header.kmk" && -f "$candidate/footer.kmk" && -f "$candidate/rules.kmk" ]]; then
    KBUILD_PATH="$candidate"; break
  fi
done
[[ -n "$KBUILD_PATH" ]] || { find "$repo" /kit/bootstrap -name header.kmk; exit 1; }
mkdir -p "$KBUILD_PATH/bin/linux.arm64"
for tool in /kit/bootstrap/usr/bin/k*; do
  [[ -f "$tool" && -x "$tool" ]] || continue
  cp -L "$tool" "$KBUILD_PATH/bin/linux.arm64/"
done
for tool in kmk kmk_ash; do
  test -x "$KBUILD_PATH/bin/linux.arm64/$tool"
  file "$KBUILD_PATH/bin/linux.arm64/$tool"
done
"$KBUILD_PATH/bin/linux.arm64/kmk_ash" -c 'exit 0'
printf 'KBUILD_PATH=%s\n' "$KBUILD_PATH" | tee /kit/output/kbuild-layout.txt
ls -l "$KBUILD_PATH" "$KBUILD_PATH/bin/linux.arm64" >> /kit/output/kbuild-layout.txt
export KBUILD_BIN_PATH="$KBUILD_PATH/bin/linux.arm64"
export PATH="$KBUILD_BIN_PATH:$PATH"
file "$KBUILD_PATH/bin/linux.arm64/kmk" | tee /kit/output/kbuild-architecture.txt
kmk --version | tee /kit/output/kbuild-version.txt
if [[ -f configure.py ]]; then cfg=(python3 configure.py); else cfg=(./configure); fi
"${cfg[@]}" --help > /kit/output/configure-help.txt 2>&1 || true
grep -RInE 'KVM_ARM_VCPU_INIT|KVM_ARM_PREFERRED_TARGET|KVM_GET_ONE_REG|KVM_SET_ONE_REG|KVM_RUN' src/VBox/VMM > /kit/output/kvm-audit.txt || true
opts=(--disable-docs --disable-hardening --disable-additions --disable-validationkit --disable-dtrace)
for opt in --disable-java --disable-openwatcom --disable-gsoap --disable-gsoapsources --disable-makeself; do
  if grep -Fq -- "$opt" /kit/output/configure-help.txt; then opts+=("$opt"); fi
done
# Record the actual detection implementation for troubleshooting.
grep -RInE 'No suitable kBuild path|KBUILD_BIN_PATH|with-kbuild-path' configure.py configure* 2>/dev/null > /kit/output/kbuild-detection.txt || true
# Oracle r115360 requires the makefile root and bin/linux.arm64 beneath it.
"${cfg[@]}" "${opts[@]}" "--with-kbuild-path=$KBUILD_PATH" 2>&1 | tee /kit/output/configure-output.log
cat >> LocalConfig.kmk <<'CONFIG'
VBOX_WITH_VBOXDRV =
VBOX_WITH_R0_MODULES =
VBOX_WITH_NATIVE_NEM = 1
VBOX_WITH_DRIVERLESS_NEM_FALLBACK = 1
VBOX_WITH_DRIVERLESS_FORCED = 1
VBOX_WITH_INTNET_SERVICE_IN_R3 = 1
VBOX_WITH_INTNET_SERVICE_IN_R3_LOCALIPC = 1
CONFIG
# Suppress host module test macro, not user-space compilation.
# Override on the command line so later makefile definitions cannot restore it.
xmlcatalog /etc/xml/catalog 'http://www.oasis-open.org/docbook/xml/4.5/docbookx.dtd' > /kit/output/docbook-catalog.txt
set +u
source ./env.sh
set -u
jobs=${BUILD_JOBS:-4}; [[ $jobs =~ ^(0|[1-9][0-9]{0,2})$ ]]; if (( jobs == 0 || jobs > $(nproc) )); then jobs=$(nproc); fi
# Wrap only g++ invocations for the two affected translation units.
mkdir -p /kit/work/compiler-compat
real_cxx=$(command -v g++)
export VBOX_REAL_CXX="$real_cxx"
cat > /kit/work/compiler-compat/g++ <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
extra=()
for arg in "$@"; do
  case "$arg" in
    */IEMAllN8veRecompiler.cpp) extra+=(-Wno-error=stringop-overflow);;
    */IEMAllThrdFuncs-x86.cpp) extra+=(-Wno-error=maybe-uninitialized);;
    */ConsoleImpl.cpp) extra+=(-Wno-error=maybe-uninitialized);;
  esac
done
if (( ${#extra[@]} )); then printf 'GCC compatibility: %s\n' "${extra[*]}" >&2; fi
exec "$VBOX_REAL_CXX" "$@" "${extra[@]}"
WRAPPER
chmod +x /kit/work/compiler-compat/g++
export PATH="/kit/work/compiler-compat:$PATH"
if ! kmk -j"$jobs" VBOX_LINUX_KMOD_TEST_BUILD_RULE_FN= 2>&1 | tee /kit/output/compile.log; then
  grep -nEi "fatal error:|error:|undefined reference|No rule to make target|Command not found" /kit/output/compile.log > /kit/output/compile-errors.txt || true
  exit 1
fi
bash /kit/scripts/package.sh "$PWD"
