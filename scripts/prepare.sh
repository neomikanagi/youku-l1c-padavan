#!/usr/bin/env bash
# prepare.sh <work-dir>: newest upstream plus patches/, overlay/, dict/ and config/.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=${1:?usage: prepare.sh <work-dir>}
. "$ROOT/scripts/upstream.sh"

[ -d "$WORK/.git" ] || git clone -q --depth 1 -b "$UPSTREAM_BRANCH" "$UPSTREAM_REPO" "$WORK"
for p in "$ROOT"/patches/*.patch; do
    # A hunk that no longer fits stops the build here.
    patch -d "$WORK" -p1 --no-backup-if-mismatch -N -i "$p" || { echo "::error::$(basename "$p") does not apply to upstream any more"; exit 1; }
done
cp -a "$ROOT/overlay/." "$WORK/"

board=$WORK/trunk/configs/boards/YOUKU/YK-L1C
# Upstream copied this board from the 32 MB YK-L1. The L1c has 16 MB.
if [[ $(readlink "$board/partitions.config") != *16m* ]]; then
    ln -sfn ../../pt_ralink_16m.config "$board/partitions.config"
fi
sed -i -E -e 's/^CONFIG_RT2880_FLASH_(4M|8M|32M|AUTO)=y/# CONFIG_RT2880_FLASH_\1 is not set/' \
    -e 's/^# CONFIG_RT2880_FLASH_16M is not set/CONFIG_RT2880_FLASH_16M=y/' "$board/kernel-3.4.x.config"
grep -q '^CONFIG_RT2880_FLASH_16M=y' "$board/kernel-3.4.x.config"

dict=$WORK/trunk/user/www/dict
bash "$ROOT/scripts/make-cn-dict.sh" "$dict/EN.footer" "$ROOT/dict/cn-base.dict" "$ROOT/dict/cn-additions.dict" > "$dict/CN.dict"
bash "$ROOT/scripts/config.sh" "$WORK/trunk"
