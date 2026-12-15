import AppKit
import Combine
import SayAllMacRemoteCore

enum VoiceSessionWarningLevel: String, Equatable {
    case none
    case warning
    case critical

    static func resolve(elapsed: TimeInterval, model: XiaomiRemoteModel) -> Self {
        guard model == .rc001 || model == .rc003 else { return .none }
        if elapsed >= 57 { return .critical }
        if elapsed >= 53 { return .warning }
        return .none
    }
}

/// Presentation only: a connection is not proof that audio or input permissions are ready.
enum StatusItemPresentation: String, Equatable {
    case disconnected
    case connected
    case streaming
    case streamingWarning = "streaming_warning"
    case streamingCritical = "streaming_critical"

    var descriptionKey: String {
        switch self {
        case .streamingWarning, .streamingCritical:
            return "status_item.state.streaming"
        default:
            return "status_item.state.\(rawValue)"
        }
    }

    static func resolve(
        physicalConnected: Bool,
        phoneConnected: Bool,
        watchConnected: Bool,
        webState: WebRemoteSessionState,
        isStreaming: Bool,
        voiceWarningLevel: VoiceSessionWarningLevel = .none
    ) -> Self {
        if isStreaming {
            switch voiceWarningLevel {
            case .none: return .streaming
            case .warning: return .streamingWarning
            case .critical: return .streamingCritical
            }
        }
        if physicalConnected || phoneConnected || watchConnected { return .connected }
        if case .connected = webState { return .connected }
        return .disconnected
    }

    static func publisher(
        physicalConnected: AnyPublisher<Bool, Never>,
        phoneConnected: AnyPublisher<Bool, Never>,
        watchConnected: AnyPublisher<Bool, Never>,
        webState: AnyPublisher<WebRemoteSessionState, Never>,
        isStreaming: AnyPublisher<Bool, Never>,
        voiceWarningLevel: AnyPublisher<VoiceSessionWarningLevel, Never>? = nil
    ) -> AnyPublisher<Self, Never> {
        let warning = voiceWarningLevel ?? Just(VoiceSessionWarningLevel.none).eraseToAnyPublisher()
        return Publishers.CombineLatest4(
            physicalConnected, phoneConnected, watchConnected, webState
        )
        .combineLatest(isStreaming, warning)
        .map { connections, streaming, warningLevel in
            resolve(
                physicalConnected: connections.0,
                phoneConnected: connections.1,
                watchConnected: connections.2,
                webState: connections.3,
                isStreaming: streaming,
                voiceWarningLevel: warningLevel
            )
        }
        .removeDuplicates()
        .eraseToAnyPublisher()
    }

    /// macOS 27 leaves status item tooltips on screen after the pointer leaves.
    /// Do not install a visible tooltip on affected systems; keep the accessibility label.
    static func supportsHoverTooltip(
        on version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> Bool {
        version.majorVersion < 27
    }

    @MainActor
    func apply(
        to button: NSStatusBarButton,
        description: String,
        showsHoverTooltip: Bool = StatusItemPresentation.supportsHoverTooltip()
    ) {
        let isStreaming = self == .streaming || self == .streamingWarning || self == .streamingCritical
        let templateImage = isStreaming
            ? NSImage(systemSymbolName: "waveform", accessibilityDescription: description)
            : Self.foxTemplate()
        let image: NSImage?
        switch self {
        case .streamingWarning:
            image = Self.coloredImage(templateImage, color: .systemYellow)
        case .streamingCritical:
            image = Self.coloredImage(templateImage, color: .systemRed)
        default:
            image = templateImage
            image?.isTemplate = true
        }
        image?.size = NSSize(width: 18, height: 18)
        image?.accessibilityDescription = description
        button.image = image
        button.title = image == nil ? description : ""
        button.contentTintColor = nil
        button.appearsDisabled = self == .disconnected
        button.toolTip = showsHoverTooltip ? description : nil
        button.setAccessibilityLabel(description)
    }

    // A monochrome silhouette stays legible at menu bar size in either appearance.
    private static func foxTemplate() -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let face = NSBezierPath()
            face.move(to: NSPoint(x: 1.5, y: 1))
            for point in [(6.5, 4.5), (11.5, 4.5), (16.5, 1.0), (16.0, 7.5),
                          (18.0, 10.5), (14.0, 12.5), (10.0, 16.5), (8.0, 16.5),
                          (4.0, 12.5), (0.0, 10.5), (2.0, 7.5)] {
                face.line(to: NSPoint(x: point.0, y: point.1))
            }
            face.close()
            face.windingRule = .evenOdd
            for x: CGFloat in [4, 11] {
                face.appendOval(in: NSRect(x: x, y: 8, width: 3, height: 2.5))
            }
            face.appendOval(in: NSRect(x: 7.5, y: 12, width: 3, height: 2))
            NSColor.black.setFill()
            face.fill()
            return true
        }
    }

    private static func coloredImage(_ source: NSImage?, color: NSColor) -> NSImage? {
        guard let source else { return nil }
        let image = NSImage(size: source.size)
        image.lockFocus()
        defer { image.unlockFocus() }
        let rect = NSRect(origin: .zero, size: source.size)
        source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        rect.fill(using: .sourceIn)
        image.isTemplate = false
        return image
    }
}

@MainActor
enum StatusMenuBatterySection {
    static let itemIdentifier = NSUserInterfaceItemIdentifier("remoteBattery")

    static func update(
        in menu: NSMenu, before anchor: NSMenuItem,
        profiles: [RemoteDeviceProfile], connectedIDs: Set<UUID>,
        levels: [UUID: Int], powerStates: [UUID: RemotePowerState],
        localization: LocalizationStore
    ) {
        guard anchor.menu === menu else { return }
        let connected = profiles.filter { connectedIDs.contains($0.id) }
        let titles = connected.compactMap { profile -> String? in
            let level = levels[profile.id]
            let power = powerStates[profile.id]
            guard RemoteBatteryPresentationPolicy.shouldShowBattery(
                model: profile.model, level: level, powerState: power
            ) else { return nil }

            let value: String
            if let level {
                value = "\(level)%"
            } else if power == .charging {
                value = localization.text("remote.device.power.charging")
            } else if power == .externalPower {
                value = localization.text("remote.device.power.external")
            } else {
                value = localization.text("common.value.unknown")
            }
            if connected.count == 1 {
                return LocalizedMessage("menu.remote_battery", arguments: [value]).text(using: localization)
            }
            let name = RemoteDeviceNamePolicy.displayName(
                for: profile, among: profiles, defaultName: localization.text(profile.model.localizationKey)
            )
            return LocalizedMessage("menu.named_remote_battery", arguments: [name, value]).text(using: localization)
        }

        let items = menu.items.filter { $0.identifier == itemIdentifier }
        guard items.map(\.title) != titles else { return }
        items.forEach(menu.removeItem)
        let index = menu.index(of: anchor)
        for (offset, title) in titles.enumerated() {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.identifier = itemIdentifier
            item.isEnabled = false
            menu.insertItem(item, at: index + offset)
        }
    }
}
