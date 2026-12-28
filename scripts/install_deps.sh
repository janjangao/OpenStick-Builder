#!/bin/sh -e

apt update
apt install -y \
    android-sdk-libsparse-utils \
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
    wget

# rootfs 是 aarch64 的。在 ARM 主机上 chroot 里的命令可以直接执行；
# 其他架构（如 x86）需要 qemu 用户态模拟。
if [ "$(uname -m)" != "aarch64" ]; then
    # 需要静态链接的 qemu-user（Debian 13 / Ubuntu 25.04 起），旧版的 qemu-user 是
    # 动态链接的，拷进 chroot 后无法运行
    apt install -y qemu-user qemu-user-binfmt
fi
