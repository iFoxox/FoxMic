#if LOCAL_SIRI_REMOTE
import AppleRemoteHCIProtocol
import Foundation

enum FoxMicLocalService {
    static let pair: FoxMicLocalPair? = {
        guard Bundle.main.bundlePath == FoxMicLocalPair.appPath,
              Bundle.main.object(forInfoDictionaryKey: "FoxMicLocalService") as? Bool == true,
              let pair = FoxMicLocalPair.bundled(),
              FoxMicLocalPair.runningCodeMatches(pair.clientRequirement) else { return nil }
        return pair
    }()

    enum Result: String { case verified, removed, cancelled, failed }

    @MainActor
    static func change(install: Bool) async -> Result {
        guard let pair, pair == FoxMicLocalPair.bundled() else { return .failed }
        let command = pair.maintenanceCommand(install: install)
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let chinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        let prompt = install
            ? (chinese ? "允许狐麦为本次构建安装本机 Siri Remote 语音服务。" : "Install the local Siri Remote service for this FoxMic build.")
            : (chinese ? "允许狐麦移除本机 Siri Remote 语音服务。" : "Remove the local FoxMic Siri Remote service.")
        let source = "do shell script \"\(command)\" with prompt \"\(prompt)\" with administrator privileges"
        guard let script = NSAppleScript(source: source) else { return .failed }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error {
            return error[NSAppleScript.errorNumber] as? Int == -128 ? .cancelled : .failed
        }
        if !install { return FoxMicLocalPair.installed() == nil ? .removed : .failed }
        guard FoxMicLocalPair.installed() == pair else { return .failed }
        // Test both XPC requirements and recovery, without activating Bluetooth.
        let ok = await AppleRemoteHCIConfigurationClient.confirmRestoredBeforeRemoval()
        AppLogger.shared.write("FOXMIC SIRI SERVICE phase=verify restored=\(ok)")
        return ok ? .verified : .failed
    }
}
#endif
