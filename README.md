# OpenStick 镜像构建工具
适用于基于 MSM8916 的 4G 调制解调器 USB 网卡的镜像构建工具

本构建工具使用由 [postmarketOS](https://postmarketos.org/) 为高通 MSM8916 设备提供的预编译[内核](https://pkgs.postmarketos.org/package/v26.06/postmarketos/aarch64/linux-postmarketos-qcom-msm8916)。

> [!NOTE]
> 此分支生成 `alpine` 镜像，如需 `debian` 镜像请使用 [main 分支](https://github.com/kinsamanka/OpenStick-Builder/tree/main)。

## 构建说明
### 本地构建
需要 Debian / Ubuntu 系统。x86 主机要求 **Debian 13** 或 **Ubuntu 25.04** 及以上（依赖静态链接的 `qemu-user`），ARM64 主机没有这个限制
- 克隆仓库
  ```shell
  git clone -b alpine https://github.com/kinsamanka/OpenStick-Builder.git
  cd OpenStick-Builder/
  ```
#### 快速构建
- 构建
  ```shell
  cd OpenStick-Builder/
  sudo ./build.sh
  ```
  默认按 **UFI001C**（`thwc-ufi001c`）生成。其他型号在后面加上型号名，例如：
  ```shell
  sudo ./build.sh thwc-uf896
  ```
  可用的型号：`thwc-ufi001c`、`thwc-uf896`、`yiming-uz801v3`、`thwc-ufi001b`、`thwc-ufi003`、`gexing-sp970`、`thwc-mf32`、`thwc-mf601sl`

  也可以一次构建多个型号，或用 `all` 构建全部。根文件系统等通用部分只会构建一次：
  ```shell
  sudo ./build.sh thwc-ufi001c thwc-ufi003
  sudo ./build.sh all
  ```
#### 不带 4G 的镜像
基带数据损坏、4G 已经用不了的设备，可以加 `NO_MODEM=1` 构建不带 4G 的镜像：
```shell
sudo NO_MODEM=1 ./build.sh thwc-ufi001c
```
和普通镜像的区别：
- 不安装 ModemManager、rmtfs 等基带相关的软件，也不让内核启动基带
- 设备树里关掉了基带，原本预留给它的 86 MB 内存归还给系统使用
- WiFi 热点不再开机自动开启（没有 4G 可以共享）。刷机后通过 USB 网络登录，把 WiFi 连到现有网络：
  ```shell
  nmcli device wifi connect <SSID> password <密码>
  ```
  仍然需要热点时可以手动开启：`nmcli connection up hotspot`

WiFi 固件是从设备的 `modem` 分区读取的，所以这个分区本身必须完好，刷机时仍要按下面的步骤恢复原始分区。

#### 详细步骤
- 安装依赖
  ```shell
  sudo scripts/install_deps.sh
  ```
- 下载上游源码

  从 [msm8916-mainline](https://github.com/msm8916-mainline) 下载最新的 lk2nd、qhypstub 和 qtestsign 到 `src/`。
  ```shell
  sudo scripts/fetch_src.sh
  ```
- 构建 hyp 和 lk2nd

  这些自定义引导加载程序支持 `extlinux.conf` 文件的基本功能，类似于 u-boot 和 depthcharge。
  ```shell
  sudo scripts/build_hyp_aboot.sh
  ```
- 提取高通固件

  提取引导加载程序并创建新的分区表，充分利用 eMMC 的全部空间。
  ```shell
  sudo scripts/extract_fw.sh
  ```
- 创建根文件系统
  ```shell
  sudo scripts/alpine_rootfs.sh
  ```
- 创建镜像
  ```shell
  sudo scripts/build_images.sh
  ```

分步执行时，用 `BOARDS` 环境变量指定型号（空格或逗号分隔，`all` 为全部），每一步都要带上，例如 `sudo BOARDS=all scripts/build_images.sh`。`NO_MODEM=1` 同样每一步都要带。不指定时默认 `thwc-ufi001c`。

生成的固件文件按型号保存在 `files/<型号>/` 目录下，每个目录都是完整的一套刷机文件。中间产物在 `build/` 目录下。

### 通过 Github Actions 在云端构建
1. Fork 本仓库
2. 运行 [Build workflow](../../actions/workflows/build.yml)
   - 点击并运行 ***Run workflow***
   - 工作流完成后，点击工作流摘要，然后下载生成的构件

## 自定义
编辑 [`scripts/alpine_rootfs.sh`](scripts/alpine_rootfs.sh#L33) 以添加或删除软件包。

## 固件安装
> [!WARNING]  
> 以下命令可能导致设备变砖，使其无法启动。请谨慎操作，风险自负！

> [!IMPORTANT]  
> 请务必先使用命令 `edl rf orig_fw.bin` 备份原始固件！

### 前置条件
- [EDL](https://github.com/bkerler/edl)
- Android fastboot 工具
  ```
  sudo apt install fastboot
  ```

### 步骤
- 参照此[教程](https://wiki.postmarketos.org/wiki/Zhihe_series_LTE_dongles_(generic-zhihe)#How_to_enter_flash_mode)进入高通 EDL 模式
- 备份必要分区

  需要从原始固件中提取以下文件：
  
     - `fsc.bin`
     - `fsg.bin`
     - `modem.bin`
     - `modemst1.bin`
     - `modemst2.bin`
     - `persist.bin`
     - `sec.bin`

  如果这些文件已存在，可跳过此步骤。
  ```shell
  for n in fsc fsg modem modemst1 modemst2 persist sec; do
      edl r ${n} ${n}.bin
  done
  ```
- 安装 `aboot`
  ```shell
  edl w aboot aboot.mbn
  ```
- 重启进入 fastboot 模式
  ```shell
  edl e boot
  edl reset
  ```
- 刷入固件
  ```shell
  fastboot flash partition gpt_both0.bin
  fastboot flash aboot aboot.mbn
  fastboot flash hyp hyp.mbn
  fastboot flash rpm rpm.mbn
  fastboot flash sbl1 sbl1.mbn
  fastboot flash tz tz.mbn
  fastboot flash boot boot.img
  fastboot flash rootfs rootfs.img
  ```
- 恢复原始分区
  ```shell
  for n in fsc fsg modem modemst1 modemst2 persist sec; do
      fastboot flash ${n} ${n}.bin
  done
  ```
- 重启
  ```shell
  fastboot reboot
  ```

## 安装后配置
- 网络配置
  
  | wlan0 | |
  | ----- | ---- |
  | SSID | Openstick |
  | 密码 | openstick |
  | IP 地址 | 192.168.43.1 |

  | usb0 | |
  | ----- | ---- |
  | IP 地址 | 192.168.42.1 |

- 默认用户
  
  | | |
  | ----- | ---- |
  | 用户名 | root |
  | 密码 | root |