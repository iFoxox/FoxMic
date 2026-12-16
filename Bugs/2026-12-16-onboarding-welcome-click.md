# 欢迎页的「开始设置」无法点击

## 现象与证据

FoxMic 1.0.0 构建 1 从「连接新的设备」进入欢迎页，鼠标连续点击「开始设置」仍停留在原页。运行日志记录了 `entered=welcome`，之后没有 `kind=passed step=welcome` 或进入控制设备页的事件。欢迎页的继续条件恒为真，无需权限或设备连接。

## 根因与修复

右栏山景图为 1100 × 320，按高度填满后实际宽度超过右栏。裁切和蒙版限制了绘制范围，越界部分仍会参与 SwiftUI 的鼠标命中测试。使用相同山景和布局的离屏窗口分别点击按钮左、中、右三个位置，原样均未触发。移除山景或关闭它的命中测试时，三处均可触发。

只对欢迎页山景使用 `.allowsHitTesting(false)`。保留原生按钮和其他页面的交互，沿用按钮通过、步骤进入和返回的日志。有效路径为鼠标按下和松开 → `continueFlow` → 记录欢迎页通过 → 更新当前步骤 → 显示控制设备页。流程不涉及异步等待、超时或硬件。

## 验证

见[测试步骤](../Testing/FirstRunOnboarding.md#foxmic-欢迎页鼠标点击2026-12-16)。原有探针直接调用闭包，新增回归测试将鼠标事件发给承载生产视图的窗口。

- 修复前的生产视图测试停在 `.welcome`。修复后同一用例进入 `.remoteAvailability`。连同右栏布局、步骤顺序、能力门禁、启动续接和原配置保留共 10 项定向测试通过。
- `SAYALL_PRIVATE_PLATFORM_MODE=public swift build --disable-keychain` 通过。本机 Command Line Tools 运行手册中的 `swift test` 命令时找不到 Testing 模块，因此用 `xcrun swiftc` 显式链接工具链的 Testing.framework、生产目标的调试对象、OnboardingFlowTests.swift 和 TestUserDefaults.swift，再运行 Swift Testing 的定向用例。未运行全量测试。
- 本次仅验证欢迎页与设备选择页之间的导航，不验证配对、权限、语音采集或第三方文字输入。
