#!/bin/sh -e

make -C src/qhypstub CROSS_COMPILE=aarch64-linux-gnu-

# patch to reduce mmc speed as some boards have intermittent failures when
# inititalizing the mmc (maybe due to using old/recycled flash chips)
echo 'DEFINES += USE_TARGET_HS200_CAPS=1' >> src/lk2nd/project/lk1st-msm8916.mk

# lk1st 没有上一级引导程序可以询问硬件信息，必须在编译时指定板型。
# lk2nd 上游（lk2nd/device/dts/msm8916/msm8916-512mb-mtp.dts）只为下面两种随身 WiFi
# 提供了专门的定义。其余型号沿用 yiming,uz801-v3：它不定义任何按键，不会因为引脚
# 不匹配而误进 fastboot。需要时可以用 LK2ND_COMPATIBLE 环境变量覆盖。
BOARD=${BOARD:-thwc-ufi001c}
if [ -z "${LK2ND_COMPATIBLE}" ]; then
    case "${BOARD}" in
        thwc-ufi001c|thwc-ufi001b)
            LK2ND_COMPATIBLE="thwc,ufi001c"
            ;;
        *)
            LK2ND_COMPATIBLE="yiming,uz801-v3"
            ;;
    esac
fi
echo "设备型号 ${BOARD}，lk1st 板型 ${LK2ND_COMPATIBLE}"

make -C src/lk2nd LK2ND_BUNDLE_DTB="msm8916-512mb-mtp.dtb" LK2ND_COMPATIBLE="${LK2ND_COMPATIBLE}" \
    TOOLCHAIN_PREFIX=arm-none-eabi- lk1st-msm8916

# test sign
mkdir -p files
python3 src/qtestsign/qtestsign.py hyp src/qhypstub/qhypstub.elf \
    -o files/hyp.mbn
python3 src/qtestsign/qtestsign.py aboot src/lk2nd/build-lk1st-msm8916/emmc_appsboot.mbn \
    -o files/aboot.mbn
