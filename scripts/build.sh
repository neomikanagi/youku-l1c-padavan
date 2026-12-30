#!/usr/bin/env bash
# build.sh <work-dir>: fetch the newest sources and build the image. Needs Docker.
# A finished toolchain in <work-dir>/toolchain/out is used again.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
mkdir -p "${1:?usage: build.sh <work-dir>}"
WORK=$(cd "$1" && pwd)
. "$ROOT/scripts/upstream.sh"
SB_VER=${SINGBOX_VERSION:-$(singbox_latest)}
[ -n "$SB_VER" ] || { echo "::error::cannot read the sing-box releases"; exit 1; }

[ -d "$WORK/src/trunk/user/singbox" ] || bash "$ROOT/scripts/prepare.sh" "$WORK/src"

# crosstool-NG wants a name for the user id.
box() { docker run --rm --network host --user "$(id -u):$(id -g)" -v /etc/passwd:/etc/passwd:ro -v /etc/group:/etc/group:ro -e HOME=/tmp ${DOCKER_LIMITS:-} "$@"; }

docker build -q --network host -t l1c-build -f "$ROOT/Dockerfile" "$ROOT/scripts"

if [ ! -x "$WORK/src/toolchain/out/bin/mipsel-linux-uclibc-gcc" ]; then
    echo "== toolchain"
    box -v "$WORK/src:/w" -w /w/toolchain l1c-build ./build_toolchain.sh
fi

echo "== sing-box $SB_VER"
rm -rf "$WORK/sing-box"
git -c advice.detachedHead=false clone -q --depth 1 -b "v$SB_VER" "https://github.com/$SINGBOX_REPO.git" "$WORK/sing-box"
go=$(sed -nE 's/^go ([0-9]+\.[0-9]+).*/\1/p' "$WORK/sing-box/go.mod")
mkdir -p "$WORK/go-cache"
box -e GOCACHE=/c/build -e GOMODCACHE=/c/mod -v "$WORK/go-cache:/c" -v "$WORK/sing-box:/s" -v "$ROOT/scripts:/r:ro" \
    "golang:$go" bash /r/build-singbox.sh "$SB_VER" /s /s/sing-box.out
cp "$WORK/sing-box/sing-box.out" "$WORK/src/trunk/user/singbox/sing-box"
echo "$SB_VER" > "$WORK/singbox.version"

echo "== firmware"
box -v "$WORK/src:/w" -w /w/trunk l1c-build ./build_firmware.sh 2>&1 | tee "$WORK/firmware.log"
# Upstream's Makefiles go on when installing one of the programs fails.
if grep -nE '^make.*\*\*\* .*Error [0-9]+$' "$WORK/firmware.log"; then echo "::error::a step of the firmware build failed"; exit 1; fi
