import AVFoundation
import SwiftUI

/// Local input meter only. This capture never emits a shortcut, starts a
/// dictation session, writes audio to disk, or forwards a buffer to the output.
@MainActor
final class FoxInputTest: ObservableObject {
    private let capture = MacMicrophoneCapture()
    private var generation: UInt64 = 0
    private var peak: Float = 0
    @Published private(set) var running = false
    @Published private(set) var message: String?
    private var started = Date()
    var elapsed: Int { max(0, Int(Date().timeIntervalSince(started))) }

    func start(_ input: AudioDeviceInfo?) {
        guard !running else { return }
        guard let input else { message = "audio.mac_microphone.error.input_unavailable"; return }
        generation &+= 1
        let token = generation
        message = nil
        peak = 0
        started = Date()
        running = true
        Task { [weak self] in
            let granted = await AVCaptureDevice.requestAccess(for:.audio)
            guard let self, self.generation == token, self.running else { return }
            guard granted else { self.stop("audio.mac_microphone.error.permission");return }
            self.capture.start(input:input,operationID:token,onSamples:{ [weak self] samples in
                guard let self,self.generation == token else { return }
                let level = samples.reduce(Float.zero) { max($0,abs(Float($1))/32768) }
                self.peak = max(self.peak,level)
            },onFailure:{ [weak self] failure in
                if self?.generation == token { self?.stop("audio.mac_microphone.error."+failure.rawValue) }
            },completion:{ [weak self] error in
                if let error,self?.generation == token { self?.stop("audio.mac_microphone.error."+error.rawValue) }
            })
        }
    }

    func stop(_ error: String? = nil) {
        guard running else { return }
        running = false
        generation &+= 1
        peak = 0
        message = error
        capture.stop {}
    }

    func sample() -> Float {
        defer { peak = 0 }
        return peak
    }
}

struct FoxVoicePanel: View {
    @ObservedObject var model: BridgeAppModel
    @ObservedObject var settings: AppSettings
    @StateObject private var test = FoxInputTest()
    @State private var levels = Array(repeating:CGFloat.zero,count:62)
    @State private var seconds = 0
    @State private var streamStart = Date()
    @State private var space = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var active: Bool { test.running || model.isStreaming }
    private var canTest: Bool { !model.macMicrophoneState.isActive && !model.isStreaming }
    private var input: AudioDeviceInfo? { model.macMicrophoneSelectedDevice ?? model.macMicrophoneDevices.first }

    @ViewBuilder var body: some View {
        if #available(macOS 14, *) {
            panel.focusable().focused($focused).focusEffectDisabled()
                .onAppear { focused = true }
                .onChange(of: focused) { if !$0 && space { space = false; test.stop() } }
                .onKeyPress(.space, phases: [.down, .repeat, .up]) { event in
                    guard event.modifiers.isEmpty || (event.phase == .up && space) else { return .ignored }
                    if event.phase == .down, canTest, !test.running {
                        space = true
                        test.start(input)
                    } else if event.phase == .up, space {
                        space = false
                        test.stop()
                    }
                    return .handled
                }
        } else { panel }
    }

    private var panel: some View {
        VStack(spacing:10) {
            HStack {
                Text("fox.voice").font(.system(size:17,weight:.semibold))
                Spacer()
                Text(String(format:"%02d:%02d",seconds/60,seconds%60))
                    .monospacedDigit().foregroundStyle(active ? FoxStyle.accent : .secondary)
            }
            FoxWaveform(samples:levels,active:active)
                .accessibilityHidden(true)
            if let message = test.message {
                Text(LocalizedStringKey(message)).font(.system(size:12)).foregroundStyle(.red)
                    .fixedSize(horizontal:false,vertical:true)
            }
            HStack(spacing:12) {
                Button {
                    if test.running { test.stop() } else { test.start(input) }
                } label: {
                    Label(test.running ? "fox.stop" : "fox.test",systemImage:test.running ? "stop.fill" : "mic.fill")
                }
                .buttonStyle(FoxButton(prominent:true,pill:true)).disabled(!canTest && !test.running)
                .help(input?.name ?? "")
                if test.running {
                    Text(input?.name ?? "").lineLimit(1).foregroundStyle(.secondary)
                } else if #available(macOS 14, *) {
                    Text(model.isStreaming ? "connection.status.voice_streaming" : "fox.space")
                        .font(.system(size:12)).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of:model.isStreaming) { streaming in
            if streaming { test.stop();streamStart = Date() }
        }
        .onChange(of:model.macMicrophoneState.isActive) { if $0 { test.stop() } }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) { _ in
            if test.running { space = false;test.stop() }
        }
        .onDisappear { space = false;test.stop() }
        .task(id:active) {
            guard active else { return }
            _ = model.consumeDisplayPeak()
            levels = Array(repeating:0,count:62)
            while !Task.isCancelled && active {
                let value = test.running ? test.sample() : model.consumeDisplayPeak()
                levels.removeFirst()
                levels.append(min(1,sqrt(CGFloat(value))*1.6))
                seconds = test.running ? test.elapsed : max(0,Int(Date().timeIntervalSince(streamStart)))
                if test.running && seconds >= 30 { space = false;test.stop();return }
                try? await Task.sleep(for:.milliseconds(reduceMotion ? 160 : 40))
            }
        }
    }
}

private struct FoxWaveform: View {
    let samples: [CGFloat]
    let active: Bool
    var body: some View {
        Canvas { context, size in
            let step = size.width/CGFloat(samples.count)
            var path = Path()
            for i in samples.indices {
                let x = (CGFloat(i)+0.5)/CGFloat(samples.count)
                let envelope = pow(max(0,sin(.pi*x)),2)
                let idle = 0.026 + envelope * (0.45+0.17*sin(CGFloat(i)*2.2)+0.09*cos(CGFloat(i)*0.97))
                    * (0.73+0.25*cos(CGFloat(i)*0.67))
                let h = max(3,size.height*(active ? samples[i]*0.86 : idle))
                let w = min(step*0.62,4.2)
                path.addRoundedRect(in:CGRect(x:x*size.width-w/2,y:(size.height-h)/2,width:w,height:h),
                                    cornerSize:CGSize(width:w/2,height:w/2))
            }
            let colors = [Color.orange.opacity(0.4),.orange,FoxStyle.orange,.orange,.orange.opacity(0.4)]
            context.fill(path,with:.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:size.width,y:0)))
        }
        .frame(minHeight:60)
    }
}
