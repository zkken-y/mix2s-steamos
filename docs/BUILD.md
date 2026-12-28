# 构建说明

## 环境

内核、根文件系统和设备工具在 Linux 或 WSL2 中构建。依赖包括：

```text
ARM64 GCC/binutils, make, flex, bison, bc, libssl-dev, libelf-dev,
cpio, device-tree-compiler, rsync, btrfs-progs, lbzip2, zstd,
squashfs-tools, e2fsprogs, android-sdk-libsparse-utils,
qemu-user-static, Python 3.11+, pyelftools
```

Windows 设备操作脚本使用 PowerShell 和自行放置在 `tools/platform-tools/` 的 Google Platform-Tools。

工作目录默认位于当前 Linux 用户的 `~/mix2s-steamos-work`，可通过 `MIX2S_WORK` 覆盖。将工作目录放在 Linux 文件系统中，以保留权限、符号链接和扩展属性。

```bash
export MIX2S_WORK="$HOME/mix2s-steamos-work"
export MIX2S_KERNEL_DIR="$MIX2S_WORK/kernel-7.2.8"
```

## 源码与本机资料

按照 `config/sources.json` 获取 SteamOS ARM 恢复镜像、Linux 源码和固定版本的 SDM845 参考源码，放到 `downloads/`。`fetch_artifact.py` 支持分段下载；运行 `--help` 查看参数。

从 Fastboot 和 Recovery 采集本机资料，并保留原始分区备份：

- `Collect-Fastboot.ps1` 采集 Fastboot 信息。
- `collect_recovery.py` 采集 Recovery 及分区信息。
- `verify_backups.py` 校验本地备份。

这些资料保存在被 Git 排除的 `reports/` 中，不随仓库发布。Windows ADB 无法发现已经枚举的 Recovery 接口时，可在启动 ADB server 前设置 `ADB_LIBUSB=0`。

设备固件和原始 BusyBox/initramfs 需要自行准备。`extract_local_base.sh` 面向已有 Polaris SquashFS 硬件底座，包含来源校验；其他固件组织方式需要按实际目录适配。它不会从仓库获取私人原镜像。

## 构建顺序

```bash
# 从官方镜像整理 ARM 用户态。
bash scripts/prepare_reference.sh

# 使用固定源码、配置和设备补丁准备内核。
bash scripts/prepare_kernel.sh downloads/linux-7.2.8.tar.xz
bash scripts/build_kernel.sh

# 构建 CPU 相关模块，以及用于 Steam 型号识别的兼容层。
bash scripts/build_cpu_modules.sh
bash scripts/build_cpuinfo_adapter.sh

# 电池支持使用现有内核二进制，另编译设备树和匹配模块。
bash scripts/build_battery.sh

# 构建设备工具和启动提示。
bash scripts/build_bluetooth.sh
bash scripts/build_input_test.sh
bash scripts/build_demo.sh
```

`build_hardware_tools.sh` 需要 QRTR 和 RMTFS 源码目录，通过 `MIX2S_QRTR_SOURCE` 和 `MIX2S_RMTFS_SOURCE` 指定。提供源码及配套硬件固件后，运行该脚本生成设备所需工具。

设备服务使用匹配内核的 `socinfo`、`lmh`、`osm-l3` 模块，按依赖顺序加载。电池模块为 PMIC ADC 和 PMI8998 fuel gauge。编译模块的内核构建目录需要保留相应配置及符号版本文件。

构建启动镜像：

```bash
MIX2S_CPU_MODULES=1 \
MIX2S_BATTERY_MODULES=1 \
MIX2S_KERNEL_OUT="$PWD/build/kernel-battery" \
MIX2S_BOOT_OUT="$PWD/build/boot" \
bash scripts/build_boot.sh
```

首次构建还需要 `original-initramfs` 中的 BusyBox 和设备固件。USB 维护密钥会在本地生成，保存在被排除的 `reports/private/` 中；构建后的启动镜像包含该本机密钥，不应作为通用镜像直接分享。

构建根文件系统：

```bash
bash scripts/build_rootfs.sh
bash scripts/finalize_rootfs.sh
```

根镜像默认使用 14 GiB ext4；安装前必须检查目标 system 容量。固件、硬件服务和首次启动后配置仍需与自己的设备布局对应。

## 安装与维护

`Flash-Prototype.ps1` 校验设备、容量、备份和镜像后写入 system，并临时启动对应 boot。`Install-VerifiedBoot.ps1` 单独写入 boot，要求目标设备与本地 Recovery 报告一致，并核对原 boot 备份和载荷允许列表。

`migrate_home.sh` 会格式化它明确指定的 userdata 分区，不适用于未知容量或未知布局。已有迁移的收尾工具为 `finish_home_migration.sh`。修改容量条件前先核对分区资料。

维护工具包括 `Invoke-Device.ps1`、`Send-DeviceFile.ps1` 和 `Get-DeviceFile.ps1`。单次只使用一个 USB 串口连接；文件传输通过块校验及完整文件 SHA-256 确认完整性。

本项目只管理自己的设备组件，不使用 Steam Frame 整盘分区表和 A/B 更新流程。
