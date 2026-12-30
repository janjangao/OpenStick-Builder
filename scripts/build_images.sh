#!/bin/sh -e

# Build flashable images into files/
#   files/<board>/            boot.img, aboot.mbn and the bootloader firmware
#   files/rootfs-<distro>/    rootfs.img, shared by all boards
#
# DISTROS lists the root filesystems to package (default: alpine debian);
# each must already be built. The boot image is the same for every distro.
#
# NO_MODEM must match the value used for the rootfs scripts.

. scripts/boards.sh

NO_MODEM=${NO_MODEM:-0}
DISTROS=${DISTROS:-alpine debian}

for distro in ${DISTROS}; do
    if [ ! -e "rootfs/${distro}/boot/vmlinuz" ]; then
        echo "rootfs/${distro} not found, run scripts/${distro}_rootfs.sh first" >&2
        exit 1
    fi
done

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

rm -rf files
rm -f rootfs.raw boot.raw
mkdir -p build mnt

for distro in ${DISTROS}; do
    echo "Packaging rootfs ${distro}"
    out=files/rootfs-${distro}
    mkdir -p "${out}"

    truncate -s 1610612736 rootfs.raw
    # -m 1: small root reserve; the 5% default serves no purpose here
    # because everything runs as root
    mkfs.ext4 -q -m 1 rootfs.raw
    mount rootfs.raw mnt
    # /boot lives on its own partition; keep only an empty mount point here
    tar cpf - -C "rootfs/${distro}" --exclude='./boot/*' --exclude='./root/*' --exclude='./dev/*' \
        --exclude='./proc/*' --exclude='./sys/*' --exclude='./run/*' --exclude='./tmp/*' . |
        tar xpf - -C mnt
    umount mnt
    img2simg rootfs.raw "${out}/rootfs.img"
    rm -f rootfs.raw

    # not SHA256SUMS: both archives get extracted into the same folder
    (cd "${out}" && sha256sum rootfs.img > rootfs.img.sha256)
done

# Every distro carries the same kernel and dtbs; take them from the first one
BOOT=rootfs/${DISTROS%% *}/boot

for board in ${BOARDS}; do
    echo "Packaging ${board}"
    out=files/${board}
    mkdir -p "${out}"

    # boot image: only this board's dtb
    rm -f boot.raw
    truncate -s 67108864 boot.raw
    # -m 0: no root reserve on the read-mostly boot partition
    mkfs.ext2 -q -m 0 boot.raw
    mount boot.raw mnt
    cp -a "${BOOT}/." mnt/
    # extlinux boots vmlinuz; the EFI kernel, System.map and .config are
    # never used at runtime, and the boot partition has a fixed 64 MB
    rm -f mnt/linux.efi
    find mnt -maxdepth 1 \( -name 'System.map*' -o -name 'config-*' \) -delete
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
    cp build/hyp.mbn build/rpm.mbn build/sbl1.mbn build/tz.mbn build/gpt_both0.bin "${out}/"

    (cd "${out}" && sha256sum * > SHA256SUMS)
done
