<img src="webroot/assets/carwith.png" alt="CarWith" width="64" height="64">

# CarWith for mondrian EEA

适用于 mondrian 欧版 HyperOS 的 CarWith 模块，支持 Magisk / APatch，提供中文 WebUI 部署管理。

## 兼容范围

| 项目 | 要求 |
| --- | --- |
| 设备 | `mondrian` / `mondrian_eea_global` |
| 系统 | `OS3.0.2.0.VMNEUXM`，Android 15 / SDK 35，ARM64 |
| Root | Magisk 26.4+ 或 APatch |
| APatch 内核 | 支持 EROFS、OverlayFS 和 loop 设备 |

安装和启动时会校验目标系统及核心框架。不支持其他系统版本；OTA 前请先取消部署并重启。

## 包含组件

| 组件 | 版本 |
| --- | --- |
| CarWith | `4.0.23-20261016` / `com.miui.carlink` |
| 小米定制 CarLife | `8.8.5` / `com.baidu.carlife.xiaomi`，含原始 ARM64 库 |
| 车联服务 | `miui.car.server.jar` |

模块在开机时将 CarWith 和 CarLife 挂载到 `/product/app/`，由 Android 扫描为系统应用。CarLife 的 ARM64 原生文件随应用挂载，`miui.car.server.jar` 挂载到 `/system_ext/framework/`。

## 安装与管理

1. 在 Magisk 或 APatch 中安装模块 ZIP，然后重启。首次安装和升级都会自动部署三个组件。
2. 启动完成后打开管理页面，查看系统应用和车联服务状态。通过“连接设置”打开 CarWith。APatch 使用模块 WebUI。Magisk 使用 [WebUI X: Portable](https://github.com/MMRLApp/WebUI-X-Portable/releases)，允许 Root 和 Shell 权限。

APatch 通过模块自带的只读镜像挂载组件，无需安装 MetaModule。Magisk 使用原生模块挂载。

系统完成启动后，模块会核对 CarWith 的 `CAPTURE_SECURE_VIDEO_OUTPUT` 和 `WRITE_SECURE_SETTINGS` 权限。升级时由 Android 处理已有的同签名应用。旧版安装的同版本 APK 可能仍显示为 `/data/app/` 下的系统应用更新。应用和权限的检查结果见模块内的 `state/apps.log`。

## 取消与卸载

- **取消部署**时关闭页面中的部署开关并重启，停止挂载三个组件。
- **卸载**时在 Root 管理器中移除模块并重启，系统会重新扫描没有模块挂载的应用目录。

## 验证范围

主机测试覆盖安装与升级布局、挂载回滚、系统应用和权限检查及页面状态。“基础服务就绪”表示系统应用、APK 和原生文件、CarWith 所需权限、JAR 和服务注册检查通过。车机连接仍需在目标 HyperOS 设备上验证。

## 源码与来源

GitHub 源码包的 `payloads/` 已包含 CarWith、CarLife 两个原始 APK 和服务 JAR。构建脚本会为 APatch 生成包含三个组件的只读镜像。详见 [tools/README_carwith.md](tools/README_carwith.md)。

第三方来源与许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 和 [licenses/](licenses/)。

## 发布

推送 `main` 只更新源码。推送与 `module.prop` 版本一致的 Git 标签（如 `v1.2.4`）后，GitHub Actions 会构建并测试模块 ZIP，成功后发布至 [Releases](https://github.com/voxqon/carwith_mondrian_eea/releases)。也可以在 **Actions → Release → Run workflow** 中选择 `main`，输入已推送的标签并运行。
