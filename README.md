# FoxMic（狐麦）

<img src="Resources/AppIcon.png" alt="狐麦狐狸图标" width="128">

[English](README.en.md) · [发布记录](https://github.com/iFoxox/FoxMic/releases) · [使用与真机验证](Testing/LocalRemoteFeatures.md)

用蓝牙遥控器在 Mac 上说话、输入常用语和执行快捷键。FoxMic 是基于 [HD838A/remote-mic-app](https://github.com/HD838A/remote-mic-app) 的独立分支。三个本地功能无需登录或购买。

- **常用语**　给遥控器的方向键和确认键分配常用文字，在支持辅助功能写入的输入框中插入。
- **键位方案**　为不同 App 保存多套映射，可手动选择或跟随前台 App 切换。
- **Siri Remote**　已接入第二代 Lightning（A2540）和第三代 USB-C（A2854）的本地语音路径。实机收音待验证。

## 界面预览

以下截图来自 FoxMic 1.0.0，使用示例数据。点击图片可查看原图。

| 设备连接 | 按键映射 |
| :---: | :---: |
| [![小米蓝牙遥控器 2 Pro 的 3D 外观、语音测试和音频设置](Screenshots/foxmic-1.0.0/zh-Hans/connection.png)](Screenshots/foxmic-1.0.0/zh-Hans/connection.png) | [![在遥控器上选择按键，为不同手势设置动作](Screenshots/foxmic-1.0.0/zh-Hans/mapping.png)](Screenshots/foxmic-1.0.0/zh-Hans/mapping.png) |
| **聚焦与翻页** | **常用语** |
| [![为备忘录设置聚焦方式和翻页区域](Screenshots/foxmic-1.0.0/zh-Hans/applications.png)](Screenshots/foxmic-1.0.0/zh-Hans/applications.png) | [![搜索常用语并绑定方向键或确认键](Screenshots/foxmic-1.0.0/zh-Hans/phrases.png)](Screenshots/foxmic-1.0.0/zh-Hans/phrases.png) |

## 设备连接与语音测试

打开「设备连接」即可查看当前遥控器、音量、语音快捷键和键位方案。拖动遥控器旋转，双击复位。「3D 预览」可分别查看小米 RC001、RC003 和苹果 A2540、A2854 的示意模型。RC003 及两款苹果遥控器都可以点「查看接口」放大底部。预览不会发起配对或切换设备。

「开始测试」使用 Mac 选择的音频输入，仅显示本机电平，最多持续 30 秒。要检查遥控器收音，请连接实机并按住遥控器的语音键。更多连接选项在「设备与音频详情」。

## 本机构建

在 Apple Silicon Mac 上使用 macOS 14 或更高版本、Swift 6.2 工具链。首次构建会下载并校验 Opus 源码，静态链接到主程序和音频辅助进程，无需另装解码库。

```sh
SAYALL_PRIVATE_PLATFORM_MODE=public SAYALL_BUILD_CHANNEL=public CONFIGURATION=debug scripts/build-app.sh
codesign --verify --deep --strict dist/FoxMic.app
```

打开 `dist/FoxMic.app`，按引导配对遥控器并配置权限。语音输入需要虚拟音频设备和语音输入工具。可使用已安装的 MiRemoteV 2ch 或 BlackHole 2ch。此构建不会安装驱动。

在「设备连接 → 设备与音频详情」点「安装语音服务」。本地自用版须放在 `/Applications/FoxMic.app`。管理员批准后，服务只接受本次构建，更新后需重新批准。同一开发团队签名的版本仍通过系统后台项目管理。启用 Siri Remote 后点「重新连接」，按提示单独授权蓝牙音频。停用后可在原处移除服务。

语音服务会临时调整实时蓝牙诊断设置，断开后恢复。蓝牙诊断可能涉及其他设备的通信，用完请关闭 Siri Remote。狐麦不捆绑或自动安装描述文件。即使系统授权成功，也需要 macOS 提供实时音频才能收音。详见[测试清单](Testing/LocalRemoteFeatures.md)。

### 连接与配置检查

首次设置向导会按所选控制方式提示所需权限，包括蓝牙、输入监控和辅助功能。系统蓝牙显示已连接不等于狐麦已经连接，请在「设备连接」中确认设备状态。

如果使用[命令行配置助手](Resources/zh-Hans.lproj/OnboardingAIAssistantPrompt.txt)，先在狐麦中连接设备，完全退出后再使用 `--agent-configure --auto --json`。遇到 `not_found / connected_remote` 时请回到应用内确认连接，不要检查蓝牙地址、HCI、系统权限数据库或系统服务。

## 更新与数据

应用启动后及运行期间每天检查本仓库的 GitHub Releases，也可以手动检查。新版本需要自行下载和安装。应用标识为 `com.ifoxox.FoxMic`，使用独立的设置和数据目录。原项目的会员账号、移动客户端和方案市场不属于此分支。

## 来源与许可

代码沿用 [GPL-3.0-only](LICENSE.md)。上游版权归原作者及贡献者所有，详见[版权说明](COPYRIGHT.md)和[第三方声明](THIRD_PARTY_NOTICES.md)。FoxMic 使用独立设计的狐狸图标。[上游图标许可](LOGO-LICENSE.md)保留供查阅。

[开发者文档](DOCUMENTATION.md)
