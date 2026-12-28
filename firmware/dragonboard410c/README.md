# DragonBoard 410c 引导固件

`scripts/extract_fw.sh` 把这里的三个文件拷进刷机包，作为启动链里的闭源部分：

| 文件 | 作用 | SHA256 |
|---|---|---|
| `sbl1.mbn` | 第一级引导程序 | `c4a0d1bae403d8ba976b3c5282d2b14d7718363ab19c0dd8154b16d0727a8677` |
| `rpm.mbn` | 电源管理协处理器固件 | `9b1c3b84678dece48c7ace304e81a2277aa51b1ca5d7fd753953c2e135b02319` |
| `tz.mbn` | TrustZone 固件 | `2daaedaafeee5697b6d85aa329cc6af9bc7e661677e4594d75efb54e4b53fea1` |

## 来源

取自 Linaro 为 DragonBoard 410c 发布的最后一版引导固件包
`dragonboard-410c-bootloader-emmc-linux-176.zip`（21.12，构建号 176）。
三个文件本身是高通 2018 年 1 月的版本，此后没有更新。

原下载地址 `releases.linaro.org` 已下线。这里的文件是 2026-12-28 从第三方镜像下载的：

    https://github.com/boardport/linaro-releases/releases/download/db410c-rescue-21.12/dragonboard-410c-bootloader-emmc-linux-176.zip

压缩包 MD5 为 `1d7d6cb1626d0fdb033cd4735dbf12cb`，与镜像提供的 `MD5SUMS.txt` 一致。
没有和 Linaro 原始发布做过独立比对。

## 许可

这些文件是高通的闭源二进制，按同目录下 `LICENSE` 的条款再分发，分发时必须带上该文件。
