#if LOCAL_SIRI_REMOTE
import AppleRemoteHCIProtocol
import AppleRemoteAudioCore
import ServiceManagement
import SwiftUI

enum FoxMicSiriSupport {
    enum State: String { case local, missing, available, outdated, pending, enabled }

    static var daemon: SMAppService { .daemon(plistName: FoxMicHCI.service + ".plist") }
    static var state: State {
        guard FoxMicHCI.requirement(for: FoxMicHCI.app) != nil else {
            guard let pair = FoxMicLocalService.pair else { return .local }
            guard let installed = FoxMicLocalPair.installed() else { return .available }
            return installed == pair ? .enabled : .outdated
        }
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
            && AppleRemoteOpusDecoder.isStaticallyLinked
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
            || model.siriVoiceStatus.isPreparing
    }

    private var serviceKey: String {
        guard FoxMicSiriSupport.audioInstalled else { return "local.siri.missing" }
        if FoxMicLocalService.pair != nil {
            if state == .available { return "local.siri.service.personal" }
            if state == .enabled { return "local.siri.service.installed" }
        }
        return "local.siri.service." + state.rawValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("local.siri.enable", isOn: Binding(
                get: { settings.siriRemoteEnabled },
                set: { model.setSiriRemoteEnabled($0) }
            ))
            .disabled(working || model.activePhysicalVoiceControlSource == .siriRemote)
            if !settings.siriRemoteEnabled || state == .available || state == .enabled ||
                model.siriRemoteAudioStatus == "unavailable:hci_voice_tracing_disabled" {
                Text("local.siri.privacy").foregroundStyle(.secondary)
            }
            if settings.siriRemoteEnabled {
                let key = model.siriVoiceStatus.detailKey
                Text(localization.text(key))
                    .fixedSize(horizontal: false, vertical: true)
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
            Label(localization.text(serviceKey),
                systemImage: "shield.lefthalf.filled")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if failed { Text("local.siri.service.error").foregroundStyle(.orange) }
            HStack {
                if state == .available || state == .outdated {
                    Button("local.siri.install") { changeService(install: true) }
                } else if state == .pending {
                    Button("local.siri.approve") { SMAppService.openSystemSettingsLoginItems() }
                }
                if state == .enabled || state == .pending || state == .outdated {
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
        let wasEnabled = settings.siriRemoteEnabled
        if !install { model.setSiriRemoteEnabled(false) }
        Task { @MainActor in
            defer { working = false }
            do {
                if !install && state == .enabled {
                    guard await AppleRemoteHCIConfigurationClient.confirmRestoredBeforeRemoval() else {
                        failed = true
                        AppLogger.shared.write("FOXMIC SIRI SERVICE action=remove phase=blocked reason=restore_unconfirmed")
                        return
                    }
                }
                if FoxMicLocalService.pair != nil {
                    let result = await FoxMicLocalService.change(install: install)
                    state = FoxMicSiriSupport.state
                    failed = result == .failed
                    if result == .cancelled && !install && wasEnabled { model.setSiriRemoteEnabled(true) }
                    AppLogger.shared.write("FOXMIC SIRI SERVICE action=\(action) phase=finished result=\(result.rawValue)")
                    return
                } else if install {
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
