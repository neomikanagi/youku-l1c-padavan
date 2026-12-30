#!/usr/bin/env bash
# run.sh <romfs> <vmlinux> <host sing-box> <probe> <out-dir>
# Boot the firmware's root filesystem in QEMU with the router's 128 MB and CPU type,
# and use it as a router. Runs as root inside the test container, with NET_ADMIN.
set -euo pipefail
ROMFS=${1:?} KERNEL=${2:?} SB=${3:?} PROBE=${4:?} OUT=${5:?}
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
D=$(mktemp -d)
for a in 198.51.100.7/32 198.51.100.8/32; do ip addr add $a dev lo; done
for a in 2001:db8::7/128 2001:db8::8/128; do ip -6 addr add $a dev lo; done

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 30 -subj /CN=www.example.com \
    -addext subjectAltName=DNS:www.example.com -keyout "$D/key.pem" -out "$D/cert.pem" 2>/dev/null
keys=$("$SB" generate reality-keypair)
priv=$(awk '/PrivateKey/{print $2}' <<<"$keys") pub=$(awk '/PublicKey/{print $2}' <<<"$keys") uuid=$("$SB" generate uuid)
sed -e "s|@UUID@|$uuid|; s|@PRIVATE@|$priv|; s|@DIR@|$D|g" "$HERE/server.json" > "$D/server.json"
python3 "$HERE/world.py" "$D/cert.pem" "$D/key.pem" > "$OUT/world.log" 2>&1 &
sleep 1
"$SB" run -c "$D/server.json" > "$OUT/server.log" 2>&1 &
sleep 1
grep -q 'world is up' "$OUT/world.log" || { cat "$OUT/world.log"; exit 1; }

# The image's own files plus /test.
mkdir "$D/root"
cp -a "$ROMFS/." "$D/root/"
mkdir "$D/root/test"
cp "$PROBE" "$D/root/test/probe"
cp "$HERE/guest-init.sh" "$D/root/test/init"
# The factory settings, which rc writes at the first boot.
python3 - "$ROMFS/../user/shared/defaults.c" > "$D/root/test/defaults" <<'P'
import re, shlex, sys
found = dict(re.findall(r'^\s*\{\s*"([^"]+)"\s*,\s*"([^"\\]*)"\s*\}', open(sys.argv[1], encoding="utf-8", errors="replace").read(), re.M))
print("nvram " + " ".join("set " + shlex.quote(f"{k}={v}") for k, v in found.items()))
P
chmod +x "$D/root/test/"*
# The configuration that ships in the firmware, with only the server filled in.
tpl=$ROMFS/usr/share/storage/singbox/config.json
jq --arg u "$uuid" --arg p "$pub" '(.outbounds[]|select(.tag=="proxy")) |= (.server="10.0.2.2"|.server_port=8443|.uuid=$u|.tls.reality.public_key=$p|.tls.reality.short_id="0123abcd")' "$tpl" > "$D/root/test/reality.json"
# What people paste from elsewhere: auto_route and gvisor have to be put right.
jq --rawfile c "$D/cert.pem" '(.outbounds[]|select(.tag=="proxy")) |= {type:"hysteria2",tag:"proxy",server:"10.0.2.2",server_port:8444,password:"test",tls:{enabled:true,server_name:"www.example.com",certificate:($c|split("\n")|map(select(.!="")))}}
    | (.inbounds[]|select(.type=="tun")) |= (.auto_route=true|.strict_route=true|.stack="gvisor")' "$tpl" > "$D/root/test/hysteria2.json"
mksquashfs "$D/root" "$D/root.sqsh" -comp xz -b 256K -all-root -noappend -no-xattrs > /dev/null

timeout "${QEMU_TIMEOUT:-900}" qemu-system-mipsel -M malta -cpu 24KEc -m 128 -nographic -vga none -no-reboot \
    -kernel "$KERNEL" -append "console=ttyS0 root=/dev/sda ro rootfstype=squashfs init=/test/init panic=1 quiet" \
    -drive file="$D/root.sqsh",format=raw,index=0,media=disk,readonly=off \
    -netdev user,id=wan,ipv6=off -device pcnet,netdev=wan,romfile= < /dev/null 2>&1 | sed -u 's/\r//g' | tee "$OUT/guest.log" \
    | grep --line-buffered -E '^(PASS|FAIL|RESULT|kernel|reality|hysteria2|---)|Kernel panic|Oops' | sed -u '/^RESULT/q' || true
if ! grep -q '^RESULT failed=0' "$OUT/guest.log"; then
    echo "::error::the emulated router failed its test"
    tail -n 60 "$OUT/guest.log"; echo "--- server"; tail -n 20 "$OUT/server.log"
    exit 1
fi
