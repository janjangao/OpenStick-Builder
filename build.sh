#!/bin/sh -e

# Usage: sudo ./build.sh [board...]
#   sudo ./build.sh                            default: thwc-ufi001c
#   sudo ./build.sh thwc-ufi001c thwc-ufi003   several boards
#   sudo ./build.sh all                        all boards
# Builds Alpine and Debian images into files/<distro>/<board>/.
# Shared parts are built once.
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

echo "\nCreate Alpine rootfs\n"
scripts/alpine_rootfs.sh

# takes its kernel from the Alpine rootfs
echo "\nCreate Debian rootfs\n"
scripts/debian_rootfs.sh

echo "\nCreate images\n"
DISTRO=alpine scripts/build_images.sh
DISTRO=debian scripts/build_images.sh
