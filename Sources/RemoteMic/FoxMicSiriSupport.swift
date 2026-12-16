#if LOCAL_SIRI_REMOTE
import AppleRemoteHCIProtocol
import ServiceManagement
import SwiftUI

enum FoxMicSiriSupport {
    enum State: String { case local, missing, available, pending, enabled }

    static var daemon: SMAppService { .daemon(plistName: FoxMicHCI.service + ".plist") }
    static var state: State {
        guard FoxMicHCI.requirement(for: FoxMicHCI.app) != nil else { return .local }
        switch daemon.status {
        case .enabled: return .enabled
        case .requiresApproval: return .pending
        case .notRegistered: return .available
        default: return .missing
        }
    }

    static var audioInstalled: Bool {
        let root = Bundle.main.bundleURL.appendingPathComponent("Contents")
        let files = FileManager.default
        return files.isExecutableFile(atPath: root.appendingPathComponent("Helpers/FoxMicAppleRemoteAudioCapture").path)
            && files.isReadableFile(atPath: root.appendingPathComponent("Frameworks/libopus.0.dylib").path)
    }

    static func message(_ status: String) -> String {
        switch status {
        case "ready", "capturing": return "local.siri.ready"
        case "waiting_for_remote": return "local.siri.waiting"
        case "disabled": return "local.siri.disabled"
        case "starting", "preparing_hci", "ipc_ready": return "local.siri.starting"
        case "authorizing": return "local.siri.authorizing"
        case "unavailable:hci_voice_tracing_disabled": return "local.siri.profile"
        case "unavailable:authorization_service_pending": return "local.siri.service.pending"
        case "unavailable:hci_service_missing": return "local.siri.service.missing"
        case "unavailable:packet_stream_authorization_timed_out": return "local.siri.timeout"
        case "unavailable:multiple_remotes": return "local.siri.multiple"
        case "unavailable:opus_decoder_missing", "unavailable:helper_missing",
             "unavailable:helper_start_failed": return "local.siri.missing"
        case let value where value.contains("authorization_rule_"): return "local.siri.conflict"
        case let value where value.contains("authorization_"): return "local.siri.authorize"
        default: return "local.siri.failed"
        }
    }
}

struct FoxMicSiriPanel: View {
    @EnvironmentObject private var localization: LocalizationStore
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var settings: AppSettings
    @State private var state = FoxMicSiriSupport.state
    @State private var working = false
    @State private var failed = false
    @State private var confirmRemoval = false

    private var busy: Bool {
        working || model.isStreaming || model.activePhysicalVoiceControlSource == .siriRemote
            || model.siriRemoteAudioStatus == "authorizing"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("local.siri.enable", isOn: Binding(
                get: { settings.siriRemoteEnabled },
                set: { model.setSiriRemoteEnabled($0) }
            ))
            .disabled(working || model.activePhysicalVoiceControlSource == .siriRemote)
            if !settings.siriRemoteEnabled || model.siriRemoteAudioStatus == "unavailable:hci_voice_tracing_disabled" {
                Text("local.siri.privacy").foregroundStyle(.secondary)
            }
            if settings.siriRemoteEnabled {
                let key = FoxMicSiriSupport.message(model.siriRemoteAudioStatus)
                Text(localization.text(key))
                    .fixedSize(horizontal: false, vertical: true)
                if key == "local.siri.profile" {
                    Link("local.siri.apple", destination: URL(string:
                        "https://developer.apple.com/feedback-assistant/profiles-and-logs/?name=Bluetooth+Logging+Profile")!)
                }
                if !model.hasCompatibleVoiceOutputDevice {
                    Text("local.siri.output").foregroundStyle(.secondary)
                    if let installer = Bundle.main.url(forResource: "FoxMicVirtualMic", withExtension: "pkg") {
                        Button("local.siri.driver") {
                            let opened = NSWorkspace.shared.open(installer)
                            AppLogger.shared.write("FOXMIC SIRI DRIVER phase=requested installer_opened=\(opened)")
                            failed = !opened
                        }.disabled(busy)
                    }
                }
                Button("local.siri.retry") { model.prepareSiriRemoteFromUserAction() }
                    .disabled(busy || state == .pending)
            }
            Divider()
            Label(localization.text(FoxMicSiriSupport.audioInstalled
                ? "local.siri.service." + state.rawValue : "local.siri.missing"),
                systemImage: "shield.lefthalf.filled")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if failed { Text("local.siri.service.error").foregroundStyle(.orange) }
            HStack {
                if state == .available {
                    Button("local.siri.install") { changeService(install: true) }
                } else if state == .pending {
                    Button("local.siri.approve") { SMAppService.openSystemSettingsLoginItems() }
                }
                if state == .enabled || state == .pending {
                    Button("local.siri.remove") { confirmRemoval = true }
                        .confirmationDialog("local.siri.remove.confirm", isPresented: $confirmRemoval,
                                            titleVisibility: .visible) {
                            Button("local.siri.remove", role: .destructive) { changeService(install: false) }
                        }
                }
                if working { ProgressView().controlSize(.small) }
            }
            .disabled(busy)
        }
        .font(.system(size: 13))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !working else { return }
            state = FoxMicSiriSupport.state
        }
    }

    private func changeService(install: Bool) {
        guard !busy else { return }
        working = true
        failed = false
        let action = install ? "install" : "remove"
        AppLogger.shared.write("FOXMIC SIRI SERVICE action=\(action) phase=requested")
        if !install { model.setSiriRemoteEnabled(false) }
        Task { @MainActor in
            defer { working = false }
            do {
                if install {
                    try FoxMicSiriSupport.daemon.register()
                } else {
                    try await FoxMicSiriSupport.daemon.unregister()
                }
                state = FoxMicSiriSupport.state
                failed = install ? ![.pending, .enabled].contains(state) : state != .available
            } catch {
                state = FoxMicSiriSupport.state
                failed = true
            }
            AppLogger.shared.write("FOXMIC SIRI SERVICE action=\(action) phase=finished " +
                "result=\(failed ? "failed" : state.rawValue)")
        }
    }
}
#endif
