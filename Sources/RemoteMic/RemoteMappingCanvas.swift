import AppKit
import SwiftUI

enum RemoteMappingSide: Equatable {
    case left
    case right
}

/// 画布按键卡的共享视觉规格。
///
/// 三种遥控器的画布由三份代码绘制：宿主的小米画布、私有包的 Siri 与 Chromecast 画布。
/// 按住胶囊以前各自写死样式——2026-10-31 只把宿主侧改成与三个动作格子一致的灰底，
/// 另外两处仍是浅橙底，于是同一页面切到不同遥控器，「按住」长得不一样。
/// 规格集中在这里，私有画布必须按 `Testing/HardwareCompatibilityContract.md`
/// 的「按键设置页共享合同」给出同样的数值，不得各自另写一套。
enum RemoteMappingCardChrome {
    enum HoldChip {
        static let fontSize: CGFloat = 12
        static let fontWeight = Font.Weight.semibold
        static let horizontalPadding: CGFloat = 6
        static let verticalPadding: CGFloat = 2
        static let cornerRadius: CGFloat = 5
        /// 与单击/双击/长按三个动作格子同底：中性灰，不用强调色。
        static let background = AnyShapeStyle(.quaternary)
    }
}

struct RemoteMappingPlacement: Identifiable {
    let button: RemoteButton
    let side: RemoteMappingSide
    let anchor: UnitPoint
    let targetY: CGFloat

    var id: RemoteButton { button }
}

enum RemoteMappingLayout {
    static let canvasHeight: CGFloat = 570
    static let remoteSize = CGSize(width: 251, height: 510)
    static let arrowCardGap: CGFloat = 7

    static let buttonPlacements: [RemoteMappingPlacement] = [
        RemoteMappingPlacement(button: .power, side: .left, anchor: UnitPoint(x: 0.386, y: 0.099), targetY: 0.08),
        RemoteMappingPlacement(button: .up, side: .left, anchor: UnitPoint(x: 0.502, y: 0.179), targetY: 0.23),
        RemoteMappingPlacement(button: .left, side: .left, anchor: UnitPoint(x: 0.362, y: 0.246), targetY: 0.38),
        RemoteMappingPlacement(button: .back, side: .left, anchor: UnitPoint(x: 0.406, y: 0.389), targetY: 0.53),
        RemoteMappingPlacement(button: .home, side: .left, anchor: UnitPoint(x: 0.406, y: 0.479), targetY: 0.68),
        RemoteMappingPlacement(button: .menu, side: .left, anchor: UnitPoint(x: 0.406, y: 0.569), targetY: 0.83),
        RemoteMappingPlacement(button: .right, side: .right, anchor: UnitPoint(x: 0.638, y: 0.246), targetY: 0.215),
        RemoteMappingPlacement(button: .ok, side: .right, anchor: UnitPoint(x: 0.502, y: 0.246), targetY: 0.36),
        RemoteMappingPlacement(button: .down, side: .right, anchor: UnitPoint(x: 0.502, y: 0.317), targetY: 0.505),
        RemoteMappingPlacement(button: .volumeUp, side: .right, anchor: UnitPoint(x: 0.604, y: 0.390), targetY: 0.65),
        RemoteMappingPlacement(button: .volumeDown, side: .right, anchor: UnitPoint(x: 0.604, y: 0.480), targetY: 0.795),
        RemoteMappingPlacement(button: .tv, side: .right, anchor: UnitPoint(x: 0.604, y: 0.569), targetY: 0.94),
    ]

    static let voiceAnchor = UnitPoint(x: 0.630, y: 0.099)
    static let siriVoiceAnchor = UnitPoint(x: 0.786, y: 0.35)
    static let siriPlacements: [RemoteMappingPlacement] = [
        .init(button: .up, side: .left, anchor: .init(x: 0.50, y: 0.13), targetY: 0.08),
        .init(button: .left, side: .left, anchor: .init(x: 0.30, y: 0.23), targetY: 0.23),
        .init(button: .down, side: .left, anchor: .init(x: 0.50, y: 0.33), targetY: 0.38),
        .init(button: .back, side: .left, anchor: .init(x: 0.37, y: 0.44), targetY: 0.53),
        .init(button: .playPause, side: .left, anchor: .init(x: 0.37, y: 0.56), targetY: 0.68),
        .init(button: .mute, side: .left, anchor: .init(x: 0.37, y: 0.68), targetY: 0.83),
        .init(button: .power, side: .right, anchor: .init(x: 0.67, y: 0.055), targetY: 0.215),
        .init(button: .right, side: .right, anchor: .init(x: 0.70, y: 0.23), targetY: 0.36),
        .init(button: .ok, side: .right, anchor: .init(x: 0.50, y: 0.23), targetY: 0.505),
        .init(button: .tv, side: .right, anchor: .init(x: 0.63, y: 0.44), targetY: 0.65),
        .init(button: .volumeUp, side: .right, anchor: .init(x: 0.63, y: 0.56), targetY: 0.795),
        .init(button: .volumeDown, side: .right, anchor: .init(x: 0.63, y: 0.68), targetY: 0.94),
    ]
    static let voiceTargetY: CGFloat = 0.07

    static func remotePoint(for anchor: UnitPoint, canvasWidth: CGFloat) -> CGPoint {
        let remoteOrigin = CGPoint(
            x: canvasWidth / 2 - remoteSize.width / 2,
            y: (canvasHeight - remoteSize.height) / 2
        )
        return CGPoint(
            x: remoteOrigin.x + remoteSize.width * anchor.x,
            y: remoteOrigin.y + remoteSize.height * anchor.y
        )
    }

    static func cardEdgePoint(
        side: RemoteMappingSide,
        targetY: CGFloat,
        canvasWidth: CGFloat,
        cardWidth: CGFloat
    ) -> CGPoint {
        CGPoint(
            x: side == .left ? cardWidth : canvasWidth - cardWidth,
            y: canvasHeight * targetY
        )
    }

    static func cardWidth(for canvasWidth: CGFloat) -> CGFloat {
        min(300, max(270, (canvasWidth - 260) / 2))
    }

    static func connectionControlPoints(
        start: CGPoint,
        end: CGPoint,
        side: RemoteMappingSide
    ) -> (start: CGPoint, end: CGPoint) {
        let direction: CGFloat = side == .left ? -1 : 1
        let distance = min(70, max(34, abs(end.x - start.x) * 0.58))
        let endpointDistance = min(42, max(24, distance * 0.6))
        return (
            CGPoint(x: start.x + direction * distance, y: start.y),
            CGPoint(x: end.x - direction * endpointDistance, y: end.y)
        )
    }

    static func arrowTip(cardEdge: CGPoint, side: RemoteMappingSide) -> CGPoint {
        let direction: CGFloat = side == .left ? -1 : 1
        return CGPoint(
            x: cardEdge.x - direction * arrowCardGap,
            y: cardEdge.y
        )
    }
}

/// 卡片动作的来源。只有继承项在窄卡片上加链接图标；显式动作的来源
/// 在编辑区和悬停帮助里完整呈现，避免图标占用动作名宽度。
enum RemoteMappingActionSource {
    case base
    case inherited
    case explicit
    case unavailable
}

struct RemoteMappingCanvas: View {
    @EnvironmentObject private var localization: LocalizationStore

    @Binding var selectedButton: RemoteButton
    let activeButtons: Set<RemoteButton>
    let voiceActive: Bool
    /// 画布真机图跟随所选型号；目录里没有的型号仍回退 RC003 旧图。
    var remoteModel: XiaomiRemoteModel? = nil
    let actionSummary: (RemoteButton, ButtonTrigger) -> String
    let holdSummary: (RemoteButton) -> String
    /// 悬停时显示的完整形态（例如 `⌘ Command + ⇧ Shift + H`）；卡片正文用 `actionSummary`。
    var actionDetail: ((RemoteButton, ButtonTrigger) -> String)? = nil
    /// 方案编辑时的动作来源；继承项在窄卡片上用链接图标标记。
    var actionSource: ((RemoteButton, ButtonTrigger) -> RemoteMappingActionSource)? = nil
    /// 已配置动作的文字使用系统主题色；未配置的“无动作”保持次要文字色。
    var actionConfigured: ((RemoteButton, ButtonTrigger) -> Bool)? = nil
    let onEdit: (RemoteButton, ButtonTrigger) -> Void
    let onEditHold: (RemoteButton) -> Void
    var onVoiceSettings: () -> Void = {}
    /// 方案作用域只覆盖 10 个普通按键；不在范围内的按键置灰且不可点。
    var reservedButtons: Set<RemoteButton> = []
    private var placements: [RemoteMappingPlacement] {
        remoteModel?.isAppleSiriRemote == true
            ? RemoteMappingLayout.siriPlacements : RemoteMappingLayout.buttonPlacements
    }

    @State private var trigger: ButtonTrigger? = .singleClick
    @State private var hover: RemoteButton?
    @State private var voiceHover = false

    private func edit(_ button: RemoteButton) {
        guard !reservedButtons.contains(button) else { return }
        selectedButton = button
        if let trigger { onEdit(button, trigger) } else { onEditHold(button) }
    }

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                Canvas { context, size in
                    for x in stride(from: 7.0, to: size.width, by: 14) {
                        for y in stride(from: 7.0, to: size.height, by: 14) {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)),
                                         with: .color(.secondary.opacity(0.22)))
                        }
                    }
                }
                VStack(spacing: 8) {
                    handset
                    Text("fox.touch").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 269)
            .background(FoxStyle.secondary, in: RoundedRectangle(cornerRadius: 17))
            .clipShape(RoundedRectangle(cornerRadius: 17))

            VStack(spacing: 4) {
                Picker("", selection: $trigger) {
                    ForEach(ButtonTrigger.allCases) { Text($0.displayName(using: localization)).tag(Optional($0)) }
                    Text("fox.hold").tag(nil as ButtonTrigger?)
                }.labelsHidden().pickerStyle(.segmented).padding(.bottom, 6)
                Button(action: onVoiceSettings) {
                    HStack {
                        Image(systemName: "mic.fill").frame(width: 22).foregroundStyle(FoxStyle.accent)
                        Text("button_mapping.voice_button.title").fontWeight(.medium)
                        Spacer()
                        Text("button_mapping.voice_button.fixed").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }.padding(.horizontal, 10).frame(height: 34)
                        .background(voiceActive || voiceHover ? FoxStyle.orange.opacity(0.13) : .clear,
                                    in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                }.buttonStyle(.plain).onHover { voiceHover = $0 }
                Divider()
                ForEach(placements) { row($0.button) }
            }.foxPanel(14)
        }
        .frame(height: RemoteMappingLayout.canvasHeight)
    }

    private var handset: some View {
        let size = RemoteMappingLayout.remoteSize
        let voice = remoteModel?.isAppleSiriRemote == true
            ? RemoteMappingLayout.siriVoiceAnchor : RemoteMappingLayout.voiceAnchor
        return ZStack {
            MappingRemotePhoto(model: remoteModel).frame(width: size.width, height: size.height).clipped()
            ForEach(placements) { placement in
                let key = placement.button
                Button { edit(key) } label: {
                    ring(activeButtons.contains(key), selectedButton == key || hover == key)
                }
                .buttonStyle(.plain).onHover { hover = $0 ? key : nil }
                .accessibilityLabel(Text(key.displayName(using: localization)))
                .disabled(reservedButtons.contains(key))
                .position(x: size.width * placement.anchor.x, y: size.height * placement.anchor.y)
            }
            Button(action: onVoiceSettings) { ring(voiceActive, voiceHover) }
                .buttonStyle(.plain).onHover { voiceHover = $0 }.accessibilityLabel(Text("button_mapping.voice_button.title"))
                .position(x: size.width * voice.x, y: size.height * voice.y)
        }.frame(width: size.width, height: size.height)
    }

    private func ring(_ active: Bool, _ selected: Bool) -> some View {
        Circle().fill(FoxStyle.orange.opacity(active ? 0.5 : selected ? 0.18 : 0))
            .overlay(Circle().stroke(FoxStyle.orange, lineWidth: active || selected ? 3 : 0))
            .frame(width: 35, height: 35).contentShape(Circle())
    }

    private func row(_ key: RemoteButton) -> some View {
        let active = activeButtons.contains(key)
        let highlight = selectedButton == key || hover == key
        let source = trigger.flatMap { actionSource?(key, $0) }
        let summary = trigger.map { actionSummary(key, $0) } ?? holdSummary(key)
        let configured = trigger.flatMap { actionConfigured?(key, $0) } ?? false
        return Button { edit(key) } label: {
            HStack(spacing: 9) {
                Image(systemName: key.systemImage).frame(width: 22)
                Text(key.displayName(using: localization)).fontWeight(.medium)
                Spacer(minLength: 4)
                if source == .inherited { Image(systemName: "link").help("button_mapping.binding.inherited") }
                if source == .unavailable {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .help("button_mapping.binding.unavailable_short")
                }
                Text(summary).foregroundStyle(configured ? FoxStyle.accent : Color.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }.lineLimit(1).padding(.horizontal, 10).frame(height: 34)
                .background(FoxStyle.orange.opacity(active ? 0.29 : highlight ? 0.11 : 0),
                            in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(reservedButtons.contains(key))
            .onHover { hover = $0 ? key : nil }
            .help(trigger.flatMap { actionDetail?(key, $0) } ?? summary)
    }
}

private enum MappingRemoteImageResource {
    private static let images: [String: NSImage] = {
        var images: [String: NSImage] = [:]
        for entry in VoiceRemoteCatalog.entries {
            guard let url = RemoteMicResourceBundle.mainOrDevelopment.url(
                forResource: entry.photoResource,
                withExtension: "png"
            ), let image = NSImage(contentsOf: url) else { continue }
            images[entry.photoResource] = image
        }
        return images
    }()

    static func image(for model: XiaomiRemoteModel?) -> NSImage? {
        let resourceName = VoiceRemoteCatalog.photoResource(for: model ?? .rc003)
            ?? "RC003-remote-photo"
        return images[resourceName]
    }
}

struct LocalSiriRemoteDrawing: View {
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let voice = RemoteMappingLayout.siriVoiceAnchor
            ZStack {
                RoundedRectangle(cornerRadius: size.width * 0.09)
                    .fill(LinearGradient(colors: [.gray, Color(white: 0.91), Color(white: 0.7), .gray],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: size.width * 0.57)
                    .shadow(color: .black.opacity(0.22), radius: 5, y: 4)
                Circle().fill(Color(white: 0.14)).frame(width: size.width * 0.49)
                    .position(x: size.width / 2, y: size.height * 0.23)
                ForEach(RemoteMappingLayout.siriPlacements) { item in
                    let diameter = size.width * (item.button == .ok ? 0.30 : item.button.isDirectional ? 0.085 : 0.155)
                    Image(systemName: item.button.systemImage)
                        .font(.system(size: size.width * 0.055, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: diameter, height: diameter)
                        .background(Color(white: 0.09), in: Circle())
                        .position(x: size.width * item.anchor.x, y: size.height * item.anchor.y)
                }
                Capsule().fill(Color(white: 0.25))
                    .frame(width: size.width * 0.026, height: size.height * 0.09)
                    .position(x: size.width * voice.x, y: size.height * voice.y)
            }.frame(width: size.width, height: size.height)
        }.accessibilityHidden(true)
    }
}

private struct MappingRemotePhoto: View {
    let model: XiaomiRemoteModel?

    var body: some View {
        Group {
            if model?.isAppleSiriRemote == true {
                LocalSiriRemoteDrawing()
            } else if let photo = MappingRemoteImageResource.image(for: model) {
                Image(nsImage: photo)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.quaternary)
                    .overlay {
                        Text("remote.photo.missing")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
            }
        }
    }
}
