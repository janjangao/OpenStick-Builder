#!/bin/sh -e

# Build hyp and aboot (lk1st) into build/
#   build/hyp.mbn                  shared by all boards
#   build/aboot-<compatible>.mbn   one per lk1st compatible, see scripts/boards.sh

. scripts/boards.sh

mkdir -p build
# Remove stale aboot files; existence is used below to skip repeat builds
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
        echo "Board ${board}, lk1st compatible ${compatible} (already built)"
        continue
    fi
    echo "Board ${board}, lk1st compatible ${compatible}"

    # The compatible is compiled in: rebuild from scratch for each one
    rm -rf src/lk2nd/build-lk1st-msm8916
    make -C src/lk2nd LK2ND_BUNDLE_DTB="msm8916-512mb-mtp.dtb" LK2ND_COMPATIBLE="${compatible}" \
        TOOLCHAIN_PREFIX=arm-none-eabi- lk1st-msm8916

    # test sign
    python3 src/qtestsign/qtestsign.py aboot src/lk2nd/build-lk1st-msm8916/emmc_appsboot.mbn \
        -o "${out}"
done
