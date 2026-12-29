# Board list and helpers. Source with `. scripts/boards.sh` from the repo root.
#
# BOARDS selects what to build: space or comma separated, or "all".
# Falls back to BOARD, then to thwc-ufi001c.

# Same order as the workflow dropdown: boards with an in-kernel dtb first
ALL_BOARDS="thwc-ufi001c thwc-uf896 yiming-uz801v3 gexing-sp970 thwc-ufi001b thwc-ufi003 thwc-mf601sl thwc-mf32"

BOARDS=$(echo "${BOARDS:-${BOARD:-thwc-ufi001c}}" | tr ',' ' ')
case "$(echo ${BOARDS})" in
    all|ALL|All)
        BOARDS=${ALL_BOARDS}
        ;;
esac

# lk1st needs its board compatible at build time. It only affects the model
# name shown in fastboot and which key enters fastboot.
# Only UFI001B/C have a matching upstream entry (key on GPIO 37). The rest use
# yiming,uz801-v3, which defines no key, so they cannot enter fastboot by key.
# Override for all boards with LK2ND_COMPATIBLE.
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

# aboot file name under build/; boards with the same compatible share one
aboot_file() {
    echo "aboot-$(lk2nd_compatible "$1" | tr ',' '-').mbn"
}

# Human-readable board name, used in the Release title and notes
board_label() {
    case "$1" in
        all|ALL|All)    echo "all boards" ;;
        thwc-ufi001c)   echo "UFIxxx" ;;
        thwc-uf896)     echo "UF896" ;;
        gexing-sp970)   echo "SP970 / SP970V10 / SP970V11 / SP970V13" ;;
        thwc-ufi001b)   echo "UFI001B" ;;
        thwc-ufi003)    echo "UFI003 / UFI103S / W001 / QRZL903" ;;
        thwc-mf601sl)   echo "MF601SL" ;;
        thwc-mf32)      echo "MF32" ;;
        *)              echo "$1" ;;
    esac
}
