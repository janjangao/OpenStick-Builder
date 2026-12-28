#!/bin/sh -e

# 用法: sudo ./build.sh [设备型号...]
#   sudo ./build.sh                            默认 thwc-ufi001c
#   sudo ./build.sh thwc-uf896                 单个型号
#   sudo ./build.sh thwc-ufi001c thwc-ufi003   多个型号
#   sudo ./build.sh all                        全部型号
# 通用部分（rootfs 等）只构建一次，产物在 files/<型号>/ 下。
if [ -n "$1" ]; then
    export BOARDS="$*"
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
