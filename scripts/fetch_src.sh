#!/bin/sh -e

# 从上游下载 lk2nd / qhypstub / qtestsign 源码到 src/
#
# 始终取各仓库默认分支的最新提交。
#
# 注意：每次运行都会删除并重新下载 src/ 下对应目录，本地修改不会保留。

UPSTREAM=${UPSTREAM=https://github.com/msm8916-mainline}

fetch() {
    name=$1

    rm -rf "src/${name}"
    git init -q "src/${name}"
    git -C "src/${name}" remote add origin "${UPSTREAM}/${name}.git"
    git -C "src/${name}" fetch -q --depth 1 origin HEAD
    git -C "src/${name}" checkout -q FETCH_HEAD

    echo "${name}: $(git -C "src/${name}" log -1 --format='%H %ad' --date=short)"
}

mkdir -p src

fetch lk2nd
fetch qhypstub
fetch qtestsign
