# 狐麦 Siri Remote 授权被误拒

2026-12-16，FoxMic 1.0.0（构建 3）识别到 A2540，采集进程握手完成。第一次授权约 30 秒后超时，重试时报告 `packet_stream_authorization_rule_too_weak`。没有证据表明首次超时由同一原因导致。

在同一台 Mac 上通过 AuthorizationRightGet 只读检查，授权归属为狐麦，要求管理员身份验证、禁止共享、超时为零。旧逻辑要求完全没有 `session-owner` 字段，macOS 返回显式布尔假，因此重试在向用户申请权限前被误拒。新逻辑仅接受字段缺省或显式布尔假，拒绝真值、伪布尔值和外部所有者。授权超时调整到 90 秒。既有规则不会因服务移除而删除。

可用 `SKIP_SWIFT_PACKAGE_BUILD=1 scripts/test.sh` 重放授权与清理用例。两种架构分别设置 `RELEASE_VARIANT=apple-silicon` 和 `RELEASE_VARIANT=intel`，按[本地版手册](../Testing/LocalRemoteFeatures.md)构建，再执行 `scripts/verify-app.sh`。实际规则只读匹配、辅助进程握手、Opus 短帧解码和分片重组已经核对。管理员授权、签名服务安装和卸载、真实收音与最终文字仍需实机验收。
