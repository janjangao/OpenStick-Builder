#!/bin/sh -e

# 生成刷机用的镜像，每个型号一个目录：files/<型号>/
#
# rootfs.img 和 hyp/sbl1/rpm/tz/分区表与型号无关，只生成一次，各型号目录里放的是
# 同一份（硬链接）。按型号不同的只有两样：
#   boot.img   里面的设备树和 extlinux.conf
#   aboot.mbn  lk1st 的板型，见 scripts/boards.sh

. scripts/boards.sh

rm -rf files
rm -f rootfs.raw boot.raw
mkdir -p build mnt

# create root img
truncate -s 1610612736 rootfs.raw
mkfs.ext4 -q rootfs.raw
mount rootfs.raw mnt
tar xpf alpine_rootfs.tgz -C mnt --exclude='./boot/*' --exclude='./root/*' --exclude='./dev/*'
umount mnt
img2simg rootfs.raw build/rootfs.img
rm -f rootfs.raw

# /boot 的内容只解一次，各型号的 boot.img 都从这里拷
BOOT=$(mktemp -d)
trap 'rm -rf "${BOOT}"' EXIT
tar xf alpine_rootfs.tgz -C "${BOOT}" ./boot --exclude='./boot/linux.efi' --strip-components=2

for board in ${BOARDS}; do
    echo "打包 ${board}"
    out=files/${board}
    mkdir -p "${out}"

    # create boot：只带这个型号的设备树，extlinux.conf 指向它
    rm -f boot.raw
    truncate -s 67108864 boot.raw
    mkfs.ext2 -q boot.raw
    mount boot.raw mnt
    cp -a "${BOOT}/." mnt/
    find mnt/dtbs -name '*.dtb' ! -name "msm8916-${board}.dtb" -delete
    mkdir -p mnt/extlinux
    sed "s|^fdt .*|fdt /dtbs/qcom/msm8916-${board}.dtb|" configs/extlinux.conf > mnt/extlinux/extlinux.conf
    umount mnt
    img2simg boot.raw "${out}/boot.img"
    rm -f boot.raw

    cp "build/$(aboot_file "${board}")" "${out}/aboot.mbn"

    # 通用文件优先用硬链接，不多占磁盘
    for f in rootfs.img hyp.mbn rpm.mbn sbl1.mbn tz.mbn gpt_both0.bin; do
        ln "build/${f}" "${out}/${f}" 2>/dev/null || cp "build/${f}" "${out}/${f}"
    done

    (cd "${out}" && sha256sum * > SHA256SUMS)
done
