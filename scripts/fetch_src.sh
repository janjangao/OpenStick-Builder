#!/bin/sh -e

# Fetch the latest lk2nd / qhypstub / qtestsign into src/
#
# Each run deletes and re-downloads them; local changes are lost.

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
