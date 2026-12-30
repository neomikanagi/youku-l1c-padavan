# The build environment, the same on GitHub and at home.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf automake autopoint cmake bison build-essential flex gawk gettext git gperf \
    libtool libtool-bin pkg-config fakeroot kmod cpio doxygen texinfo help2man \
    libncurses-dev zlib1g-dev libsqlite3-dev gcc-multilib curl dos2unix unzip wget \
    locales xxd libltdl-dev libgmp-dev libmpfr-dev libmpc-dev libarchive-tools libblkid-dev \
    ca-certificates zstd xz-utils bzip2 rsync file python3 patch ninja-build meson \
    && locale-gen en_US.UTF-8 && rm -rf /var/lib/apt/lists/*
ENV LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
