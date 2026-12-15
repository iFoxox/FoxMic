import AppKit
import AVFoundation
import SwiftUI

struct FoxConnection: View {
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var localization: LocalizationStore
    let showDetails: () -> Void
    let showProfiles: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var gallery = false
    @State private var hover: CGFloat = 0

    private var profile: RemoteDeviceProfile? { settings.selectedRemoteProfile }
    private var kind: XiaomiRemoteModel { profile?.model ?? .unknown }
    private var connected: Bool { profile.map { model.isRemoteConnected($0.id) } ?? false }
    private var busy: Bool { model.isStreaming || model.macMicrophoneState.isActive }

    var body: some View {
        VStack(spacing: 19) {
            hero.frame(height: 250)
            HStack(spacing: 18) {
                FoxVoicePanel(model: model, settings: settings)
                    .frame(maxWidth: .infinity)
                    .foxPanel(22)
                audio.frame(width: 330).foxPanel(22).fixedSize(horizontal: true, vertical: false)
            }
            .frame(height: 258)
            #if !canImport(SayAllButtonProfiles)
            FoxQuickPlan(store: model.macroFeature.localProfiles, device: settings.selectedRemoteProfileID,
                         open: showProfiles)
            #endif
        }
        .sheet(isPresented: $gallery) {
            FoxModelGallery(initial: kind, localization: localization)
        }
    }

    private var hero: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            ZStack(alignment: .leading) {
                Image(nsImage: scheme == .dark ? FoxLandscape.dusk : FoxLandscape.day)
                    .resizable().frame(width: width+20, height:height+10)
                    .offset(x:-10+hover*6, y:-5)
                    .animation(.easeOut(duration: 0.35), value: hover)
                    .accessibilityHidden(true)
                FoxRemoteModel(kind: kind, roll: -0.28 + hover*0.075)
                    .id(kind)
                    .frame(width: 186, height: height)
                    .position(x: width*0.78,y:height*0.5)
                    .transition(.opacity.combined(with: .scale(scale:0.88)))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Circle().fill(connected ? Color.green : .gray).frame(width:7,height:7)
                        Text(connected ? "fox.connected" : "fox.disconnected")
                            .font(.system(size:12,weight:.medium))
                    }
                    .foregroundStyle(connected ? Color(red:0.06,green:0.43,blue:0.27) : .gray)
                    .padding(.horizontal,10).frame(height:26).background(Color.white.opacity(0.88),in:Capsule())
                    Text(profile.map { localization.text($0.displayNameFallbackKey) } ?? localization.text("connection.history.empty"))
                        .font(.system(size:26,weight:.bold)).lineLimit(2)
                        .padding(.top,12)
                    HStack(spacing:8) {
                        Image(systemName:"antenna.radiowaves.left.and.right")
                        Text(FoxRemoteGeometry.code(kind))
                        if let id = profile?.id, connected, let level = model.batteryLevel(for:id),
                           !kind.isChromecastRemote {
                            Divider().frame(height:14).padding(.horizontal,4)
                            Image(systemName:"battery.\(min(100,max(0,(level+12)/25*25)))percent")
                            Text("\(level)%").monospacedDigit()
                        }
                    }.font(.system(size:14)).foregroundStyle(.secondary).padding(.top,7)
                    HStack(spacing:10) {
                        if settings.remoteDeviceProfiles.isEmpty {
                            Button("connection.history.find") { model.findRemoteDevices() }
                                .buttonStyle(FoxButton())
                        } else {
                            deviceMenu
                        }
                        Button { gallery = true } label: {
                            Label("fox.gallery",systemImage:"cube")
                        }
                        .buttonStyle(FoxButton())
                        Button(action:showDetails) { Image(systemName:"ellipsis").frame(width:13) }
                            .buttonStyle(FoxButton()).help("fox.details").accessibilityLabel("fox.details")
                    }.padding(.top,25)
                }
                .frame(width:width*0.54,alignment:.leading)
                .padding(.leading,34)
            }
            .frame(width:width,height:height,alignment:.topLeading)
            .clipShape(RoundedRectangle(cornerRadius:21,style:.continuous))
            .animation(reduced ? nil : .easeOut(duration:0.26),value:kind)
            .onContinuousHover { phase in
                if !reduced, case .active(let point) = phase {
                    hover = (point.x/max(1,width)-0.5)*2
                } else { hover = 0 }
            }
        }
    }

    private var deviceMenu: some View {
        Menu {
            ForEach(settings.remoteDeviceProfiles) { item in
                let name = model.systemDeviceName(for:item) ?? localization.text(item.displayNameFallbackKey)
                Button {
                    model.selectRemoteProfile(item.id)
                    if !model.isRemoteConnected(item.id), model.canConnectRemoteProfile(item.id) {
                        model.connectRemoteProfile(item.id)
                    }
                } label: {
                    Label(name + " · " + FoxRemoteGeometry.code(item.model),
                          systemImage: profile?.id == item.id ? "checkmark" : model.isRemoteConnected(item.id) ? "circle.fill" : "circle")
                }
            }
            Divider()
            Button("fox.details",action:showDetails)
        } label: {
            HStack(spacing:8) {
                Text("fox.switch")
                Image(systemName:"chevron.down").font(.system(size:10,weight:.medium))
            }.font(.system(size:13,weight:.semibold))
                .padding(.horizontal,14).frame(height:33)
                .background(Color(nsColor:.controlBackgroundColor).opacity(0.85), in:RoundedRectangle(cornerRadius:10))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .disabled(busy)
    }

    private var audio: some View {
        VStack(alignment:.leading, spacing:0) {
            HStack {
                Text("fox.audio").font(.system(size:17,weight:.semibold))
                Spacer()
                Button { model.refreshAudioDevices() } label: { Image(systemName:"arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("fox.refresh")
            }.padding(.bottom,6)
            HStack(spacing:9) {
                FoxTile(symbol:"waveform",color:.purple)
                Text("fox.output")
                Spacer()
                Picker("fox.output",selection:Binding(get:{ settings.selectedAudioDeviceUID },set:{ uid in
                    settings.selectedAudioDeviceUID = uid
                    model.applyAudioSettings()
                })) {
                    Text("audio.output.disabled").tag("")
                    ForEach(model.audioDevices,id:\.uid) { device in Text(device.name).tag(device.uid) }
                    if !settings.selectedAudioDeviceUID.isEmpty && !model.audioDevices.contains(where:{ $0.uid == settings.selectedAudioDeviceUID }) {
                        Text("fox.missing").tag(settings.selectedAudioDeviceUID)
                    }
                }.labelsHidden().fixedSize().frame(maxWidth:182,alignment:.trailing).clipped().disabled(busy)
            }.frame(maxHeight:.infinity)
            Divider()
            HStack(spacing:9) {
                FoxTile(symbol:"keyboard",color:.blue)
                Text("fox.voice_key")
                Spacer()
                Picker("fox.voice_key",selection:Binding(get:{settings.voiceKeyMode},set:{model.setVoiceKeyMode($0)})) {
                    ForEach(VoiceKeyMode.allCases) { mode in
                        Text(mode == .function ? "Fn" : localization.text(mode.localizationKey)).tag(mode)
                    }
                }.labelsHidden().fixedSize().disabled(busy)
            }.frame(maxHeight:.infinity)
            Divider()
            HStack {
                Text("fox.volume")
                Spacer()
                Text("\(Int(settings.outputVolumePercent))%")
                    .foregroundStyle(FoxStyle.accent).monospacedDigit().fontWeight(.medium)
            }.padding(.top,14)
            HStack(spacing:10) {
                Button { model.updateOutputVolumePercent(settings.outputVolumePercent == 0 ? 100 : 0) } label: {
                    Image(systemName:settings.outputVolumePercent == 0 ? "speaker.slash" : "speaker.wave.1")
                }.buttonStyle(.plain).help("fox.mute")
                Slider(value:Binding(get:{settings.outputVolumePercent},set:{model.updateOutputVolumePercent(($0/20).rounded()*20)}),
                       in:0...1000).accessibilityLabel("fox.volume")
                Image(systemName:"speaker.wave.3")
            }.padding(.top,6).foregroundStyle(.secondary)
        }
    }
}

private struct FoxModelGallery: View {
    let initial: XiaomiRemoteModel
    @ObservedObject var localization: LocalizationStore
    @State private var chosen: XiaomiRemoteModel?
    @Environment(\.dismiss) private var dismiss
    private var selection: XiaomiRemoteModel { chosen ?? (initial == .unknown ? .rc003 : initial) }

    var body: some View {
        VStack(spacing:14) {
            HStack {
                Text("fox.gallery").font(.title2.bold())
                Spacer()
                Button("common.action.close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing:6) {
                ForEach(FoxRemoteGeometry.catalog) { item in
                    Button { chosen = item } label: {
                        Text(FoxRemoteGeometry.code(item)).font(.system(size:13,weight:.semibold))
                    }.buttonStyle(FoxButton(prominent:item == selection))
                }
            }
            FoxRemoteModel(kind:selection,roll:-0.13,showsPortControl:true)
                .frame(width:440,height:400).id(selection)
                .frame(maxWidth:.infinity).background(FoxStyle.secondary,in:RoundedRectangle(cornerRadius:18))
            Text(localization.text(selection.localizationKey)).font(.headline)
            Text("fox.remote.drag").foregroundStyle(.secondary)
        }
        .padding(22).frame(width:660).background(FoxStyle.background)
    }
}

private struct FoxQuickPlan: View {
    @ObservedObject var store: LocalMappingProfiles
    let device: UUID?
    let open: () -> Void
    var body: some View {
        let scope = store.scope(device)
        HStack(spacing:12) {
            FoxTile(symbol:"square.3.layers.3d")
            Text("fox.current").fontWeight(.semibold)
            Picker("fox.current",selection:Binding(get:{store.active(device)},set:{ id in
                store.update(device) { $0.automatic = false; $0.manual = id }
            })) {
                Text("button_mapping.base_profile").tag(nil as UUID?)
                ForEach(scope.profiles) { Text($0.name).tag(Optional($0.id)) }
            }.labelsHidden().frame(maxWidth:184).disabled(store.readOnly)
            Spacer(minLength:8)
            Toggle("fox.auto",isOn:Binding(get:{scope.automatic},set:{value in store.update(device){$0.automatic = value}}))
                .toggleStyle(.switch).controlSize(.small).disabled(store.readOnly)
            Divider().frame(height:16)
            Button(action:open) { HStack { Text("fox.manage");Image(systemName:"chevron.right").font(.caption) } }
                .buttonStyle(.plain).foregroundStyle(FoxStyle.accent)
        }.foxPanel(20)
    }
}
