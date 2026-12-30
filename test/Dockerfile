FROM debian:13-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    qemu-system-mips squashfs-tools python3 iproute2 openssl ca-certificates jq procps \
    && rm -rf /var/lib/apt/lists/*
