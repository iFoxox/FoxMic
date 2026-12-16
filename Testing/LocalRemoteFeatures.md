# 本地版遥控器功能与验证

此分支在公开源码上实现常用语、按 App 切换的键位方案和 Siri Remote 语音。数据保存在本机的独立偏好域 `com.ifoxox.FoxMic`。不需要登录，不调用会员服务，不包含移动端或方案市场。现有官方备份和市场文件不能用来迁移这些本地数据。

## 构建

在 macOS 的仓库根目录运行，Apple Silicon 默认生成 `dist/FoxMic.app`。首次构建需要联网获取 Opus。只在本地测试，不要用它替换官方安装包。

```sh
scripts/build-apple-remote-opus.sh
SAYALL_PRIVATE_PLATFORM_MODE=public SAYALL_BUILD_CHANNEL=public CONFIGURATION=debug scripts/build-app.sh
codesign --verify --deep --strict dist/FoxMic.app
```

有完整 Xcode 时可运行以下针对性测试。指定包内库后会额外验证实际 Opus 解码。

```sh
SAYALL_OPUS_LIBRARY="$PWD/dist/FoxMic.app/Contents/Frameworks/libopus.0.dylib" \
swift test --disable-keychain --filter 'LocalRemoteFeaturesTests|ButtonBindingConfigurationTests|AppleSiriRemoteAdapterTests|AppleRemoteAudioTests|SiriRemoteActivationTests|AppleRemotePacketLoggerLifecycleTests'
```

## 设备连接与 3D 预览

1. 打开「设备连接」记下所选设备和输出。依次预览 RC003、RC001、A2540 和 A2854。拖动查看正反面，双击复位，检查两代苹果遥控器的接口视角。关闭预览后核对所选设备和输出未改变。
2. 本机麦克风测试应只在明确操作后启动。点击结束、松开测试空格键、切换页面、切出窗口或超时后，确认采集停止。没有授权时检查提示。不要用本机输入测试代替遥控器实机收音验证。
3. 检查「添加设备」内的返回和 Esc。回到原页后确认原有设备和映射不变。切换浅色和深色，检查按键图、连接状态、统计趋势和回眸搜索。

### 3D 模型参考

下表为长、宽、厚的标称值，单位为毫米。按键位置按正面照片估算。模型用于识别设备，背面细节与材料反光为示意。

| 型号 | 尺寸 | 核对要点 |
| --- | --- | --- |
| [RC003](https://www.mi.com/xiaomi-bluetooth-remote-2-pro) | 138 × 35 × 8.9 | 银色电源和语音键，USB-C，无可拆电池盖 |
| [RC001](https://sobachka.kg/shop/televizory-i-monitory/televizory/pult-upravleniya-xiaomi-bluetooth-remote-2-rc001-ms/) | 146.5 × 37 × 14.3 | 黑色键帽，橙色电源标识，[两节 7 号电池](https://www.eet-china.com/mp/a538721.html) |
| [A2540](https://support.apple.com/en-ie/111919) | 136 × 35 × 9.25 | 四点触控环，右侧 Siri 键，Lightning |
| [A2854](https://support.apple.com/en-sg/111844) | 136 × 35 × 9.25 | 参照[苹果对比图](https://support.apple.com/en-us/103233)核对底部 USB-C |

运行 FoxRemoteModelTests 时可以把环境变量 `FOXMIC_MODEL_PREVIEW_DIR` 指向已有的空目录，导出四款遥控器的对比图及各自的五个视角。

## 常用语

1. 在「按键」开启自定义按键，选择一个按键和手势，进入「常用语」并绑定「打开常用语」。建议使用五向键以外的按键。
2. 打开「常用语」，通过卡片左下角菜单绑定或取消绑定。检查搜索、已绑定筛选、新增、修改、删除、上移和下移。保存后重开，检查文字和分配。预览面板不插入文字。
3. 将光标放在文本编辑的普通输入框里，触发面板后按一次方向键或 OK。应只插入一次，不发送回车，不改变剪贴板。返回键取消。长按后松开不触发原映射。
4. 切换到另一个 App、开启安全输入或撤销辅助功能权限后再次尝试，应拒绝插入。仅支持对 macOS 辅助功能公开可写选区的编辑器，当前选区会被替换。

## 键位方案

1. 在「按键」选择目标遥控器。打开「键位方案」，新建方案并为同一个按键设置不同快捷键。单击、双击、长按及按住行为均需分别验证。
2. 回到「键位方案」，手动选择并检查执行结果。给两个方案分别添加不同的 App，再打开按前台 App 自动切换。切换两个 App 应分别触发对应快捷键，未匹配时执行基础映射。
3. 将同一 App 分配给另一个方案，检查旧规则消失。删除当前方案应回到基础映射。关闭自定义按键后方案不再接管按键。

## Siri Remote 真机清单（待验证）

1. 用蓝牙连接一只 Lightning A2540 或 USB-C A2854，在「设备连接」的「设备与音频详情」开启本地 Siri Remote。按系统提示允许输入监控、辅助功能和蓝牙。确认设备型号正确，多只同时连接应暂停音频。
2. 本地包内置音频辅助进程和 Opus 库。上次授权失败时点「重新连接」。拒绝或超时后应允许重试，不能误报就绪。若提示缺少描述文件，参阅 [Apple 的 Bluetooth for macOS 说明](https://developer.apple.com/feedback-assistant/profiles-and-logs/?name=Bluetooth+Logging+Profile)。诊断可能涉及其他蓝牙流量，测试结束后关闭本地遥控器并移除不再需要的诊断配置。狐麦不会代装系统描述文件或重启蓝牙。
3. 选择已安装的虚拟音频设备，例如 MiRemoteV 2ch，并让目标语音输入工具使用同一设备。本地 App 包不替用户安装驱动或更改系统默认音频设备。
4. 按住 Siri 键说话，核对非零输入电平、首字和尾字。松键应停止；快速再次按下、断开重连后再试，确认会话不串音。未准备好时不得触发空听写。实际收音和上屏结果以这一轮实机测试为准。

### FoxMic 1.0.0 构建 7 蓝牙授权回归（待实机验证）

1. 保留已连接的小米遥控器，唤醒 A2540。打开「设备连接」→「设备与音频详情」，在左栏的 Siri Remote 区域点「重新连接」。卡片应显示「等待系统授权」，图下提示确认系统弹窗，小米卡片保持原状态。若上次授权失败，重新打开狐麦时应等手动重试。
2. 在 macOS 弹窗取消，确认显示已取消且「重新连接」恢复可用。另一次等待超过 90 秒，确认授权超时。关闭过期弹窗后再试，旧会话结果不能让新会话显示就绪。
3. 在保留旧授权记录的 Mac 上确认系统弹窗标题与正文均为狐麦或 FoxMic，中文正文应为「允许狐麦接收 Siri Remote 的蓝牙音频。」。若仍出现旧品牌，记录系统语言和文案，取消操作。管理员确认一次后，狐麦应无弹窗复核本次权限，然后进入「等待蓝牙确认」。系统立即确认时这一步可能一闪而过。若提示「蓝牙权限复核失败」或「蓝牙服务认证失败」，应停止本轮，不再要求反复认证。15 秒无响应时提示蓝牙确认超时。若系统要求诊断描述文件，按上方第 2 步处理。
4. 选择有效输出后，蓝牙服务与音频助手都就绪才可提示按住 Siri 键。关闭输出时须提示检查输出。只用小米录音时，苹果遥控器下方不应显示正在收音。按上方第 4 步完成真机录音和文字检查。任意阶段误报就绪、重复弹窗、不能重试或实际无声都算失败。
5. 只核对狐麦日志中的 `packet_stream` 阶段和失败原因。需要授权时，先出现 `probe=closed`。复核失败为 `authorization_not_retained`，此时不得出现该轮的 `authorization_submitted`。复核通过后应只提交一次，记录 `access_check=passed handoff=fresh_connection`。服务再次要求认证时为 `authorization_rejected`，不自动重发。服务确认后为 `ready`，助手单独的 `helper_status=ready` 不代表可录音。
6. 在弹窗出现时关闭本地 Siri Remote，再取消旧弹窗。重新启用后，本轮状态不得被上次的回复或计时器改变。核对小米遥控器仍能独立收音。见[构建 6 现场记录和构建 7 测试边界](../Bugs/2026-12-16-foxmic-bluetooth-connections.md)。

### FoxMic 1.0.0 授权服务与驱动

- 默认关闭时检查普通设备和按键方案。临时签名包应显示本机授权，无安装按钮。分别测试首次启用、拒绝、取消、超时、重新连接及重启，确认需要用户操作时不会反复弹窗。上次失败后重启只提示重试，不推断原始失败原因。
- 使用同一开发者团队签署 App 与服务后，移入「应用程序」，在详情页点「安装授权服务」。分别检查未批准、系统登录项批准、重新连接和拒绝授权。未获批准时不得显示已启用。确认服务标识为 `com.ifoxox.FoxMic.SiriRemote`，普通用户直接运行服务应退出。App 和服务双向检查签名。其他应用的授权规则应保持原样。
- 服务只准备临时管理员授权规则，不接收音频。授权后、断开、取消或客户端退出时检查临时规则清理，已有规则和期间发生变化的规则必须保留。语音期间不得移除。空闲时取消移除，验证设置不变，再确认移除，核对服务不再注册、开关关闭、已保存按键方案和虚拟麦克风仍在。
- 可选驱动随包构建需要完整 Xcode、同一团队的 Developer ID Application 与 Installer 签名。按架构设置 `RELEASE_VARIANT`、`CODE_SIGN_IDENTITY`、`EXPECTED_DEVELOPER_TEAM_ID` 和 `FOXMIC_INSTALLER_IDENTITY`，执行 `scripts/build-virtual-mic-driver.sh`，再以 `FOXMIC_BUNDLE_DRIVER=1` 执行上方公开版构建。缺少受信任的签名应停止。普通开发包不带驱动。未检测到兼容设备时，含驱动包可通过详情页打开系统安装器。先取消，确认设备列表不变，再安装并刷新，必要时重新启动 Mac。已有 MiRemoteV 2ch 时不得覆盖。
- 分别在 Apple Silicon 和 Intel 设备、中文与英文、浅色和深色、最小窗口和默认窗口核对按钮、返回、切页和滚动。回归小米 RC003 的第一次按下、快速松开和第二次录音。真机按[语音合同](HardwareVoiceAudioContract.md)核对首个 PCM、首字、尾字、强制中断和跨设备切换。安装器或辅助进程启动不代表有真实语音。
- 查看狐麦运行日志中的 `FOXMIC SIRI SERVICE`、`APPLE REMOTE AUDIO`、`SIRI REMOTE AUDIO` 和 `APPLE REMOTE VOICE` 事件。只记录阶段、结果、耗时与计数，不共享原始音频、设备标识或系统诊断内容。见[授权失败记录](../Bugs/2026-12-16-foxmic-siri-authorization.md)。
