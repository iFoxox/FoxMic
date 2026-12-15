# FoxMic 添加设备后无法返回原页面

## 复现与定位

在完成过引导的安装上，打开「连接」并点击「连接新的设备」。欢迎页只显示「开始设置」和使用说明。关闭后重新打开仍在引导中。现场偏好记录有历史 completed 事件，但当前 completedVersion 为 0，step 为 welcome。

两个入口都调用 AppSettings.restartOnboarding，重置步骤和完成版本，未保存来源。RemoteMicRootView 根据完成版本切换界面。欢迎页没有前一步，原有 goBack 也只能在引导内移动。问题在导航和持久化，不需要连接新硬件即可复现。

## 修复

仅在已完成的用户主动重跑时保存入口和引导会修改的配置。取消时撤销临时试用，恢复选择和完成版本，通过 SettingsNavigationStore 回到入口页，记录 reason=cancel_restart。旧版无快照时仅在版本 1、有明确重置记录及历史完成事件时恢复到连接页，保留仍可读取的配置。旧版已清除的信息无法从完成事件重建。

首次运行没有这个出口。取消不生成新的完成事件，也不撤销系统权限或删除已经配对的设备。正常完成后清除返回信息。

## 验证

- 使用 scripts/build-app.sh 构建，运行 scripts/verify-localizations.sh Resources/*.lproj 和 git diff --check。
- 使用 swiftc 与 Swift Testing 运行 OnboardingVoicePairingPlanTests 及相关回归测试，覆盖首次运行、重启、语音试用提交后的回滚、设备选择、旧版恢复、正常完成。另运行 OnboardingFlowTests 中的九项持久化和导航测试。
- 生产截图入口 REMOTE_MIC_ONBOARDING_SCREENSHOT_ORIGIN 分别使用 connection、settings、未指定三个场景，检查九步、中英文、浅色和深色的页头。手动检查见 Testing/FirstRunOnboarding.md。
- 本机安装版实测旧版欢迎页「返回连接」、选择设备页「上一步」和 Esc、从设置页重跑后「返回设置」均回到预期页面。退出后设备档案、所选设备、按键映射、Fn 模式、音频设备与更新前一致，快照已清理。界面显示小米蓝牙遥控器 2 Pro 已连接。
- 本次变更的验收范围为取消和返回。离屏截图与单元测试不能证明遥控器配对、真实音频传输及第三方输入工具文字写入。
