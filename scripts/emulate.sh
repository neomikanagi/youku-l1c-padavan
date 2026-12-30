#!/usr/bin/env bash
# emulate.sh <work-dir>: run the built firmware's user space as a router in QEMU, on the
# router's kernel version, and check the proxy from a LAN client. Needs Docker.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(cd "${1:?}" && pwd)
mkdir -p "$WORK/emu"
box() { docker run --rm --network host --user "$(id -u):$(id -g)" -v /etc/passwd:/etc/passwd:ro -v /etc/group:/etc/group:ro -e HOME=/tmp ${DOCKER_LIMITS:-} "$@"; }
[ -s "$WORK/emu/vmlinux" ] || box -v "$WORK:/w" -v "$ROOT/test:/t:ro" l1c-build bash /t/kernel.sh /w/src /w/emu > "$WORK/emu/kernel.log" 2>&1 \
    || { tail -n 40 "$WORK/emu/kernel.log"; exit 1; }
go=$(sed -nE 's/^go ([0-9]+\.[0-9]+).*/\1/p' "$WORK/sing-box/go.mod")
box -e GOCACHE=/c/build -e GOMODCACHE=/c/mod -e CGO_ENABLED=0 -v "$WORK:/w" -v "$WORK/go-cache:/c" -v "$ROOT/test:/t:ro" "golang:$go" bash -c '
    set -e
    cd /t/probe && GOOS=linux GOARCH=mipsle GOMIPS=softfloat go build -trimpath -ldflags "-s -w" -o /w/emu/probe main.go
    cd /w/sing-box && go build -trimpath -buildvcs=false -tags with_quic,with_utls,badlinkname,tfogo_checklinkname0 \
        -ldflags "-checklinkname=0" -o /w/emu/sing-box ./cmd/sing-box'
docker build -q --network host -t l1c-test "$ROOT/test"
# Its own network namespace: the test adds documentation addresses there, not on the host.
docker run --rm --cap-add NET_ADMIN --sysctl net.ipv6.conf.all.disable_ipv6=0 -v "$WORK:/w" -v "$ROOT/test:/t:ro" l1c-test \
    bash /t/run.sh /w/src/trunk/romfs /w/emu/vmlinux /w/emu/sing-box /w/emu/probe /w/emu
