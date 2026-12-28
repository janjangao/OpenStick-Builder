#!/bin/sh -e

# 用法: sudo ./build.sh [设备型号]
# 设备型号决定启动用的设备树，默认 thwc-ufi001c
if [ -n "$1" ]; then
    export BOARD=$1
fi

echo "Install dependencies\n"
scripts/install_deps.sh

echo "\nFetch lk2nd, qhypstub and qtestsign sources\n"
scripts/fetch_src.sh

echo "\nBuild hyp and aboot firmware\n"
scripts/build_hyp_aboot.sh

echo "\nExtract MSM8916 firmware\n"
scripts/extract_fw.sh

echo "\nCreate rootfs\n"
scripts/alpine_rootfs.sh

echo "\nCreate images\n"
scripts/build_images.sh
