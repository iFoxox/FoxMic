# 狐麦与 PacketLogger 的蓝牙授权规则兼容性

## 对照证据

macOS 26.5，FoxMic 1.0.0 构建 7，A2540。11:06:34 用户授权和应用复核通过，蓝牙服务报认证错误。11:13:06 同机 Apple PacketLogger 26.0.0 修改了同名规则，执行预授权，蓝牙服务复核成功，开始诊断时提示需要描述文件。已停止跟踪并退出工具。没有保存抓包文件。

两次测试之间授权规则和客户端均发生变化。无法单独归因于签名、交接参数或描述文件。缺少描述文件是官方工具在认证后发现的另一项条件。

## 回归与处理

只读检查显示规则保留了原登记身份，允许 root 且超时为 Int32.max。构建 7 在读取规则时就会拒绝。仅在内存中恢复零超时仍被拒绝，再恢复禁止 root 后通过。新增的两个借用测试在旧实现下均失败。

狐麦只借用符合预期的非共享管理员规则，检查登记身份和签名要求、字段类型与策略组合。沿用原来的会话权限范围，仅该分支预授权，再无交互核对唯一权限并复查规则未变。零超时分支仍直接申请。复核失败不交接，只清理自己创建且仍符合原条件的临时规则。描述文件由 Apple 提供，狐麦仅链接下载页。

## 验证

- `SKIP_SWIFT_PACKAGE_BUILD=1 scripts/test.sh` 通过 113 项。对本机现存规则只读检查，可借用，不符合清理条件。记录系统配置清单已有 Bluetooth Logging for macOS。
- `scripts/verify-localizations.sh` 通过。定向 `SAYALL_PRIVATE_PLATFORM_MODE=public swift test --disable-keychain --filter AppleRemotePacketLoggerLifecycleTests` 未能自动找到 Testing。通过 swiftc 显式指定命令行工具自带的 Testing.framework、宏插件和互操作库，链接本轮 debug 模块，单独运行同一份生命周期测试，7 项通过。未运行全量 SwiftPM 测试。
- 本地测试包使用 `SAYALL_PRIVATE_PLATFORM_MODE=public FOXMIC_LOCAL_APP_TARGET=/Applications/FoxMic.app scripts/package-local-test-app.sh`。1.0.0 构建 8 已安装启动，主程序与构建产物一致。`codesign --verify --deep --strict /Applications/FoxMic.app` 与 `scripts/verify-app.sh /Applications/FoxMic.app` 通过。包内无描述文件。重启后保留上次失败所需的手动重试状态。
- 蓝牙确认、取消和断开恢复、首次语音、尾字、连续录音、小米并用及最终文字按[实机清单](../Testing/LocalRemoteFeatures.md)单独验收。
