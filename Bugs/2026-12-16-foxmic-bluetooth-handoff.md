# 狐麦系统授权成功后蓝牙服务再次要求认证

## 现场

FoxMic 1.0.0 构建 5，Lightning A2540。10:40:50 和 10:41:58 两次点击确认，系统授权服务均记录管理员验证成功。狐麦提交授权后分别约 33 ms、28 ms 收到再次认证请求，蓝牙服务记录认证错误。均未进入音频就绪。授权前旧凭据过期的日志不能证明新授权失败的具体原因。

只读查询发现现有授权记录属于狐麦，默认提示仍是旧品牌。旧版创建新规则时提供正确说明，但复用规则时没有为本次请求传提示文本。

## 分析与候选修复

旧版只检查首次申请结果。根据 Apple 公开的 [authd 权限判定逻辑](https://github.com/apple-oss-distributions/Security/blob/db15acbe6a7f257a859ad9a3bb86097bfe0679d9/OSX/authd/engine.m#L341-L361)，普通用户凭据要检查时效，当前规则的时效为零。首次通过无法保证第二次检验可用。服务未返回具体错误码，尚不能排除其他原因。

构建 6 将注册与收音授权分开。收音会话使用 [Apple 源码中的最小权限选项](https://github.com/apple-oss-distributions/Security/blob/db15acbe6a7f257a859ad9a3bb86097bfe0679d9/OSX/libsecurity_authorization/lib/AuthorizationPriv.h)，只申请本次蓝牙音频权限。该选项未在公开 SDK 声明，系统版本差异仍需验证。交互成功后，用同一会话无交互、不扩权地复核准确的权限名称。未通过时停止，不能退回普通凭据或放宽规则。蓝牙确认、失败、取消或超时后释放授权。每次请求通过 [kAuthorizationEnvironmentPrompt](https://developer.apple.com/documentation/security/kauthorizationenvironmentprompt) 指定狐麦文案，保留系统里既有的规则和默认值。

## 验证

- `SKIP_SWIFT_PACKAGE_BUILD=1 scripts/test.sh` 检查中英文提示字节、申请后复核、取消和两类失败。模拟初次成功并以未获授权的真实临时会话执行复核，普通模式和最小权限模式都返回 -60005，均未提交。独立内存回放检查重复请求、旧响应、恢复、撤销及描述文件提示。
- `SAYALL_PRIVATE_PLATFORM_MODE=public CONFIGURATION=debug scripts/build-app.sh`、`scripts/verify-app.sh dist/FoxMic.app` 与两种失败状态的 1067 × 732 离屏检查通过。定向 `swift test --disable-keychain --filter AppleRemotePacketLoggerLifecycleTests` 因本机缺少 Testing 模块无法运行。
- [真机清单](../Testing/LocalRemoteFeatures.md)中的系统弹窗正文、本人确认后的复核、蓝牙服务接受、A2540 实际收音与目标工具上屏仍待验证。
