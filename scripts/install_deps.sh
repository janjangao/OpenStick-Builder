#!/bin/sh -e

apt update
apt install -y \
    android-sdk-libsparse-utils \
    cpp \
    debian-archive-keyring \
    debootstrap \
    device-tree-compiler \
    e2fsprogs \
    fdisk \
    gcc-aarch64-linux-gnu \
    gcc-arm-none-eabi \
    git \
    make \
    python3-cryptography \
    python3-pyasn1-modules \
    python3-pycryptodome \
    wget

# Non-ARM hosts need qemu user emulation to run aarch64 binaries in the chroot
if [ "$(uname -m)" != "aarch64" ]; then
    # Needs the static qemu-user (Debian 13 / Ubuntu 25.04 or later)
    apt install -y qemu-user qemu-user-binfmt
fi
