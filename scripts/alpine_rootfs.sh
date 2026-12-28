#!/bin/sh -e

. scripts/boards.sh

export CHROOT=${CHROOT=$(pwd)/rootfs}
export HOST_NAME=${HOST_NAME=openstick-alpine}
# postmarketOS 版本决定内核版本（linux-postmarketos-qcom-msm8916），例如 v26.06、v26.12 或 edge
export PMOS_RELEASE=${PMOS_RELEASE:-v26.06}

# 每个 postmarketOS 版本都基于一个固定的 Alpine 版本，默认按对应关系自动推算：
#   v26.06 -> v3.24, v26.12 -> v3.25, ... edge -> edge
# 需要时可以用 RELEASE 环境变量手动覆盖。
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
            if [ "${minor}" -lt 24 ]; then
                echo "不支持 v26.06 之前的 postmarketOS 版本：${PMOS_RELEASE}" >&2
                exit 1
            fi
            RELEASE=v3.${minor}
            ;;
        *)
            echo "无法从 PMOS_RELEASE=${PMOS_RELEASE} 推算 Alpine 版本，请用 RELEASE 环境变量指定" >&2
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
# postmarketOS 源带 @pmos 标签：只有下面明确写了 @pmos 的包才从它安装，其余全部用
# Alpine 原版。否则 postmarketos-base 会顶替 alpine-base（它声明 provides
# alpine-base=1000），并连带装上 OpenSSH、logbookd、zram 等一整套 postmarketOS 基础包。

cp /etc/resolv.conf ${CHROOT}/etc/

mkdir -p ${CHROOT}/usr/bin
# 非 ARM 主机靠 qemu 用户态模拟执行 chroot 里的 aarch64 程序，需要把模拟器放进去
if [ "$(uname -m)" != "aarch64" ]; then
    cp $(which qemu-aarch64) ${CHROOT}/usr/bin
fi

wget https://gitlab.alpinelinux.org/api/v4/projects/5/packages/generic/v2.12.14/$(uname -m)/apk.static
chmod a+x apk.static

./apk.static add -p ${CHROOT} --initdb -U --arch aarch64 --allow-untrusted alpine-base
rm apk.static

# install apps
chroot ${CHROOT} ash -l -c "
apk add --no-cache --allow-untrusted postmarketos-keys@pmos
apk add --no-cache \
    bridge-utils \
    dropbear \
    eudev \
    gadget-tool \
    iptables \
    linux-postmarketos-qcom-msm8916@pmos \
    modemmanager \
    msm-firmware-loader@pmos \
    networkmanager-cli \
    networkmanager-dnsmasq \
    networkmanager-tui \
    networkmanager-wifi \
    networkmanager-wwan \
    openrc \
    rmtfs \
    sudo \
    udev-init-scripts \
    udev-init-scripts-openrc \
    wpa_supplicant \
    zram-init \
    shadow \
    wireless-regdb
"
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
rc-update add zram-init boot
rc-update add swap boot
rc-update add dropbear default
rc-update add ntpd default
rc-update add rmtfs default
rc-update add modemmanager default
rc-update add networkmanager default
"
echo 'root ALL=(ALL:ALL) NOPASSWD: ALL' > ${CHROOT}/etc/sudoers.d/user

# add udev rules
cat << EOF > ${CHROOT}/etc/udev/rules.d/10-udc.rules
ACTION=="add", SUBSYSTEM=="udc", RUN+="/sbin/modprobe libcomposite", RUN+="/usr/bin/gt load rndis-os-desc.scheme rndis"
EOF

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
chmod 0600 ${CHROOT}/etc/NetworkManager/system-connections/*
# Alpine 的 networkmanager 包不带 NetworkManager.conf，全局设置写成 conf.d 片段
mkdir -p ${CHROOT}/etc/NetworkManager/conf.d
cat << EOF > ${CHROOT}/etc/NetworkManager/conf.d/dns.conf
[main]
dns=dnsmasq
EOF

# 编译 dtbs/ 下内核包没有自带的机型设备树
sh -e scripts/build_dtbs.sh "$(cat ${CHROOT}/usr/share/kernel/*/kernel.release)" ${CHROOT}/boot/dtbs/qcom

# rootfs 本身和型号无关：设备树和 extlinux.conf 都在 /boot 下，由 build_images.sh
# 按型号分别装进各自的 boot.img。这里只提前确认要构建的型号都有设备树。
for board in ${BOARDS}; do
    if [ ! -e "${CHROOT}/boot/dtbs/qcom/msm8916-${board}.dtb" ]; then
        echo "找不到型号 ${board} 的设备树 msm8916-${board}.dtb" >&2
        exit 1
    fi
done
# 内核包带了所有高通平台的设备树，只留 msm8916 的，其余机型用不到
find ${CHROOT}/boot/dtbs -name '*.dtb' ! -name 'msm8916-*.dtb' -delete
find ${CHROOT}/boot/dtbs -mindepth 1 -type d -empty -delete

# 内存策略：zram（zstd，256 MB，优先级 100）+ 256 MB swapfile（优先级 10）
# 内核先用高优先级的 zram，写满后才落到 eMMC 上的 swapfile，减少闪存写入。
cat << EOF > ${CHROOT}/etc/conf.d/zram-init
load_on_start=yes
unload_on_stop=yes
num_devices=1

# zram0：swap，size 单位 MB，flag 为 swap 优先级
type0=swap
flag0=100
size0=256
algo0=zstd
EOF

# create 256MB swapfile
dd if=/dev/zero of=${CHROOT}/swapfile bs=1M count=256
chmod 600 ${CHROOT}/swapfile
mkswap ${CHROOT}/swapfile

# update fstab
echo "/dev/mmcblk0p14\t/boot\text2\tdefaults\t0 2" > ${CHROOT}/etc/fstab
echo "/swapfile\tnone\tswap\tsw,pri=10\t0 0" >> ${CHROOT}/etc/fstab

# copy gadget-tool templates
cp -a configs/templates ${CHROOT}/etc/gt

# backup rootfs
tar cpzf alpine_rootfs.tgz \
    --exclude="root/*" \
    --exclude="usr/bin/qemu-aarch64" \
    -C rootfs .
