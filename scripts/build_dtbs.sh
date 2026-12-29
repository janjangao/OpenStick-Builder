#!/bin/sh -e

# Compile dtbs/*.dts into the given directory.
#
# Usage: scripts/build_dtbs.sh <kernel release> <output dir>
#
# Headers must match the running kernel, so they are fetched from the matching
# msm8916-mainline/linux tag. Existing .dtb files are not overwritten.

KERNEL_RELEASE=$1
OUT=$2
KERNEL_REPO=${KERNEL_REPO=https://github.com/msm8916-mainline/linux.git}
KERNEL_REF=${KERNEL_REF:-v${KERNEL_RELEASE}}

if [ -z "${KERNEL_RELEASE}" ] || [ -z "${OUT}" ]; then
    echo "Usage: $0 <kernel release> <output dir>" >&2
    exit 1
fi

SRC=$(mktemp -d)
trap 'rm -rf "${SRC}"' EXIT

echo "Fetching kernel dts sources ${KERNEL_REF}"
git clone -q --depth 1 --filter=blob:none --sparse -b "${KERNEL_REF}" "${KERNEL_REPO}" "${SRC}"
# include/uapi/linux: dt-bindings/input/linux-event-codes.h symlinks into it
git -C "${SRC}" sparse-checkout set arch/arm64/boot/dts/qcom include/dt-bindings include/uapi/linux

mkdir -p "${OUT}"

for dts in dtbs/*.dts; do
    name=$(basename "${dts}" .dts)

    if [ -e "${OUT}/${name}.dtb" ]; then
        echo "Skipping ${name}: shipped by the kernel package"
        continue
    fi

    echo "Compiling ${name}"
    # Preprocess to a file first: in a pipe, a cpp failure would go unnoticed
    cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
        -I "${SRC}/include" \
        -I "${SRC}/arch/arm64/boot/dts/qcom" \
        -I dtbs \
        -o "${SRC}/${name}.pre.dts" "${dts}"
    dtc -q -I dts -O dtb -o "${OUT}/${name}.dtb" "${SRC}/${name}.pre.dts"
done
