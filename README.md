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

只有 `miui.car.server.jar` 挂载到 `/system_ext/framework/`。系统启动后通过 Android 软件包管理器把两个原始签名 APK 安装为主用户的普通应用，由 Android 处理原生库。

## 安装与管理

1. 在 Magisk 或 APatch 中安装发布的模块 ZIP，然后重启。
2. 打开管理页面：APatch 使用模块 WebUI；Magisk 使用 [WebUI X: Portable](https://github.com/MMRLApp/WebUI-X-Portable/releases)，允许 Root 和 Shell 权限。
3. 开启“部署组件”并确认，再次重启。
4. 启动完成后返回页面，刷新查看两个普通应用的安装结果和车联服务状态。通过“连接设置”打开 CarWith。

初装和升级均默认关闭部署。APatch 安装后的模块不含 `system/` 目录，通过自带只读镜像挂载 JAR，无需安装 MetaModule。Magisk 使用原生模块挂载。

启用部署后，模块会校验已安装的 CarWith APK，并向匹配版本授予 `WRITE_SECURE_SETTINGS`，修复连接车机时写入系统设置失败导致的闪退。Android 会保存这项权限，取消部署后可能继续保留。

从旧版升级时，先重启让 Root 管理器替换旧版模块，再开启部署。旧版系统应用随旧挂载退出。重新部署后，模块此前附带的 CarLife 8.8.4 普通应用会原地更新至 8.8.5，保留应用数据。其他同包名版本会保留。如页面显示“检测到系统应用”，可通过诊断路径定位旧模块或 ROM 自带版本。应用安装错误可查看模块内的 `state/apps.log`。

## 取消与卸载

- **取消部署：** 关闭页面中的部署开关并重启，服务 JAR 停止挂载。
- **卸载：** 在 Root 管理器中卸载模块，然后重启。若还要移除两个普通应用，可在 Android 应用管理中卸载。

取消部署和卸载模块均保留已安装的普通应用。

## 验证范围

主机测试覆盖安装与升级布局、挂载回滚、普通应用安装、权限校验及页面状态。“基础服务就绪”表示包类型、APK 哈希、CarWith 所需权限、JAR 和服务注册检查通过。车机连接仍需在目标 HyperOS 设备上验证。

## 源码与来源

GitHub 源码包的 `payloads/` 已包含 CarWith、CarLife 两个原始 APK 和服务 JAR。构建脚本生成只含 JAR 的 APatch 镜像，详见 [tools/README_carwith.md](tools/README_carwith.md)。

第三方来源与许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 和 [licenses/](licenses/)。

## 发布

推送 `main` 只更新源码。推送与 `module.prop` 版本一致的 Git 标签（如 `v1.2.4`）后，GitHub Actions 会构建并测试模块 ZIP，成功后发布至 [Releases](https://github.com/voxqon/carwith_mondrian_eea/releases)。也可以在 **Actions → Release → Run workflow** 中选择 `main`，输入已推送的标签并运行。
