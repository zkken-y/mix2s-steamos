# 首次安装包

首次安装包采用 Fastboot 线刷方式，不能在 TWRP 中直接安装 ZIP。仅面向已解锁 Bootloader 的小米 MIX 2S / polaris，Windows 安装器自带本地 Platform-Tools。

## 分区布局

系统装进 userdata，系统文件、Steam 账号和游戏共用该文件系统。包内初始文件系统为 14 GiB，首次开机通过 `resize2fs` 在线扩展到目标手机 userdata 的实际容量。安装器要求 userdata 至少能容纳镜像并额外留出 4 GiB，boot 分区为 64 MiB。不使用固定 `/dev/sda22` 或设备序列号，不要求扩容 system，也不改 GPT。

仅写入 boot 和 userdata。**安装会清空 userdata 中的所有个人数据。** 保留的 system/vendor 不等于保留可直接使用的 Android；恢复 Android 需要恢复本机原 boot，并重新格式化 userdata，必要时重新刷完整官方系统。

## 使用

1. 备份手机个人资料，解锁 Bootloader，完整解压安装包。
2. 临时启动或进入针对 polaris 的 TWRP/OrangeFox，允许 ADB。
3. 运行 `Install.cmd`，核对提示并输入 `ERASE`。安装器先备份并校验该手机的 boot/Recovery，再回到 Fastboot，复核机型、解锁状态和容量，然后写入 userdata 和 boot。
4. 等待首次启动及文件系统扩展，联网后登录自己的 Steam 账号。

`Backup.cmd` 可单独备份；`Check.cmd` 只检查。已在 Fastboot 的手机需要先用 Recovery 生成自己的备份，不能使用别人的备份或开发设备报告。备份存入解压目录下的 `backups/`，不要重新发布该目录。

## 构建

沿用 [构建说明](BUILD.md) 准备内核、模块、硬件工具和登录前的离线根文件系统。首次安装包不能使用已经登录过的系统作为底座。

```bash
bash scripts/build_first_install.sh
git add installer scripts/prepare_public_rootfs.py scripts/audit_public_image.py \
    scripts/build_first_install.sh scripts/package_first_install.py board/polaris-firstboot
python3 scripts/package_first_install.py
```

打包脚本只将 Git 跟踪的源码放入源码快照，因此新增源码需要先加入 Git。输出位于 `build/first-install/`。初始构建拒绝覆盖已存在的工作镜像，重建时应保留旧输出并使用新的 `MIX2S_WORK` 工作目录。

压缩中断后，可使用 `python3 scripts/package_first_install.py --reuse-stage` 复用已生成清单的暂存目录。工具会在流式压缩时重新计算镜像哈希并与原清单比较；旧的临时压缩文件会保留，已完成的 ZIP 不会覆盖。

公开启动镜像使用独立 initramfs，不含开发测试载荷、维护密钥或共享 USB 维护服务。根镜像从登录前的离线底座复制，清除用户配置、账号缓存、网络与蓝牙状态、主机身份和日志，并运行独立隐私检查。首次启动不预设 Steam 登录状态。

## 限制

userdata-root 首次安装路径仍需在原厂布局手机上实刷验证。固定内核、睡眠、关机、音频和 SteamOS Manager 的已知适配限制仍然存在；不能将打包完成等同于主线死机问题已全部解决。完整说明见包内 `README.txt`。
