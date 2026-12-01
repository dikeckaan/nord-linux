FROM ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential bc bison flex libssl-dev libelf-dev dwarves python3 \
        git ca-certificates cpio kmod rsync xz-utils lz4 zstd gzip \
        device-tree-compiler mkbootimg android-sdk-libsparse-utils \
        busybox-static file \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /work
