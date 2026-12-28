MIX 2S SteamOS 首次安装线刷包（预览版）
=====================================

仅支持小米 MIX 2S，代号 polaris。需要已解锁的 Bootloader 和 Windows 10/11。
这是 Fastboot 线刷包，不能在 TWRP 中选择“安装 ZIP”。

本包使用 userdata 作为 SteamOS 根分区，不需要扩容 system、不改 GPT。
首次开机自动把 ext4 文件系统扩展到 userdata 的实际容量，/home 与系统共用该空间。
只写入 boot 和 userdata；system、vendor、Recovery 及固件分区不改动。
无论原来运行 Android 还是其他系统，userdata 中的照片、应用和文件都会丢失。

隐私
----
系统来自登录前的离线底座，不包含制作者的 Steam 账号、登录令牌、Wi-Fi 密码、
蓝牙配对记录或维护密钥。首次启动后请联网并登录你自己的 Steam 账号。
共享 USB 维护入口和 SSH 已禁用。蓝牙地址、machine-id 由各台手机自行生成。

第一次安装
----------
1. 先备份手机中的个人资料。解锁 Bootloader；解锁步骤不由本包执行。
2. 完整解压压缩包到电脑，保留原来的目录结构，预留至少 20 GiB 空间。
3. 在电脑安装小米/Android Fastboot 和 ADB 驱动。压缩包内自带 Platform-Tools。
4. 使用针对 MIX 2S / polaris 的 TWRP 或 OrangeFox。若尚未安装 Recovery，可在
   Fastboot 下临时启动你自行取得的对应镜像，例如：
       platform-tools\fastboot.exe boot C:\你的路径\twrp-polaris.img
   不要使用 MIX 2、MIX 3 或其他机型的 Recovery。
5. 进入 TWRP/OrangeFox 主界面，允许 ADB 访问，保持 USB 连接。
6. 双击 Install.cmd。核对提示，输入大写 ERASE 才会继续。
   工具先备份并校验这台手机的 boot 和 Recovery，再重启到 Fastboot。
   检查机型、解锁状态、分区容量及完整包的 SHA-256 后，依次写入 userdata、boot。
7. 等待自动重启。首次开机需扩展文件系统，Steam 启动也需要时间；保持供电。
   出现 Steam 后连接 Wi-Fi，并使用你自己的账号登录。

如果已经在 Fastboot：先用 Recovery 运行 Backup.cmd，完成备份后再回 Fastboot
运行 Install.cmd。工具只接受当前手机序列号对应、校验通过的 boot 备份。
Check.cmd 只检查镜像和设备，不刷写、不清数据。

backups 文件夹是使用者自己的原 boot/Recovery 备份，必须保存在电脑上。
备份不包含原 Android 的个人数据，也不包含完整 system/vendor。
不要把使用后的 backups 文件夹再次打包发布给其他人。

失败与恢复
----------
任何错误都会停止后续写入。请保留窗口中的错误信息，不要在失败后手动锁 BL。
写入 userdata 中断后可保持 Fastboot，排除线缆/驱动问题，再用同一包重新安装。
如 boot 写入失败，可通过 Fastboot 刷回 backups 中当前手机的 boot.img。
如果新内核黑屏，按住电源键和音量下键回到 Fastboot。

恢复 Android：刷回这台手机备份的 boot，进入 Recovery 格式化 userdata，
必要时刷回对应机型的完整官方系统。原 Android 数据无法由本包恢复。
扩过分区的设备仍需遵循自己已有的分区布局恢复方案。

适配范围
--------
采用固定的 7.2.8 设备内核、CPU 和电量模块，以及 OpenGL/Zink Steam 界面。
原厂容量的 userdata-root 安装路径尚需实机验证，不能视为通用稳定正式版。
不保证已消除所有死机问题。音频、完整性能管理、实体按键唤醒及不同手柄的
兼容性仍需完善。当前内核缺少 tracefs，SteamOS Manager 尚不能正常运行。
官方 Steam Frame A/B 系统更新不支持此布局，Steam 客户端可自行更新。
相机、指纹和蜂窝通信不在当前适配范围内。

源码与第三方组件
----------------
设备适配源码及构建说明：https://github.com/zkken-y/mix2s-steamos
适配源码快照见 source.tar.gz；来源和版本见快照内 config/sources.json。
Steam、SteamOS 用户态、设备固件及 Platform-Tools 保留各自的许可证和使用条款。
本包不是 Valve 或小米官方产品。
