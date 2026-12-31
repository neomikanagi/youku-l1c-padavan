#!/usr/bin/env bash
# verify.sh <work-dir> <dist-dir>: check the image, then put it in dist with its checksum.
set -euo pipefail
WORK=$(cd "${1:?}" && pwd) DIST=${2:?}
TRUNK=$WORK/src/trunk R=$WORK/src/trunk/romfs
MAX=$((0xF70000)) # "Firmware" partition of a 16 MB flash: 0x50000 up to the settings at 0xFC0000
rc=0
fail() { echo "::error::verify: $*"; rc=1; }

shopt -s nullglob
images=("$TRUNK"/images/*.trx)
[ ${#images[@]} = 1 ] || { echo "::error::expected one .trx, found ${#images[@]}"; exit 1; }
img=${images[0]}
size=$(stat -c %s "$img")
[ "$(od -An -tx1 -N4 "$img" | tr -d ' ')" = 27051956 ] || fail "not a uImage"
grep -aq 'YK-L1C' <(head -c 64 "$img") || fail "the image header does not name YK-L1C"
[ "$size" -gt $((10 << 20)) ] && [ "$size" -le "$MAX" ] || fail "size $size is outside 10 MiB..$MAX"

# The kernel must know the flash as 16 MB. With the 32 MB layout the settings
# partition lies beyond the chip.
parts=$(tr -d ' \t\n' < "$TRUNK/linux-3.4.x/drivers/mtd/mtdsplitter_parts.h")
[[ $parts == *'name:"Firmware",offset:0x50000,size:0xF70000'* && $parts == *'name:"Storage",offset:0xFC0000,size:0x40000'* ]] || fail "the partition table is not the 16 MB one"
k=$TRUNK/linux-3.4.x/.config
for o in RT2880_FLASH_16M=y RALINK_MT7620=y RT2880_DRAM_128M=y TUN=y IP_MULTIPLE_TABLES=y; do
    grep -q "^CONFIG_$o" "$k" || fail "kernel: no $o"
done

for f in usr/bin/sing-box usr/bin/singbox.sh usr/share/storage/singbox/config.json www/CN.dict www/Advanced_Services_SingBox.asp sbin/restart_singbox; do
    [ -e "$R/$f" ] || [ -L "$R/$f" ] || fail "$f is missing"
done
cmp -s "$TRUNK/user/singbox/sing-box" "$R/usr/bin/sing-box" || fail "sing-box differs from the one built"
cmp -s "$TRUNK/user/singbox/config.json" "$R/usr/share/storage/singbox/config.json" || fail "the config template was not installed"
grep -q 'LSB executable, MIPS, MIPS32.*statically linked' <(file "$R/usr/bin/sing-box") || fail "sing-box is not a static MIPS32 LE binary"
grep -aq "$(cat "$WORK/singbox.version")" "$R/usr/bin/sing-box" || fail "sing-box does not carry its version"
grep -q '^LANG_CN=' "$R/www/EN.dict" || fail "Chinese is not in the language list"
grep -q 'found_app_singbox' <(strings "$R/usr/sbin/httpd") || fail "httpd was built without the sing-box page"
grep -q 'singbox.sh' <(strings "$R/sbin/rc") || fail "rc was built without sing-box"
for tool in iptables ip6tables ip dnsmasq dropbear curl start-stop-daemon flock mknod logger; do
    [ -n "$(find "$R" -name "$tool" \( -type f -o -type l \) -print -quit)" ] || fail "$tool is missing"
done
mods=$(find "$R/lib/modules" -name '*.ko' -printf '%f\n')
builtin_or_module() { grep -q "^CONFIG_$1=y" "$k" || grep -qx "$2.ko" <<<"$mods" || fail "neither built in nor a module: $1"; }
builtin_or_module NETFILTER_XT_MARK xt_mark
builtin_or_module NETFILTER_XT_MATCH_CONNTRACK xt_conntrack
builtin_or_module NETFILTER_XT_MATCH_MAC xt_mac
builtin_or_module IP_NF_MANGLE iptable_mangle
builtin_or_module IP6_NF_MANGLE ip6table_mangle
[ $rc = 0 ] || exit 1

mkdir -p "$DIST"
sha=$(git -C "$WORK/src" rev-parse HEAD)
name="YK-L1c-$(date +%Y%m%d)-${sha:0:7}-singbox-$(cat "$WORK/singbox.version").trx"
cp "$img" "$DIST/$name"
python3 "$(dirname "${BASH_SOURCE[0]}")/hiboy-image.py" "$DIST/$name" "$DIST/${name%.trx}-from-hiboy.trx"
(cd "$DIST" && sha256sum -- *.trx > SHA256SUMS)
grep '^CONFIG_' "$TRUNK/.config" > "$DIST/build.config"
echo "OK $name: $size bytes, $((MAX - size)) bytes below the limit"
