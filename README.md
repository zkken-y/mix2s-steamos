# mix2s-steamos

小米 MIX 2S（`polaris` / 骁龙 845）的非官方 SteamOS ARM 适配源码。使用 SteamOS ARM 用户态，配合设备内核、设备树、initramfs 和 systemd 服务启动独立 Gamescope 游戏会话。

## 功能

- Adreno 630 图形加速，Steam 界面使用 OpenGL / Zink / Turnip。
- 横屏全屏显示、触屏操作和 Steam 菜单。
- Wi-Fi、WCN3990 蓝牙及手柄配对支持。
- 骁龙 845 型号显示、大小核调频和电量百分比。
- 音量键、短按电源键熄屏、长按打开 Steam 原生电源菜单。
- s2idle 睡眠、RTC 唤醒及恢复后的背光处理。
- USB 连接时的息屏充电模式，以及长按电源键进入游戏会话。
- 将 userdata 用作独立 `/home` 和 Steam 数据空间。

本项目仍属于设备移植原型。音频输出、完整性能管理、实体按键唤醒和不同手柄的连接行为还需完善；不保证所有游戏或所有容量版本兼容。相机、指纹和蜂窝通信不在当前适配范围内。

当前使用固定版本的设备内核，不代表任意主线内核均可直接使用，也不保证已消除所有死机问题。当前内核缺少 tracefs，SteamOS Manager 尚不能正常运行；CPU 调频与电量支持由单独的设备模块和服务提供。

## 目录

| 目录 | 内容 |
| --- | --- |
| `kernel/` | 内核补丁、电池设备树扩展和电量计兼容补丁 |
| `config/` | 内核配置、上游来源和版本校验值 |
| `board/` | initramfs 入口、设备服务、输入与电源处理 |
| `scripts/` | 源码准备、构建、设备资料采集和安装工具 |
| `apps/` | 启动提示和简单 SDL 示例程序 |
| `tests/` | 镜像格式及启动镜像布局的自动检查代码 |

构建依赖和操作步骤见 [构建说明](docs/BUILD.md)。

## 安装前提

需要已解锁 Bootloader 的 MIX 2S、可用的 Fastboot / Recovery，以及本机分区备份。

首次安装的 Fastboot 线刷包采用 **userdata-root** 布局：系统与 `/home` 共用 userdata，首次开机自动扩展文件系统，保留原来的 system、vendor、Recovery 和 GPT。安装会清空 userdata；无需预先扩容 system。安装方法见 [首次安装说明](docs/FIRST-INSTALL.md)。这一新安装路径仍为预览版，原厂布局的实机兼容性尚待验证。

开发用旧版 system-root 镜像为 **14 GiB**，要求 system 分区具备相应容量，不能直接用于未扩容的默认布局。旧版 userdata 迁移脚本也包含固定容量约束。首次安装包不使用该迁移脚本，项目不会自动重分区。

安装脚本要求本机生成的备份资料、设备信息和镜像校验值。`Install-VerifiedBoot.ps1` 还限制可安装的内核与设备树载荷；更改源码后需要自行审查并维护允许列表。

仓库只发布源码、补丁和脚本，不包含系统镜像、Steam 客户端、专有固件、私人备份、设备报告或运行记录。

## 更新

Steam 客户端使用自身更新机制。Steam Frame 的官方 A/B 系统更新依赖不同的启动链和分区布局，不能直接用于 MIX 2S；本机内核、设备覆盖层及启动镜像由项目单独管理。

## 来源

- [SteamOS 下载](https://store.steampowered.com/steamos/download/?ver=steamframe)
- [Valve 恢复镜像目录](https://steamdeck-images.steamos.cloud/recovery/)
- [Linux](https://kernel.org/)
- [SDM845 Mainline](https://gitlab.com/sdm845-mainline/linux)
- [postmarketOS pmaports](https://gitlab.nura.eco/postmarketOS/pmaports)
- [Mesa Freedreno / Turnip](https://docs.mesa3d.org/drivers/freedreno.html)

具体版本和校验值位于 [config/sources.json](config/sources.json)。上游代码及补丁保留各自的许可证和作者声明。
