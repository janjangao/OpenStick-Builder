#!/bin/sh -e

# Build flashable images for one distro into files/<distro>/<board>/
#
# DISTRO is alpine (default) or debian; its rootfs must already be built.
# Only boot.img (dtb + extlinux.conf) and aboot.mbn differ per board; everything
# else is built once and hardlinked.
#
# NO_MODEM must match the value used for the rootfs scripts.

. scripts/boards.sh

NO_MODEM=${NO_MODEM:-0}
DISTRO=${DISTRO:-alpine}
# rootfs directory produced by <distro>_rootfs.sh
CHROOT=${CHROOT:-$(pwd)/rootfs/${DISTRO}}
if [ ! -e "${CHROOT}/boot/vmlinuz" ]; then
    echo "rootfs not found at ${CHROOT}, run scripts/${DISTRO}_rootfs.sh first" >&2
    exit 1
fi

# Set status = "disabled" on dtb nodes. A disabled reserved-memory node gives
# its memory back to the system.
# Usage: dtb_disable <dtb> <node path>...
dtb_disable() {
    dtb=$1
    shift
    for node in "$@"; do
        # A missing node means the kernel dtb layout changed: fail loudly
        if ! fdtget -l "${dtb}" "${node}" > /dev/null 2>&1; then
            echo "Node ${node} not found in ${dtb}" >&2
            exit 1
        fi
        fdtput -t s "${dtb}" "${node}" status disabled
    done
}

rm -rf files/${DISTRO}
rm -f rootfs.raw boot.raw
mkdir -p build mnt

# create root img
truncate -s 1610612736 rootfs.raw
mkfs.ext4 -q rootfs.raw
mount rootfs.raw mnt
# /boot lives on its own partition; keep only an empty mount point here
tar cpf - -C "${CHROOT}" --exclude='./boot/*' --exclude='./root/*' --exclude='./dev/*' \
    --exclude='./proc/*' --exclude='./sys/*' --exclude='./run/*' --exclude='./tmp/*' . |
    tar xpf - -C mnt
umount mnt
img2simg rootfs.raw build/rootfs-${DISTRO}.img
rm -f rootfs.raw

BOOT=${CHROOT}/boot

for board in ${BOARDS}; do
    echo "Packaging ${DISTRO} ${board}"
    out=files/${DISTRO}/${board}
    mkdir -p "${out}"

    # boot image: only this board's dtb
    rm -f boot.raw
    truncate -s 67108864 boot.raw
    mkfs.ext2 -q boot.raw
    mount boot.raw mnt
    cp -a "${BOOT}/." mnt/
    # extlinux boots vmlinuz; the EFI kernel is not needed
    rm -f mnt/linux.efi
    find mnt/dtbs -name '*.dtb' ! -name "msm8916-${board}.dtb" -delete

    # venus (video codec) is unused: free its 5 MB of reserved memory
    dtb_disable "mnt/dtbs/qcom/msm8916-${board}.dtb" \
        /soc@0/video-codec@1d00000 \
        /reserved-memory/venus
    if [ "${NO_MODEM}" = "1" ]; then
        # no 4G: disable the modem and free its 86 MB of reserved memory
        dtb_disable "mnt/dtbs/qcom/msm8916-${board}.dtb" \
            /soc@0/remoteproc@4080000 \
            /reserved-memory/mpss@86800000 \
            /reserved-memory/mba
    fi

    mkdir -p mnt/extlinux
    sed "s|^fdt .*|fdt /dtbs/qcom/msm8916-${board}.dtb|" configs/extlinux.conf > mnt/extlinux/extlinux.conf
    umount mnt
    img2simg boot.raw "${out}/boot.img"
    rm -f boot.raw

    cp "build/$(aboot_file "${board}")" "${out}/aboot.mbn"

    # hardlink shared files to save disk space
    ln "build/rootfs-${DISTRO}.img" "${out}/rootfs.img" 2>/dev/null ||
        cp "build/rootfs-${DISTRO}.img" "${out}/rootfs.img"
    for f in hyp.mbn rpm.mbn sbl1.mbn tz.mbn gpt_both0.bin; do
        ln "build/${f}" "${out}/${f}" 2>/dev/null || cp "build/${f}" "${out}/${f}"
    done

    (cd "${out}" && sha256sum * > SHA256SUMS)
done
