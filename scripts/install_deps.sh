#!/bin/sh -e

apt update
apt install -y \
    android-sdk-libsparse-utils \
    binfmt-support \
    cpp \
    device-tree-compiler \
    fdisk \
    gcc-aarch64-linux-gnu \
    gcc-arm-none-eabi \
    git \
    make \
    python3-cryptography \
    python3-pyasn1-modules \
    python3-pycryptodome \
    qemu-user-static \
    wget 
