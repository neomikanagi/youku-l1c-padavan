#!/usr/bin/env bash
# build-singbox.sh <version> <source-dir> <output-file>
# sing-box for MT7620 (MIPS32 little endian, no FPU), without the parts a router
# with 16 MB of flash does not use. Needs Go on PATH.
set -euo pipefail
VER=${1:?} SRC=${2:?} OUT=${3:?}
[ -d "$SRC/.git" ] || git -c advice.detachedHead=false clone -q --depth 1 -b "v$VER" https://github.com/SagerNet/sing-box.git "$SRC"
cd "$SRC"
git checkout -q -- include route

# Server-side management (brings in gRPC and protobuf), Tor, SSH, systemd-resolved, mDNS.
for pkg in api ssmapi resolved originca tor ssh naive snell bridge mdns; do
    sed -i -E "/^\t$pkg\.Register[A-Za-z]*\(registry\)$/d" include/registry.go
    grep -qE "\b$pkg\." include/registry.go && continue # still used, keep the import
    sed -i -E "/^\t($pkg )?\"github\.com\/sagernet\/sing-box\/.*\/${pkg/originca/origin_ca}\"$/d" include/registry.go
done

# When a client opens a connection and sends nothing for 300 ms, sing-box sends the server an
# empty start and gives that write 300 ms too. On this CPU, busy with other handshakes, that
# runs out before the write gets its turn, and with TLS sing-box then drops the connection
# ("connection upload handshake: i/o timeout"). Allow it as long as any other TCP step.
slow='destination.SetWriteDeadline(time.Now().Add(C.ReadPayloadTimeout))'
if grep -qF "$slow" route/conn.go; then
    sed -i "s/${slow//./\\.}/destination.SetWriteDeadline(time.Now().Add(C.TCPTimeout))/" route/conn.go
else
    echo "::warning::sing-box $VER no longer has the short write deadline, check whether the patch in build-singbox.sh is still needed"
fi

# quic: Hysteria 2 and TUIC. utls: Reality. clash_api: dashboards can switch nodes.
# No gvisor: the TUN uses the kernel's own stack ("stack": "system").
export GOOS=linux GOARCH=mipsle GOMIPS=softfloat CGO_ENABLED=0
go build -p "${JOBS:-4}" -trimpath -buildvcs=false \
    -tags with_quic,with_utls,with_clash_api,badlinkname,tfogo_checklinkname0 \
    -ldflags "-s -w -buildid= -checklinkname=0 -X github.com/sagernet/sing-box/constant.Version=$VER -X internal/godebug.defaultGODEBUG=multipathtcp=0" \
    -o "$OUT" ./cmd/sing-box
echo "sing-box $VER: $(stat -c %s "$OUT") bytes"
