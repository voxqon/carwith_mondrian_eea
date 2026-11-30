# 构建与测试

GitHub 源码包以模块文件为仓库根目录，已包含安装器、页面资源、第三方许可，
以及两个原始 APK 和服务 JAR。构建时将 CarLife 的 49 个 ARM64 原生文件从已校验的 APK 提取到系统应用旁的 `lib/arm64/`。

## 构建

需要 Python 3.10+，以及支持 `--file-contexts` 的 `mkfs.erofs`。已使用
`mkfs.erofs 1.8.10` 构建验证。使用 `EROFS_MKFS` 环境变量指定工具完整路径，
或将其放入 PATH。

以下原始输入已随源码包附带，无需另行准备：

```text
payloads/
  CarWith_4.0.23-20261016.apk
  miui.car.server.jar
  CarLife_xiaomi_8.8.5_274.apk
```

CarWith 来自目标欧版设备上已有的小米签名安装包，JAR 来自国行 `OS3.0.8.0.VMNCNXM`。
CarLife 使用小米定制 `com.baidu.carlife.xiaomi` 8.8.5 / versionCode 274，
来源见 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。
构建器会拒绝哈希不一致的输入：

| 文件 | SHA-256 |
| --- | --- |
| CarWith APK | `23bc945cdca484e8a5e52325ccfa33b91dcd09b540000ee994fc9799b4d1b54d` |
| 服务 JAR | `292e38490c907831a0cfde59db383418da34b32d0d102a52ca6ce98e190285f3` |
| CarLife APK | `9d0b7eee4b1a27eda01fb16051cdfe036cb6a5a73bad9294cade1bb725aab82f` |

```sh
python tools/build_carwith_module.py
```

输出位于 `dist/`：完整模块 ZIP、包含原始组件的源码 ZIP、SHA-256 校验文件及构建校验结果。
构建不会下载文件或操作手机。只重新打包源码及原始组件时，无需 EROFS 工具：

```sh
python tools/build_carwith_module.py --source-only
```

安装包包含原始 APK、JAR、CarLife 原生文件和对应的 EROFS 镜像。安装时核对文件哈希。
Magisk 使用模块的 `system/` 目录，APatch 使用镜像挂载 `/product/app/` 和 `/system_ext/framework/`。两者都在安装后首次重启时自动部署。

## 测试

Shell 测试需要 Bash、Python、unzip 和 sha256sum。可选的 `REAL_CORE` 指向包含
下列四个欧版原始框架文件的目录。缺少原始框架时，测试模拟框架文件哈希：

```text
system/system_a/system/framework/framework.jar
system/system_a/system/framework/services.jar
system_ext/system_ext_a/framework/miui-framework.jar
system_ext/system_ext_a/framework/miui-services.jar
```

构建完成后，在 Linux 下执行，每次使用新的测试目录：

```sh
tests=$(mktemp -d)
id=carwith_mondrian_eea
sh tools/test_carwith_install.sh /absolute/path/to/module.zip "$tests/install"
bash tools/test_carwith_backend.sh "$PWD" "$tests/backend" "$tests/install/APatch/adb/modules/$id"
PYTHON_EXE=python3 bash tools/test_carwith_module.sh "$PWD" "$tests/module" "$tests/install/Magisk/adb/modules/$id"
STATUS_FIXTURE="$tests/module/running-status.json" node tools/test_carwith_webui.cjs
```

页面测试另需 Node.js 18+、Playwright 和对应 Chromium；
可用 `PLAYWRIGHT_PATH` 指定 Playwright 包路径，或用 `CHROMIUM_EXE` 指定浏览器。
测试模拟 Android 服务和系统挂载，覆盖两个管理器的首次安装、旧版升级、损坏包拒绝、
挂载回滚、系统应用识别和权限检查。页面截图和结果保存在 `dist/webui-tests/`。

GitHub 仓库使用源码包内容；完整安装 ZIP 作为 Release 附件。
