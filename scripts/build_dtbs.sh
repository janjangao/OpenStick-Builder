#!/bin/sh -e

# 编译 dtbs/ 下的设备树源文件，输出到指定目录
#
# 用法: scripts/build_dtbs.sh <内核版本> <输出目录>
#   内核版本取自内核包的 kernel.release，例如 6.12.1-msm8916
#
# .dts 依赖内核源码里的 msm8916-pm8916.dtsi 和 dt-bindings 头文件，而且必须和实际
# 运行的内核版本一致，所以按版本号从 msm8916-mainline/linux 取对应标签的这两个目录。
#
# 输出目录里已经存在的同名 .dtb（内核包自带的）不会被覆盖。

KERNEL_RELEASE=$1
OUT=$2
KERNEL_REPO=${KERNEL_REPO=https://github.com/msm8916-mainline/linux.git}
KERNEL_REF=${KERNEL_REF:-v${KERNEL_RELEASE}}

if [ -z "${KERNEL_RELEASE}" ] || [ -z "${OUT}" ]; then
    echo "用法: $0 <内核版本> <输出目录>" >&2
    exit 1
fi

SRC=$(mktemp -d)
trap 'rm -rf "${SRC}"' EXIT

echo "下载内核设备树源码 ${KERNEL_REF}"
git clone -q --depth 1 --filter=blob:none --sparse -b "${KERNEL_REF}" "${KERNEL_REPO}" "${SRC}"
# include/uapi/linux 是因为 dt-bindings/input/linux-event-codes.h 是指向它的符号链接
git -C "${SRC}" sparse-checkout set arch/arm64/boot/dts/qcom include/dt-bindings include/uapi/linux

mkdir -p "${OUT}"

for dts in dtbs/*.dts; do
    name=$(basename "${dts}" .dts)

    if [ -e "${OUT}/${name}.dtb" ]; then
        echo "跳过 ${name}：内核包已自带"
        continue
    fi

    echo "编译 ${name}"
    # 先预处理到临时文件再编译：直接用管道的话 cpp 失败不会让脚本退出
    cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
        -I "${SRC}/include" \
        -I "${SRC}/arch/arm64/boot/dts/qcom" \
        -I dtbs \
        -o "${SRC}/${name}.pre.dts" "${dts}"
    dtc -q -I dts -O dtb -o "${OUT}/${name}.dtb" "${SRC}/${name}.pre.dts"
done
