#!/bin/sh -e

. scripts/boards.sh

export CHROOT=${CHROOT=$(pwd)/rootfs/alpine}
export HOST_NAME=${HOST_NAME=openstick-alpine}
# postmarketOS release, sets the kernel version: v24.12, v25.12, v26.06, ...
export PMOS_RELEASE=${PMOS_RELEASE:-v26.06}

# NO_MODEM=1 builds an image without 4G, for devices with a broken modem:
# no modem packages, the modem is never started, and the hotspot does not
# start on boot. Connect WiFi to an existing network with nmtui or nmcli.
export NO_MODEM=${NO_MODEM:-0}
if [ "${NO_MODEM}" = "1" ]; then
    MODEM_PKGS=""
    echo "Building without 4G (NO_MODEM=1)"
else
    # rmtfs moved from the pmOS repository into Alpine with 3.24 (pmOS v26.06)
    case "${PMOS_RELEASE}" in
        v24.12|v25.06|v25.12) RMTFS_PKG="rmtfs@pmos" ;;
        *)                    RMTFS_PKG="rmtfs" ;;
    esac
    MODEM_PKGS="modemmanager networkmanager-wwan ${RMTFS_PKG}"
fi

# The matching Alpine release is derived from it (override with RELEASE):
#   v24.12 -> v3.21, v25.12 -> v3.23, v26.06 -> v3.24, ... edge -> edge
if [ -z "${RELEASE}" ]; then
    case "${PMOS_RELEASE}" in
        edge)
            RELEASE=edge
            ;;
        v[0-9][0-9].06|v[0-9][0-9].12)
            yy=${PMOS_RELEASE#v}; yy=${yy%.*}; yy=${yy#0}
            mm=${PMOS_RELEASE#*.}
            minor=$(( (yy - 14) * 2 ))
            [ "${mm}" = "12" ] && minor=$(( minor + 1 ))
            if [ "${minor}" -lt 21 ]; then
                echo "postmarketOS releases before v24.12 are not supported: ${PMOS_RELEASE}" >&2
                exit 1
            fi
            RELEASE=v3.${minor}
            ;;
        *)
            echo "Cannot derive the Alpine release from PMOS_RELEASE=${PMOS_RELEASE}, set RELEASE" >&2
            exit 1
            ;;
    esac
fi
export RELEASE

echo "postmarketOS ${PMOS_RELEASE} / Alpine ${RELEASE}"

export MIRROR=${MIRROR=https://dl-cdn.alpinelinux.org/alpine}
export PMOS_MIRROR=${PMOS_MIRROR=https://mirror.nura.eco/postmarketos}

rm -rf ${CHROOT}

mkdir -p ${CHROOT}/etc/apk
cat << EOF >  ${CHROOT}/etc/apk/repositories
${MIRROR}/${RELEASE}/main
${MIRROR}/${RELEASE}/community
@pmos ${PMOS_MIRROR}/${PMOS_RELEASE}
EOF
# The @pmos tag keeps postmarketOS packages opt-in. Without it,
# postmarketos-base would replace alpine-base and pull in its whole base set.

cp /etc/resolv.conf ${CHROOT}/etc/

mkdir -p ${CHROOT}/usr/bin
# Non-ARM hosts run the aarch64 chroot through qemu user emulation
if [ "$(uname -m)" != "aarch64" ]; then
    cp $(which qemu-aarch64) ${CHROOT}/usr/bin
fi

# Bootstrap with apk.static from the target Alpine release (apk-tools-static),
# so its version always matches the system being installed
APK_REPO=${MIRROR}/${RELEASE}/main/$(uname -m)
APK_VER=$(wget -qO- ${APK_REPO}/APKINDEX.tar.gz | tar xzO APKINDEX |
    awk '/^P:/ { pkg = $0 } /^V:/ && pkg == "P:apk-tools-static" { print substr($0, 3); exit }')
if [ -z "${APK_VER}" ]; then
    echo "apk-tools-static not found in ${APK_REPO}" >&2
    exit 1
fi
echo "apk-tools-static ${APK_VER}"
wget -qO- ${APK_REPO}/apk-tools-static-${APK_VER}.apk | tar xzO sbin/apk.static > apk.static
chmod a+x apk.static

./apk.static add -p ${CHROOT} --initdb -U --arch aarch64 --allow-untrusted alpine-base
rm apk.static

# install apps
chroot ${CHROOT} ash -l -c "
apk add --no-cache --allow-untrusted postmarketos-keys@pmos
apk add --no-cache \
    dropbear \
    e2fsprogs-extra \
    eudev \
    gadget-tool \
    iptables \
    linux-postmarketos-qcom-msm8916@pmos \
    msm-firmware-loader@pmos \
    msm-firmware-loader-openrc@pmos \
    networkmanager-cli \
    networkmanager-dnsmasq \
    networkmanager-tui \
    networkmanager-wifi \
    openrc \
    udev-init-scripts \
    udev-init-scripts-openrc \
    wpa_supplicant \
    shadow \
    wireless-regdb \
    ${MODEM_PKGS}
"

# Remove GI typelibs and the ebtables/arptables/ip6tables modules nothing
# here uses (the hotspot has ipv6.method=disabled)
rm -rf ${CHROOT}/usr/lib/girepository-1.0
rm -f ${CHROOT}/usr/lib/xtables/libebt_* \
      ${CHROOT}/usr/lib/xtables/libarp_* \
      ${CHROOT}/usr/lib/xtables/libip6t_*

# ModemManager plugins: the modem is part of the SoC, so only qcom-soc
# (or generic as fallback) can ever match
for p in ${CHROOT}/usr/lib/ModemManager/libmm-plugin-*.so; do
    case "$p" in
        *generic*|*qcom-soc*) ;;
        *) rm -f "$p" ;;
    esac
done

# Remove kernel modules a 4G stick never uses:
#   fs/btrfs xfs f2fs ntfs3  root is ext4
#   fs/smb                   CIFS
#   drivers/gpu              no display
#   drivers/hid              HID device drivers (HID core is built in)
#   drivers/media/platform   Qualcomm camera and video codec; the rest of
#                            drivers/media is kept for USB cameras (uvcvideo)
#   drivers/input/touchscreen joystick, drivers/iio, net/can
#                            no such hardware on these boards
# sound/ keeps only core and usb (snd-usb-audio) for webcam microphones;
# net/bluetooth stays, the SP970 uses wcn3660b (WiFi+BT) on a shared rootfs.
# The find below removes the leftover modules that depend on these.
KVER=$(cat ${CHROOT}/usr/share/kernel/*/kernel.release)
KMOD=${CHROOT}/lib/modules/${KVER}/kernel
for d in fs/btrfs fs/xfs fs/f2fs fs/ntfs3 fs/smb drivers/gpu drivers/hid \
    drivers/media/platform drivers/media/cec \
    drivers/input/touchscreen drivers/input/joystick drivers/iio net/can; do
    rm -rf ${KMOD}/${d}
done
for d in ${KMOD}/sound/*; do
    case "$d" in
        *sound/core|*sound/usb) ;;
        *) rm -rf "$d" ;;
    esac
done
find ${KMOD} \( -name 'hid-sensor-*' -o -name 'rtc-hid-sensor-time.*' -o -name 'leds-sgm3140.*' \
    -o -name 'usb_f_uvc.*' -o -name 'usb_f_midi.*' \
    -o -name 'v4l2-async.*' -o -name 'v4l2-dv-timings.*' -o -name 'v4l2-flash-led-class.*' \
    -o -name 'v4l2-fwnode.*' -o -name 'v4l2-mem2mem.*' \
    -o -name 'videobuf2-dma-contig.*' -o -name 'videobuf2-dma-sg.*' \) -delete
chroot ${CHROOT} depmod ${KVER}

# Memory: zram (zstd, 256 MB, priority 100) + 256 MB swapfile (priority 10).
# zram is used first, which keeps swap writes off the eMMC.
# Settings are in /etc/conf.d/zram-swap.
cat << 'EOF' > ${CHROOT}/etc/conf.d/zram-swap
# zram swap size, compression algorithm and swap priority
ZRAM_SIZE=256M
ZRAM_ALGO=zstd
ZRAM_PRIORITY=100
EOF
cat << 'EOF' > ${CHROOT}/etc/init.d/zram-swap
#!/sbin/openrc-run

description="zram swap"

depend() {
    need dev
    after modules
    before swap
}

start() {
    ebegin "Setting up zram swap (${ZRAM_SIZE:-256M}, ${ZRAM_ALGO:-zstd})"
    # zram may be a module or built in
    [ -e /sys/block/zram0 ] || modprobe zram
    echo "${ZRAM_ALGO:-zstd}" > /sys/block/zram0/comp_algorithm &&
        echo "${ZRAM_SIZE:-256M}" > /sys/block/zram0/disksize &&
        mkswap /dev/zram0 > /dev/null &&
        swapon -p "${ZRAM_PRIORITY:-100}" /dev/zram0
    eend $?
}

stop() {
    ebegin "Removing zram swap"
    swapoff /dev/zram0 && echo 1 > /sys/block/zram0/reset
    eend $?
}
EOF
chmod 755 ${CHROOT}/etc/init.d/zram-swap

# First-boot service:
# 1. Grow the root filesystem to fill its partition (the bootloader stretches
#    the rootfs partition to the end of the eMMC).
# 2. Create the 256 MB swapfile.
# Once both succeed it removes itself and e2fsprogs-extra. Otherwise it
# retries on the next boot.
cat << 'EOF' > ${CHROOT}/etc/init.d/resize-rootfs
#!/sbin/openrc-run

description="Grow the root filesystem and create the swapfile (first boot only)"

depend() {
    need dev
    after root
    # the swap service enables /swapfile from fstab
    before swap
}

start() {
    ebegin "Growing root filesystem"
    dev=/dev/disk/by-partlabel/rootfs
    # fall back to the partition number if there is no by-partlabel link
    [ -e "${dev}" ] || dev=/dev/mmcblk0p14
    resize2fs "${dev}"
    resized=$?
    eend ${resized} "resize2fs ${dev} failed, will retry on next boot"

    # the swapfile fits in the unresized filesystem too
    if [ ! -e /swapfile ]; then
        ebegin "Creating 256 MB swapfile"
        # write to a temp name so a power cut cannot leave a partial /swapfile
        rm -f /swapfile.tmp
        dd if=/dev/zero of=/swapfile.tmp bs=1M count=256 2> /dev/null &&
            chmod 600 /swapfile.tmp &&
            mkswap /swapfile.tmp > /dev/null &&
            mv /swapfile.tmp /swapfile
        eend $? "creating /swapfile failed, will retry on next boot"
    fi

    if [ ${resized} -eq 0 ] && [ -e /swapfile ]; then
        rc-update del resize-rootfs boot > /dev/null
        # resize2fs is no longer needed
        apk del --no-network e2fsprogs-extra > /dev/null 2>&1
        rm -f /etc/init.d/resize-rootfs
    fi
    # never block the rest of the boot
    return 0
}
EOF
chmod 755 ${CHROOT}/etc/init.d/resize-rootfs

# setup alpine
chroot ${CHROOT} ash -l -c "
echo 'root:root' | chpasswd
apk del shadow

rc-update add devfs sysinit
rc-update add dmesg sysinit
rc-update add udev sysinit
rc-update add udev-trigger sysinit
rc-update add udev-settle sysinit
rc-update add udev-postmount default
rc-update add hwclock boot
rc-update add modules boot
rc-update add sysctl boot
rc-update add hostname boot
rc-update add bootmisc boot
rc-update add mount-ro shutdown
rc-update add killprocs shutdown
rc-update add savecache shutdown
rc-update add zram-swap boot
rc-update add resize-rootfs boot
rc-update add swap boot
rc-update add dropbear default
rc-update add ntpd default
rc-update add networkmanager default
"
if [ "${NO_MODEM}" = "1" ]; then
    # Keep the modem from starting: without rmtfs it would crash-loop.
    # build_images.sh also disables it in the dtb; this is a second safeguard
    # in case the dtb gets replaced. WiFi uses a different driver.
    mkdir -p ${CHROOT}/etc/modprobe.d
    echo 'blacklist qcom_q6v5_mss' > ${CHROOT}/etc/modprobe.d/no-modem.conf
else
    chroot ${CHROOT} ash -l -c "
    rc-update add rmtfs default
    rc-update add modemmanager default
    "
fi

# add udev rules
cat << EOF > ${CHROOT}/etc/udev/rules.d/10-udc.rules
ACTION=="add", SUBSYSTEM=="udc", RUN+="/usr/sbin/usb-gadget"
EOF
# usb-gadget creates the USB network gadget with a per-device MAC address
install -m 755 configs/usb-gadget ${CHROOT}/usr/sbin/usb-gadget

cat << EOF > ${CHROOT}/etc/udev/rules.d/99-nm-usb0.rules
SUBSYSTEM=="net", ACTION=="add|change|move", ENV{DEVTYPE}=="gadget", ENV{NM_UNMANAGED}="0"
EOF

# enable autologin on console
sed -i '/^tty/ s/^/#/' ${CHROOT}/etc/inittab
echo 'ttyMSM0::respawn:/bin/sh' >> ${CHROOT}/etc/inittab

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
# Alpine ships no NetworkManager.conf, so use a conf.d snippet
mkdir -p ${CHROOT}/etc/NetworkManager/conf.d
cat << EOF > ${CHROOT}/etc/NetworkManager/conf.d/dns.conf
[main]
dns=dnsmasq
EOF

# Build the dtbs the kernel package does not ship
sh -e scripts/build_dtbs.sh "$(cat ${CHROOT}/usr/share/kernel/*/kernel.release)" ${CHROOT}/boot/dtbs/qcom

# The rootfs is board-independent; just check that every board has a dtb
for board in ${BOARDS}; do
    if [ ! -e "${CHROOT}/boot/dtbs/qcom/msm8916-${board}.dtb" ]; then
        echo "No dtb for board ${board}: msm8916-${board}.dtb" >&2
        exit 1
    fi
done
# Keep only the msm8916 dtbs
find ${CHROOT}/boot/dtbs -name '*.dtb' ! -name 'msm8916-*.dtb' -delete
find ${CHROOT}/boot/dtbs -mindepth 1 -type d -empty -delete

# update fstab
# Mount /boot by partition label
echo "/dev/disk/by-partlabel/boot\t/boot\text2\tdefaults\t0 2" > ${CHROOT}/etc/fstab
# /swapfile is created on first boot by resize-rootfs
echo "/swapfile\tnone\tswap\tsw,pri=10\t0 0" >> ${CHROOT}/etc/fstab

# copy gadget-tool templates
cp -a configs/templates ${CHROOT}/etc/gt

# Remove the build host's resolv.conf; NetworkManager writes its own
rm -f ${CHROOT}/etc/resolv.conf

# The emulator is not part of the system
rm -f ${CHROOT}/usr/bin/qemu-aarch64

# extlinux boots vmlinuz; the EFI image is only used for EFI boot
rm -f ${CHROOT}/boot/linux.efi

# ${CHROOT} is now the final rootfs; build_images.sh builds images from it
