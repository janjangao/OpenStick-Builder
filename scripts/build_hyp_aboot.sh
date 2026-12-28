#!/bin/sh -e

# 编译 hyp 和 aboot（lk1st），输出到 build/
#   build/hyp.mbn            所有型号通用
#   build/aboot-<板型>.mbn   每种 lk1st 板型一个，见 scripts/boards.sh

. scripts/boards.sh

mkdir -p build
# 清掉上次构建留下的 aboot，下面靠文件是否存在来判断某种板型编过没有
rm -f build/aboot-*.mbn

make -C src/qhypstub CROSS_COMPILE=aarch64-linux-gnu-
python3 src/qtestsign/qtestsign.py hyp src/qhypstub/qhypstub.elf \
    -o build/hyp.mbn

# patch to reduce mmc speed as some boards have intermittent failures when
# inititalizing the mmc (maybe due to using old/recycled flash chips)
echo 'DEFINES += USE_TARGET_HS200_CAPS=1' >> src/lk2nd/project/lk1st-msm8916.mk

for board in ${BOARDS}; do
    compatible=$(lk2nd_compatible "${board}")
    out=build/$(aboot_file "${board}")

    if [ -e "${out}" ]; then
        echo "设备型号 ${board}，lk1st 板型 ${compatible}（已编译）"
        continue
    fi
    echo "设备型号 ${board}，lk1st 板型 ${compatible}"

    # 板型是编译进去的，换板型要从头编译，避免沿用上一种板型的中间文件
    rm -rf src/lk2nd/build-lk1st-msm8916
    make -C src/lk2nd LK2ND_BUNDLE_DTB="msm8916-512mb-mtp.dtb" LK2ND_COMPATIBLE="${compatible}" \
        TOOLCHAIN_PREFIX=arm-none-eabi- lk1st-msm8916

    # test sign
    python3 src/qtestsign/qtestsign.py aboot src/lk2nd/build-lk1st-msm8916/emmc_appsboot.mbn \
        -o "${out}"
done
