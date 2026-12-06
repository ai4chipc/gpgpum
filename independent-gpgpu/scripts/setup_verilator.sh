#!/usr/bin/env bash
# ============================================================================
# setup_verilator.sh - install a project-owned, reproducible Verilator on a
#                      shared Linux host that has no root/sudo and no conda.
#
# What is installed
#   * conda-forge prebuilt package "verilator" (a plain .conda tarball that is
#     unpacked with unzip + tar --zstd; no conda/mamba required).
#   * the matching conda-forge libstdcxx / libgcc runtime, because the
#     prebuilt verilator_bin is compiled with GCC >= 14 and SIGSEGVs when it is
#     linked against the host's older system libstdc++.
#
# What is never touched
#   * system directories (no sudo is used or needed),
#   * any directory owned by another project.
#
# Usage
#   ./scripts/setup_verilator.sh
#   VERILATOR_PREFIX=$HOME/tools/verilator-5.046 ./scripts/setup_verilator.sh
#
# Environment knobs
#   VERILATOR_PREFIX  install prefix          (default $HOME/tools/verilator-5.046)
#   VERILATOR_MIRROR  conda-forge base URL     (default: built-in mirror list)
#   CACHE_DIR         download cache           (default $HOME/.cache/gpgpu/verilator-5.046)
#   FORCE=1           reinstall even if a working install is already present
# ============================================================================
set -euo pipefail

VERILATOR_VERSION="${VERILATOR_VERSION:-5.046}"
VERILATOR_PREFIX="${VERILATOR_PREFIX:-$HOME/tools/verilator-${VERILATOR_VERSION}}"
CACHE_DIR="${CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/gpgpu/verilator-${VERILATOR_VERSION}}"
FORCE="${FORCE:-0}"
VERILATOR_CXX="${VERILATOR_CXX:-g++}"
VERILATOR_AR="${VERILATOR_AR:-ar}"

# --- pinned artifacts (sha256 verified before anything is installed) --------
VERILATOR_PKG="verilator-${VERILATOR_VERSION}-h10c590a_0.conda"
VERILATOR_SHA256="150d506f2cbf40475451ebad33892e2e2ed2efe745e5bb7397e7722afbc30d55"
LIBSTDCXX_PKG="libstdcxx-16.2.0-h934c35e_4.conda"
LIBSTDCXX_SHA256="40b792b0186c1e8859280a1f6f19a54fc50a11b32724fc7b637009c1a9bd302b"
LIBGCC_PKG="libgcc-16.2.0-ha9f2e26_4.conda"
LIBGCC_SHA256="24090e675d34403b4ee1cd4372d8f6c0937da7ecfd66a19a57cac2ed0f4ea793"

DEFAULT_MIRRORS="https://mirrors.tuna.tsinghua.edu.cn/anaconda/cloud/conda-forge/linux-64
https://conda.anaconda.org/conda-forge/linux-64
https://mirrors.bfsu.edu.cn/anaconda/cloud/conda-forge/linux-64
https://mirror.nju.edu.cn/anaconda/cloud/conda-forge/linux-64"

log()  { printf '[setup_verilator] %s\n' "$*"; }
die()  { printf '[setup_verilator] ERROR: %s\n' "$*" >&2; exit 1; }

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not found in PATH. $2"
}

# ---------------------------------------------------------------------------
# 0. sanity / idempotency
# ---------------------------------------------------------------------------
case "$VERILATOR_PREFIX" in
    ""|"/"|"$HOME") die "refusing to use unsafe VERILATOR_PREFIX='$VERILATOR_PREFIX'" ;;
esac

for c in curl unzip tar sha256sum perl; do
    need_cmd "$c" "Install it (no sudo needed on most images) and re-run."
done
if ! command -v zstd >/dev/null 2>&1 && ! tar --help 2>&1 | grep -q -- '--zstd'; then
    if ! python3 -c 'import zstandard' 2>/dev/null; then
        die "no zstd decompressor found. Install 'zstd' (or 'python3-zstandard'), then re-run."
    fi
fi
need_cmd make "A C++ toolchain (make) is needed to build Verilated models."
need_cmd g++  "A C++ toolchain (g++) is needed to build Verilated models."

if [ "$FORCE" != "1" ] && [ -x "$VERILATOR_PREFIX/bin/verilator" ] &&
   "$VERILATOR_PREFIX/bin/verilator" --version >/dev/null 2>&1; then
    log "Verilator already installed and working in $VERILATOR_PREFIX"
    "$VERILATOR_PREFIX/bin/verilator" --version
    log "nothing to do (use FORCE=1 to reinstall)"
    exit 0
fi

# ---------------------------------------------------------------------------
# 1. download (mirror failover) + sha256 verification
# ---------------------------------------------------------------------------
mkdir -p "$CACHE_DIR"

fetch_pkg() {           # $1=pkg name  $2=expected sha256
    local pkg="$1" want="$2" dest="$CACHE_DIR/$1" mirror
    if [ -f "$dest" ] && printf '%s  %s\n' "$want" "$dest" | sha256sum -c --status -; then
        log "cached: $pkg (sha256 ok)"
        return 0
    fi
    local mirrors
    if [ -n "${VERILATOR_MIRROR:-}" ]; then mirrors="$VERILATOR_MIRROR"; else mirrors="$DEFAULT_MIRRORS"; fi
    for mirror in $mirrors; do
        log "downloading $pkg from $mirror"
        if curl -fSL --connect-timeout 20 --max-time 900 -o "$dest.tmp" "$mirror/$pkg"; then
            if printf '%s  %s\n' "$want" "$dest.tmp" | sha256sum -c --status -; then
                mv "$dest.tmp" "$dest"
                log "downloaded $pkg (sha256 ok)"
                return 0
            fi
            log "sha256 mismatch for $pkg from $mirror - discarding"
            rm -f "$dest.tmp"
        else
            log "download failed from $mirror"
            rm -f "$dest.tmp"
        fi
    done
    return 1
}

fetch_pkg "$VERILATOR_PKG" "$VERILATOR_SHA256" ||
    die "could not download $VERILATOR_PKG from any mirror. Check network access, or set VERILATOR_MIRROR to a reachable conda-forge mirror."
fetch_pkg "$LIBSTDCXX_PKG" "$LIBSTDCXX_SHA256" ||
    die "could not download $LIBSTDCXX_PKG (needed: the prebuilt verilator_bin is built with GCC >= 14 and crashes against the host libstdc++)."
fetch_pkg "$LIBGCC_PKG" "$LIBGCC_SHA256" ||
    die "could not download $LIBGCC_PKG (needed for the same reason as libstdcxx)."

# ---------------------------------------------------------------------------
# 2. unpack .conda (zip + zstd tar) - no conda required
# ---------------------------------------------------------------------------
decompress_zstd() {     # $1=zstd file  $2=destination dir
    if command -v zstd >/dev/null 2>&1; then
        zstd -dc "$1" | tar -xf - -C "$2"
    elif tar --help 2>&1 | grep -q -- '--zstd'; then
        tar --zstd -xf "$1" -C "$2"
    else
        python3 - "$1" "$2" <<'PYEOF'
import sys, tarfile, zstandard
with open(sys.argv[1], 'rb') as f:
    with zstandard.ZstdDecompressor().stream_reader(f) as r:
        with tarfile.open(fileobj=r, mode='r|') as t:
            t.extractall(sys.argv[2])
PYEOF
    fi
}

unpack_conda() {        # $1=.conda file  $2=work dir -> populates $2/pkg and $2/info
    local pkg="$1" work="$2"
    rm -rf "$work"; mkdir -p "$work/x"
    if command -v unzip >/dev/null 2>&1; then
        unzip -q -o "$pkg" -d "$work/x"
    else
        python3 - "$pkg" "$work/x" <<'PYEOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    z.extractall(sys.argv[2])
PYEOF
    fi
    mkdir -p "$work/pkg" "$work/info"
    local z
    for z in "$work"/x/pkg-*.tar.zst; do
        [ -e "$z" ] || continue
        decompress_zstd "$z" "$work/pkg"
    done
    for z in "$work"/x/info-*.tar.zst; do
        [ -e "$z" ] || continue
        decompress_zstd "$z" "$work/info"
    done
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/vsetup.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

log "unpacking $VERILATOR_PKG"
unpack_conda "$CACHE_DIR/$VERILATOR_PKG" "$WORK/verilator"
[ -x "$WORK/verilator/pkg/bin/verilator_bin" ] || die "unexpected package layout: bin/verilator_bin missing"

log "unpacking $LIBSTDCXX_PKG and $LIBGCC_PKG"
unpack_conda "$CACHE_DIR/$LIBSTDCXX_PKG" "$WORK/libstdcxx"
unpack_conda "$CACHE_DIR/$LIBGCC_PKG" "$WORK/libgcc"

# ---------------------------------------------------------------------------
# 3. assemble the prefix
# ---------------------------------------------------------------------------
STAGE="$WORK/stage"
mkdir -p "$STAGE/bin" "$STAGE/lib/pkgconfig" "$STAGE/share" "$STAGE/man" "$STAGE/info"

cp -a "$WORK/verilator/pkg/bin/." "$STAGE/bin/"
cp -a "$WORK/verilator/pkg/share/verilator" "$STAGE/share/verilator"
if [ -d "$WORK/verilator/pkg/lib/pkgconfig" ]; then
    cp -a "$WORK/verilator/pkg/lib/pkgconfig/." "$STAGE/lib/pkgconfig/"
fi
if [ -d "$WORK/verilator/pkg/man" ]; then
    cp -a "$WORK/verilator/pkg/man/." "$STAGE/man/"
fi
if [ -d "$WORK/verilator/pkg/info" ]; then
    cp -a "$WORK/verilator/pkg/info/." "$STAGE/info/"
fi

# runtime shared libraries (conda-forge GCC >= 14 runtime)
cp -a "$WORK/libstdcxx/pkg/lib/libstdc++.so.6"* "$STAGE/lib/" 2>/dev/null || true
cp -a "$WORK/libstdcxx/pkg/lib/libstdc++.so" "$STAGE/lib/" 2>/dev/null || true
cp -a "$WORK/libgcc/pkg/lib/libgcc_s.so.1"* "$STAGE/lib/" 2>/dev/null || true
[ -e "$STAGE/lib/libstdc++.so.6" ] || die "libstdc++.so.6 not found in $LIBSTDCXX_PKG"

# verilator_bin has RPATH '$ORIGIN/../lib' -> <prefix>/lib
# share/verilator/bin/verilator_bin has RPATH '$ORIGIN/../lib' -> <prefix>/share/verilator/lib
ln -sfn ../../lib "$STAGE/share/verilator/lib"

# --- neutralise the conda-forge build-time toolchain paths ------------------
# The prebuilt package bakes in the compiler that conda-forge used on its
# build machine (e.g. /home/conda/feedstock_root/.../x86_64-conda-linux-gnu-c++),
# which does not exist on this host, so 'verilator --build' would fail with
# "No such file or directory". Point it at the host toolchain instead.
MK="$STAGE/share/verilator/include/verilated.mk"
[ -f "$MK" ] || die "verilated.mk not found in $VERILATOR_PKG"
sed -i "s|^CXX = .*|CXX = $VERILATOR_CXX|" "$MK"
sed -i "s|^LINK = .*|LINK = \$(CXX)|" "$MK"
sed -i "s|^AR = .*|AR = $VERILATOR_AR|" "$MK"
if grep -q "/home/conda" "$MK"; then
    die "conda build paths still present in verilated.mk after patching"
fi
log "patched verilated.mk to use CXX=$VERILATOR_CXX AR=$VERILATOR_AR"

PC="$STAGE/lib/pkgconfig/verilator.pc"
if [ -f "$PC" ]; then
    sed -i "s|^prefix=.*|prefix=$VERILATOR_PREFIX|" "$PC"
    log "patched lib/pkgconfig/verilator.pc prefix"
fi

cat > "$STAGE/VERILATOR_INSTALL_INFO.txt" <<EOF
Verilator $VERILATOR_VERSION - project-local install (no sudo, no conda)
Installed at : $VERILATOR_PREFIX
Upstream     : conda-forge channel (prebuilt binary package)
Package      : $VERILATOR_PKG
SHA256       : $VERILATOR_SHA256
Runtime libs : $LIBSTDCXX_PKG (sha256 $LIBSTDCXX_SHA256)
               $LIBGCC_PKG (sha256 $LIBGCC_SHA256)
Base URL     : https://conda.anaconda.org/conda-forge/linux-64
               (mirror used: https://mirrors.tuna.tsinghua.edu.cn/anaconda/cloud/conda-forge/linux-64)
Licence      : LGPL-3.0-only OR Artistic-2.0 (see info/licenses/)
Reproduce    : scripts/setup_verilator.sh
EOF

mkdir -p "$(dirname "$VERILATOR_PREFIX")"
if [ -d "$VERILATOR_PREFIX" ]; then
    rm -rf "$VERILATOR_PREFIX.old"
    mv "$VERILATOR_PREFIX" "$VERILATOR_PREFIX.old"
fi
mv "$STAGE" "$VERILATOR_PREFIX"
rm -rf "$VERILATOR_PREFIX.old"

# ---------------------------------------------------------------------------
# 4. verify
# ---------------------------------------------------------------------------
if ! "$VERILATOR_PREFIX/bin/verilator" --version; then
    die "install completed but 'verilator --version' failed; inspect $VERILATOR_PREFIX"
fi

log ""
log "Verilator installed successfully:"
log "  prefix        : $VERILATOR_PREFIX"
log "  version       : $("$VERILATOR_PREFIX/bin/verilator" --version)"
log ""
log "Usage (add to ~/.bashrc or the job script):"
log "  export PATH=$VERILATOR_PREFIX/bin:$PATH"
log "  # VERILATOR_ROOT is auto-detected from the binary location."
log "  # Only export it if you must, and then it MUST be exactly:"
log "  export VERILATOR_ROOT=$VERILATOR_PREFIX/share/verilator"
log ""
log "Note: $VERILATOR_PREFIX/lib holds a conda-forge GCC>=14 libstdc++/libgcc."
log "      It is used by verilator_bin through its RPATH; do not remove it."
