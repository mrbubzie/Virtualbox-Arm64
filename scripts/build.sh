
#!/usr/bin/env bash
set -Eeuo pipefail

export LC_ALL=C

cd /kit

mkdir -p output work

OUT=/kit/output
SRC=/kit/work/virtualbox

collect_logs() {
    local rc=$?

    for f in configure.log AutoConfig.kmk LocalConfig.kmk env.sh; do
        if [[ -f "$SRC/$f" ]]; then
            cp "$SRC/$f" "$OUT/" || true
        fi
    done

    echo "=== Build exit status: $rc ==="
    exit "$rc"
}

trap collect_logs EXIT

echo "=== Checking native ARM64 architecture ==="

if [[ "$(uname -m)" != "aarch64" ]]; then
    echo "ERROR: Native ARM64 host required."
    exit 1
fi

echo "=== Configuring compilation jobs ==="

JOBS="${BUILD_JOBS:-8}"

if [[ ! "$JOBS" =~ ^[0-9]+$ ]]; then
    echo "ERROR: Invalid BUILD_JOBS."
    exit 1
fi

if [[ "$JOBS" == "0" ]]; then
    JOBS="$(nproc)"
fi

if (( JOBS > $(nproc) )); then
    JOBS="$(nproc)"
fi

echo "Compilation jobs: $JOBS"

echo "=== Fixing pacman sandbox for Docker ==="

if ! grep -q '^DisableSandbox' /etc/pacman.conf; then
    sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
fi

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
    python-setuptools \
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
    cmake \
    ninja \
    pkgconf \
    libxslt \
    libxml2 \
    openssl \
    openssl-3 \
    zlib \
    xz \
    libpng \
    libjpeg-turbo \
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
    sdl2-compat \
    sdl2_ttf \
    alsa-lib \
    libpulse \
    libvpx \
    opus \
    libcap \
    linux-api-headers \
    libtpms \
    glslang \
    pam \
    device-mapper \
    libslirp \
    libssh \
    libvncserver \
    libvorbis \
    libogg \
    libelf \
    liblzf \
    ccache \
    file \
    zip \
    unzip

echo "=== Recording build environment ==="

pacman -Q > "$OUT/build-dependencies.txt"
uname -a > "$OUT/host-kernel.txt"
getconf PAGESIZE > "$OUT/host-page-size.txt"
gcc --version > "$OUT/gcc-version.txt"
clang --version > "$OUT/clang-version.txt"

echo "=== Building ARM64 KVM diagnostic utility ==="

cc -O2 -Wall -Wextra \
    /kit/tests/kvm-probe.c \
    -o "$OUT/kvm-probe"

echo "=== Checking KVM availability ==="

if [[ -e /dev/kvm ]]; then
    "$OUT/kvm-probe" \
        > "$OUT/kvm-probe.log" 2>&1 || true
else
    echo "KVM not exposed to container; runtime untested." \
        > "$OUT/kvm-probe.log"
fi

echo "=== Downloading Oracle VirtualBox source ==="

if [[ -d "$SRC/.git" ]]; then
    git -C "$SRC" fetch --all --tags
else
    git clone --recursive \
        https://github.com/VirtualBox/virtualbox.git \
        "$SRC"
fi

cd "$SRC"

if [[ -n "${UPSTREAM_REF:-}" ]]; then
    git checkout "$UPSTREAM_REF"
fi

git submodule sync --recursive
git submodule update --init --recursive

echo "=== Recording upstream revision ==="

git rev-parse HEAD | tee "$OUT/upstream-commit.txt"

git submodule status --recursive \
    > "$OUT/upstream-submodules.txt"

echo "=== Applying ARM64 port patches ==="

shopt -s nullglob

for patch in /kit/patches/*.patch; do
    echo "Applying $(basename "$patch")"

    git apply --check "$patch"
    git apply "$patch"
done

git diff > "$OUT/applied-changes.diff"

echo "=== Resolving kBuild source dependencies ==="

KBUILD="$SRC/kBuild"

if [[ ! -d "$KBUILD" ]]; then
    echo "ERROR: kBuild source directory missing."
    exit 1
fi

git -C "$KBUILD" submodule sync --recursive
git -C "$KBUILD" submodule update --init --recursive

git -C "$KBUILD" submodule status --recursive \
    > "$OUT/kbuild-submodules.txt"

if [[ -f "$KBUILD/.gitmodules" ]]; then
    cp "$KBUILD/.gitmodules" \
        "$OUT/kbuild-gitmodules.txt"
fi

echo "=== Checking kStuff source headers ==="

KSTUFF="$KBUILD/src/lib/kStuff"
KDEFS="$KSTUFF/include/k/kDefs.h"

if [[ ! -f "$KDEFS" ]]; then

    echo "Expected kStuff header missing."
    echo "Searching checked-out source tree..."

    find "$SRC" -name kDefs.h -print \
        | tee "$OUT/kstuff-header-search.txt"

    git -C "$KBUILD" ls-tree -r HEAD \
        > "$OUT/kbuild-source-tree.txt"

    echo "=== kBuild dependency declarations ==="

    if [[ -f "$KBUILD/.gitmodules" ]]; then
        cat "$KBUILD/.gitmodules"
    else
        echo "No nested .gitmodules file found."
    fi

    echo "=== kStuff directory contents ==="

    ls -la "$KBUILD/src/lib" || true
    ls -la "$KSTUFF" || true

    echo "ERROR: Complete compatible kStuff dependency unavailable."
    echo "Review the uploaded kBuild diagnostics."

    exit 1
fi

echo "=== kStuff headers verified ==="

echo "=== Preparing native kBuild ==="

cd "$KBUILD"

make -f bootstrap.gmk \
    -j"$JOBS" \
    2>&1 | tee "$OUT/kbuild-bootstrap.log"

echo "=== Locating native kmk executable ==="

KMK_BIN="$(
    find "$KBUILD/out" "$KBUILD/bin" \
        -type f -name kmk -executable \
        -print 2>/dev/null \
        | head -n 1 || true
)"

if [[ -z "$KMK_BIN" ]]; then
    echo "ERROR: Native kmk executable not found."
    exit 1
fi

file "$KMK_BIN" | tee "$OUT/kmk-architecture.txt"

if ! file "$KMK_BIN" | grep -qi 'aarch64'; then
    echo "ERROR: kmk is not a native ARM64 executable."
    exit 1
fi

export PATH="$(dirname "$KMK_BIN"):$PATH"

"$KMK_BIN" --version \
    | tee "$OUT/kmk-version.txt"

cd "$SRC"

echo "=== Selecting configuration system ==="

if [[ -f configure ]]; then
    CONFIGURE=(bash ./configure)
elif [[ -f configure.py ]]; then
    CONFIGURE=(python3 ./configure.py)
else
    echo "ERROR: Configuration script not found."
    exit 1
fi

echo "=== Auditing upstream configure options ==="

help_rc=0

"${CONFIGURE[@]}" --help \
    > "$OUT/configure-help.txt" 2>&1 \
    || help_rc=$?

echo "Configure help exit status: $help_rc"

cat "$OUT/configure-help.txt"

echo "=== Auditing ARM64 KVM implementation ==="

grep -RInE \
    'KVM_ARM_VCPU_INIT|KVM_ARM_PREFERRED_TARGET|KVM_GET_ONE_REG|KVM_SET_ONE_REG|KVM_RUN' \
    src/VBox/VMM \
    > "$OUT/kvm-audit.txt" || true

echo "=== Auditing kBuild configuration variables ==="

grep -RInE \
    'VBOX_WITH_NATIVE_NEM|VBOX_WITH_DRIVERLESS_NEM_FALLBACK|VBOX_WITH_DRIVERLESS_FORCED|VBOX_WITH_INTNET_SERVICE_IN_R3|VBOX_WITHOUT_LINUX_KERNEL_MODULES' \
    Config.kmk src/VBox \
    --include='*.kmk' \
    > "$OUT/backend-config-audit.txt" || true

echo "=== Preparing configure arguments ==="

opts=()

add_option() {
    local option="$1"

    if grep -Eq -- \
        "(^|[[:space:],\[])${option}([[:space:],=\]]|$)" \
        "$OUT/configure-help.txt"; then

        opts+=("$option")
    else
        echo "Skipping unsupported option: $option"
    fi
}

add_option --disable-docs
add_option --disable-java
add_option --disable-hardening
add_option --disable-additions
add_option --disable-validationkit
add_option --disable-openwatcom
add_option --disable-gsoap
add_option --disable-gsoapsources
add_option --disable-makeself
add_option --disable-dtrace

echo "Configure arguments: ${opts[*]}"

echo "=== Configuring VirtualBox ==="

if ! "${CONFIGURE[@]}" "${opts[@]}" \
    2>&1 | tee "$OUT/configure-output.log"; then

    echo "ERROR: VirtualBox configuration failed."
    exit 1
fi

echo "=== Configuring native execution backend ==="

touch LocalConfig.kmk

enable_kbuild_variable() {
    local variable="$1"
    local value="$2"

    if grep -Fwq "$variable" \
        "$OUT/backend-config-audit.txt"; then

        printf '%s = %s\n' \
            "$variable" "$value" \
            >> LocalConfig.kmk

        echo "Setting $variable = $value"
    else
        echo "WARNING: Upstream variable not found: $variable"
    fi
}

enable_kbuild_variable \
    VBOX_WITH_NATIVE_NEM 1

enable_kbuild_variable \
    VBOX_WITH_DRIVERLESS_NEM_FALLBACK 1

enable_kbuild_variable \
    VBOX_WITH_DRIVERLESS_FORCED 1

enable_kbuild_variable \
    VBOX_WITH_INTNET_SERVICE_IN_R3 1

enable_kbuild_variable \
    VBOX_WITHOUT_LINUX_KERNEL_MODULES 1

cat >> LocalConfig.kmk <<'CONFIG'
VBOX_WITH_ADDITIONS =
VBOX_WITH_VALIDATIONKIT =
VBOX_WITH_DOCS =
VBOX_WITH_WEBSERVICES =
CONFIG

echo "=== LocalConfig.kmk ==="

cat LocalConfig.kmk

echo "=== Loading kBuild environment ==="

if [[ ! -f env.sh ]]; then
    echo "ERROR: Configuration did not generate env.sh."
    exit 1
fi

set +u
source ./env.sh
set -u

export PATH="$(dirname "$KMK_BIN"):$PATH"

echo "=== Checking native kBuild ==="

command -v kmk
kmk --version

echo "=== Starting full ARM64 VirtualBox compilation ==="

if ! kmk -j"$JOBS" \
    2>&1 | tee "$OUT/compile.log"; then

    echo "=== VIRTUALBOX COMPILATION FAILED ==="

    grep -nEi \
        'fatal error:|error:|undefined reference|no rule to make|killed signal' \
        "$OUT/compile.log" \
        > "$OUT/compile-errors.txt" || true

    exit 1
fi

echo "=== VirtualBox compilation completed ==="

echo "=== Creating Arch Linux ARM package ==="

bash /kit/scripts/package.sh "$SRC"

echo "=== Build completed successfully ==="

ls -lh "$OUT"
