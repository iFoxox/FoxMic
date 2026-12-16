# 狐麦 1.0.0 本地自用版 Opus 解码失败

## 现场证据

构建 10 的 A2540 已连接，系统已移除诊断描述文件。12:11:39 实时蓝牙配置成功，系统授权返回 `packet_stream phase=ready`。12:11:51 按下语音键，系统签名检查拒绝临时签名的 libopus 动态库，客户端报告 `unavailable:opus_decoder_missing`。12:11:54 松键，音频样本数为零。12:12 的第二次连接后再次出现相同错误。包内文件存在，主程序和库架构均为 arm64。

## 改动

公开本地打包从校验过 SHA-256 的 Opus 1.6.1 源码构建目标架构的静态库。主程序和音频辅助进程直接调用解码函数，不再按环境变量或文件路径加载 Opus。保留运行时加固、服务身份校验和独立的系统蓝牙授权。其他集成构建继续使用原有依赖。构建前后分别检查解码符号与动态依赖，随包提供 Opus 版权声明。

## 验证

- 先设置 `export FOXMIC_STATIC_OPUS_ROOT="$(scripts/build-apple-remote-opus.sh --static)"`，再运行 `SAYALL_PRIVATE_PLATFORM_MODE=public swift build --disable-keychain`。使用相同音频模块及临时签名的加固测试进程，传入无效动态库路径，以 16 kHz 单声道合成音调连续编解码 3 轮共 15 帧，得到 4800 个采样点，各帧均有非零信号。
- `SKIP_SWIFT_PACKAGE_BUILD=1 scripts/test.sh` 通过 142 项自检。使用 Command Line Tools 的 Testing 框架直接编译运行 4 组 28 项定向测试，含实际 Opus 帧、连续解码、丢帧补偿、无效采样率、传输解析、会话与恢复。未运行完整 SwiftPM 测试套件。
- Apple Silicon 本地安装构建 11，`scripts/verify-app.sh` 与签名检查通过。用 `nm -U` 检查主程序和音频辅助进程都定义了 Opus 解码符号，`otool -L` 均未列出 Opus 动态依赖。升级时旧服务报告恢复成功。重新批准后，新服务的两个代码哈希与本次安装一致，12:17:55 完成恢复自检，12:18:07 获得蓝牙音频授权并返回可收音。
- 无描述文件环境下，12:18:21 和 12:18:25 两次 Apple Remote 蓝牙会话分别解码 56、85 个 Opus 包。收到、安排输出、完成播放的采样点计数分别一致，为 17920 和 27200。输出为 MiRemoteV 2ch，两次均正常松键，入队失败、中断和残留采样点均为零。未读取录音或输入内容。[实机检查](../Testing/LocalRemoteFeatures.md)仍需确认目标语音工具的首字、尾字与文字上屏，未覆盖长录音和全机型回归。
