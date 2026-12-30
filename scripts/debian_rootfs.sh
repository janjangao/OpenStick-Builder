#!/bin/sh -e

# Build the Debian rootfs.
#
# Debian has no kernel for these boards, so the kernel, its modules, the dtbs
# and the firmware loader are copied from the Alpine rootfs. Run
# alpine_rootfs.sh first, with the same BOARDS and NO_MODEM.

. scripts/boards.sh

CHROOT=${CHROOT=$(pwd)/rootfs/debian}
ALPINE_ROOT=${ALPINE_ROOT=$(pwd)/rootfs/alpine}
HOST_NAME=${HOST_NAME=openstick-debian}
DEBIAN_RELEASE=${DEBIAN_RELEASE:-stable}
DEBIAN_MIRROR=${DEBIAN_MIRROR:-http://deb.debian.org/debian}
NO_MODEM=${NO_MODEM:-0}

if [ ! -e "${ALPINE_ROOT}/boot/vmlinuz" ]; then
    echo "Alpine rootfs not found at ${ALPINE_ROOT}, run scripts/alpine_rootfs.sh first" >&2
    exit 1
fi
KVER=$(cat ${ALPINE_ROOT}/usr/share/kernel/*/kernel.release)

if [ "${NO_MODEM}" = "1" ]; then
    MODEM_PKGS=""
    echo "Building without 4G (NO_MODEM=1)"
else
    MODEM_PKGS="modemmanager qrtr-tools rmtfs"
fi

echo "Debian ${DEBIAN_RELEASE}, kernel ${KVER}"

umount_chroot() {
    for a in sys proc; do
        umount ${CHROOT}/${a} 2> /dev/null || true
    done
}
trap umount_chroot EXIT

# A failed earlier run may have left these mounted
umount_chroot
rm -rf --one-file-system ${CHROOT}

for KEYRING in /usr/share/keyrings/debian-archive-keyring.pgp \
    /usr/share/keyrings/debian-archive-keyring.gpg; do
    [ -e ${KEYRING} ] && break
done

if [ "$(uname -m)" = "aarch64" ]; then
    debootstrap --variant=minbase --arch arm64 --keyring ${KEYRING} \
        ${DEBIAN_RELEASE} ${CHROOT} ${DEBIAN_MIRROR}
else
    # Non-ARM hosts run the aarch64 chroot through qemu user emulation
    debootstrap --foreign --variant=minbase --arch arm64 --keyring ${KEYRING} \
        ${DEBIAN_RELEASE} ${CHROOT} ${DEBIAN_MIRROR}
    cp $(which qemu-aarch64) ${CHROOT}/usr/bin
    chroot ${CHROOT} /debootstrap/debootstrap --second-stage
fi

cat << EOF > ${CHROOT}/etc/apt/sources.list
deb ${DEBIAN_MIRROR} ${DEBIAN_RELEASE} main
deb ${DEBIAN_MIRROR} ${DEBIAN_RELEASE}-updates main
deb http://deb.debian.org/debian-security ${DEBIAN_RELEASE}-security main
EOF

# Do not install man pages, docs and translations
cat << EOF > ${CHROOT}/etc/dpkg/dpkg.cfg.d/01-nodoc
path-exclude /usr/share/man/*
path-exclude /usr/share/doc/*
path-include /usr/share/doc/*/copyright
path-exclude /usr/share/locale/*
EOF

# Keep package scripts from starting services inside the chroot
printf '#!/bin/sh\nexit 101\n' > ${CHROOT}/usr/sbin/policy-rc.d
chmod 755 ${CHROOT}/usr/sbin/policy-rc.d

cp /etc/resolv.conf ${CHROOT}/etc/
mount -t proc proc ${CHROOT}/proc
mount -t sysfs sys ${CHROOT}/sys

chroot ${CHROOT} /bin/sh -e -c "
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -q -y --no-install-recommends \
    ca-certificates \
    dbus \
    dnsmasq-base \
    dropbear \
    e2fsprogs \
    iproute2 \
    iptables \
    iputils-ping \
    kmod \
    libpam-systemd \
    netbase \
    network-manager \
    procps \
    systemd-sysv \
    systemd-timesyncd \
    tzdata \
    udev \
    wireless-regdb \
    wpasupplicant \
    ${MODEM_PKGS}
apt-get clean
rm -rf /var/lib/apt/lists/*
echo 'root:root' | chpasswd
"

# Kernel, modules (already pruned by alpine_rootfs.sh) and dtbs
cp -a ${ALPINE_ROOT}/boot/. ${CHROOT}/boot/
mkdir -p ${CHROOT}/usr/lib/modules ${CHROOT}/usr/share/kernel
cp -a ${ALPINE_ROOT}/lib/modules/${KVER} ${CHROOT}/usr/lib/modules/
cp -a ${ALPINE_ROOT}/usr/share/kernel/. ${CHROOT}/usr/share/kernel/
chroot ${CHROOT} /usr/sbin/depmod ${KVER}

# WiFi and modem firmware is loaded from the device's own partitions
install -m 755 ${ALPINE_ROOT}/usr/sbin/msm-firmware-loader.sh \
    ${ALPINE_ROOT}/usr/sbin/msm-firmware-loader-unpack.sh ${CHROOT}/usr/sbin/

# Services
cp -a configs/debian/system/. ${CHROOT}/etc/systemd/system/
install -m 755 configs/debian/usb-gadget ${CHROOT}/usr/sbin/usb-gadget
install -m 755 configs/debian/zram-swap ${CHROOT}/usr/sbin/zram-swap
install -m 755 configs/debian/firstboot ${CHROOT}/usr/sbin/openstick-firstboot
# libcomposite pulls in configfs, which usb-gadget.service waits for
echo libcomposite > ${CHROOT}/etc/modules-load.d/usb-gadget.conf

# Memory: zram (zstd, 256 MB, priority 100) + 256 MB swapfile (priority 10).
# zram is used first, which keeps swap writes off the eMMC.
cat << 'EOF' > ${CHROOT}/etc/default/zram-swap
# zram swap size, compression algorithm and swap priority
ZRAM_SIZE=256M
ZRAM_ALGO=zstd
ZRAM_PRIORITY=100
EOF

chroot ${CHROOT} /bin/sh -e -c "
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
systemctl enable \
    msm-firmware-loader.service \
    msm-firmware-loader-unpack.service \
    openstick-firstboot.service \
    usb-gadget.service \
    zram-swap.service
"

# The host keys generated at install time would be shared by every device.
# -R makes dropbear create them on first use instead.
rm -f ${CHROOT}/etc/dropbear/dropbear_*_host_key
echo 'DROPBEAR_EXTRA_ARGS="-R"' >> ${CHROOT}/etc/default/dropbear

if [ "${NO_MODEM}" = "1" ]; then
    # Keep the modem from starting: without rmtfs it would crash-loop.
    # build_images.sh also disables it in the dtb; this is a second safeguard.
    echo 'blacklist qcom_q6v5_mss' > ${CHROOT}/etc/modprobe.d/no-modem.conf
fi

# let NetworkManager manage the USB gadget interface
cat << EOF > ${CHROOT}/etc/udev/rules.d/99-nm-usb0.rules
SUBSYSTEM=="net", ACTION=="add|change|move", ENV{DEVTYPE}=="gadget", ENV{NM_UNMANAGED}="0"
EOF

# Generated at install time; empty it so every device gets its own on first boot
: > ${CHROOT}/etc/machine-id
rm -f ${CHROOT}/var/lib/dbus/machine-id

echo ${HOST_NAME} > ${CHROOT}/etc/hostname
sed -i "/localhost/ s/$/ ${HOST_NAME}/" ${CHROOT}/etc/hosts

# setup NetworkManager
cp configs/*.nmconnection ${CHROOT}/etc/NetworkManager/system-connections
if [ "${NO_MODEM}" = "1" ]; then
    # no 4G: drop the LTE profile; keep the hotspot but do not autostart it
    rm -f ${CHROOT}/etc/NetworkManager/system-connections/lte.nmconnection
    sed -i '/^\[connection\]/a autoconnect=false' ${CHROOT}/etc/NetworkManager/system-connections/hotspot.nmconnection
fi
chmod 0600 ${CHROOT}/etc/NetworkManager/system-connections/*
cat << EOF > ${CHROOT}/etc/NetworkManager/conf.d/dns.conf
[main]
dns=dnsmasq
EOF

# Mount /boot by partition label
echo "/dev/disk/by-partlabel/boot\t/boot\text2\tdefaults\t0 2" > ${CHROOT}/etc/fstab
# /swapfile is created on first boot by openstick-firstboot
echo "/swapfile\tnone\tswap\tsw,pri=10,nofail\t0 0" >> ${CHROOT}/etc/fstab

# Remove build-time leftovers
umount_chroot
rm -f ${CHROOT}/usr/sbin/policy-rc.d ${CHROOT}/etc/resolv.conf ${CHROOT}/usr/bin/qemu-aarch64

# Size report: makes slimming changes measurable and spots new targets.
# Kernel modules and firmware are covered by the Alpine report: Debian
# copies both from there. The dpkg list is the Debian-specific lever.
echo "=== Debian rootfs size report ==="
(cd ${CHROOT} && du -sxh . && du -sxh * | sort -rh | head -12)
# Drill into the three biggest top-level directories
(cd ${CHROOT} && for d in $(du -sx * | sort -rn | head -3 | cut -f2); do
    echo "--- $d ---"
    du -xh --max-depth=2 "$d" | sort -rh | head -10
done)
ls -lh ${CHROOT}/boot
# Biggest packages by installed size, read from the chroot's dpkg database
dpkg-query --admindir=${CHROOT}/var/lib/dpkg -W -f='${Installed-Size}\t${Package}\n' \
    2>/dev/null | sort -rn | head -15 || true

# ${CHROOT} is now the final rootfs; build_images.sh builds images from it
