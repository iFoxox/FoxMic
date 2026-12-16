# 狐麦蓝牙授权后卡片停留在「状态确认中」

## 现场与复现

FoxMic 1.0.0 构建 4 上，小米遥控器与 Lightning A2540 同时连接。用户截图中苹果卡片持续转圈，图下却提示可以说话。10:24:26 的狐麦日志显示音频助手已连接，蓝牙通道仍在申请授权。系统日志显示预授权调用返回成功后蓝牙服务认证失败。七次语音请求均因音频不可用被拦截，10:25:56 等待超时。没有观察到要求描述文件的事件。

在同一台 Mac 上创建两份独立临时 AuthorizationRef，不允许弹窗，针对已有规则调用 AuthorizationCopyRights。带 `.extendRights, .preAuthorize` 返回 0 和一项结果，单用 `.extendRights` 返回 -60007（需要用户交互）且没有授权项。旧逻辑直接将预授权成功当作可提交的权限。这个实验确认了误判风险，无法证明系统服务拒绝的唯一原因。界面另有两个问题，卡片将申请阶段归到未知，图下说明只判断全局录音状态。

## 修改和验证边界

GUI 直接申请实际权限并检查唯一返回项的名称，保留原有管理员、禁止共享和零超时规则。用户授权与蓝牙确认分别限时 90 秒、15 秒。提交后等服务明确确认或收到格式有效的实时数据，重复要求授权时终止本轮。助手握手、蓝牙确认和语音输出分别判断。卡片和语音说明共用状态，取消、拒绝、超时允许手动重试。

- 使用 `SKIP_SWIFT_PACKAGE_BUILD=1 scripts/test.sh` 检查授权参数、输入格式、状态文案及原有基线。独立内存回放覆盖重复请求、提前到包、旧响应、无效数据、拒绝、恢复、撤销和描述文件提示。未传递真实授权凭据。
- 使用 `SAYALL_PRIVATE_PLATFORM_MODE=public CONFIGURATION=debug scripts/build-app.sh` 和 `scripts/verify-app.sh dist/FoxMic.app` 检查构建及资源。在 1067 × 732 内容区离屏核对双设备的授权、等待确认、确认超时和就绪画面。模拟状态无法验证硬件。
- `swift test --disable-keychain --filter AppleRemotePacketLoggerLifecycleTests` 所需的 Testing 模块在本机命令行工具中不可用。系统弹窗、真实蓝牙服务确认、A2540 首尾音、连续会话、断连恢复与上屏仍按[测试手册](../Testing/LocalRemoteFeatures.md)验收。
