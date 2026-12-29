#!/bin/sh -e

# Usage: sudo ./build.sh [board...]
#   sudo ./build.sh                            default: thwc-ufi001c
#   sudo ./build.sh thwc-ufi001c thwc-ufi003   several boards
#   sudo ./build.sh all                        all boards
# Output goes to files/<board>/. Shared parts are built once.
#
# Image without 4G: sudo NO_MODEM=1 ./build.sh [board...]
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
