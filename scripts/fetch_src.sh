#!/bin/sh -e

# 从上游下载 lk2nd / qhypstub / qtestsign 源码到 src/
#
# 默认取各仓库默认分支的最新提交。需要固定版本时，用环境变量指定
# 分支、标签或提交号，例如：
#   LK2ND_REF=99297666a scripts/fetch_src.sh
#
# 注意：每次运行都会删除并重新下载 src/ 下对应目录，本地修改不会保留。

UPSTREAM=${UPSTREAM=https://github.com/msm8916-mainline}

fetch() {
    name=$1
    ref=${2:-HEAD}

    rm -rf "src/${name}"
    git init -q "src/${name}"
    git -C "src/${name}" remote add origin "${UPSTREAM}/${name}.git"
    git -C "src/${name}" fetch -q --depth 1 origin "${ref}"
    git -C "src/${name}" checkout -q FETCH_HEAD

    echo "${name}: $(git -C "src/${name}" log -1 --format='%H %ad' --date=short)"
}

mkdir -p src

fetch lk2nd "${LK2ND_REF}"
fetch qhypstub "${QHYPSTUB_REF}"
fetch qtestsign "${QTESTSIGN_REF}"
