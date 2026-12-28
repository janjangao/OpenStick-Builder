# 型号列表和型号相关的公共函数，由其他脚本用 `. scripts/boards.sh` 引入（需在仓库根目录执行）。
#
# 要构建的型号用 BOARDS 环境变量指定：空格或逗号分隔，all 表示全部。
# 没设置 BOARDS 时取 BOARD（单个型号），再没有就默认 thwc-ufi001c。

ALL_BOARDS="gexing-sp970 thwc-mf601sl thwc-uf896 thwc-ufi001b thwc-ufi001c thwc-ufi003 ufi-mf32 yiming-uz801v3"

BOARDS=$(echo "${BOARDS:-${BOARD:-thwc-ufi001c}}" | tr ',' ' ')
if [ "$(echo ${BOARDS})" = "all" ]; then
    BOARDS=${ALL_BOARDS}
fi

# lk1st 没有上一级引导程序可以询问硬件信息，必须在编译时指定板型。
# lk2nd 上游（lk2nd/device/dts/msm8916/msm8916-512mb-mtp.dts）只为下面两种随身 WiFi
# 提供了专门的定义。其余型号沿用 yiming,uz801-v3：它不定义任何按键，不会因为引脚
# 不匹配而误进 fastboot。需要时可以用 LK2ND_COMPATIBLE 环境变量覆盖（对所有型号生效）。
lk2nd_compatible() {
    if [ -n "${LK2ND_COMPATIBLE}" ]; then
        echo "${LK2ND_COMPATIBLE}"
        return
    fi
    case "$1" in
        thwc-ufi001c|thwc-ufi001b)
            echo "thwc,ufi001c"
            ;;
        *)
            echo "yiming,uz801-v3"
            ;;
    esac
}

# 某个型号对应的 aboot 文件名（build/ 下），板型相同的型号共用一个
aboot_file() {
    echo "aboot-$(lk2nd_compatible "$1" | tr ',' '-').mbn"
}
