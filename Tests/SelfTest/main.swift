import CoreGraphics
import Foundation
import IOKit.hidsystem
import Security

private var passed = 0
private var failed = 0

private func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    if condition() {
        passed += 1
        print("PASS \(name)")
    } else {
        failed += 1
        print("FAIL \(name)")
    }
}

do {
    typealias Reader = SiriRemoteBatteryReader
    let names: [Int: Set<String>] = [1: ["Remote A", "Alias"], 2: ["Remote B"]]
    let report = """
      -Unrelated (id=5) 97%; discharging present: true
      -Remote A (id=6)	82%; discharging present: true
      -Remote B (id=7) 19%; charging present: true
    """
    let power = Reader.matches(report, names: names)
    check(power.count == 2 && power[1] == .init(level: 82, state: .onBattery),
          "Siri battery isolates the matching accessory from other devices")
    check(power[2] == .init(level: 19, state: .charging), "Siri battery identifies charging")
    check(Reader.matches("-Alias (id=8) 100%; charged present: true", names: names)[1]
          == .init(level: 100, state: .externalPower), "Siri battery shows external power")
    check(Reader.matches("-Remote A (id=8) 0%; unknown present: true", names: names)[1]
          == .init(level: 0, state: .unknown), "Siri battery preserves zero without assuming charge state")
    check(["-1%; charging", "101%; discharging", "42%; charging present: false", "unknown", "20; charging"]
          .allSatisfy { Reader.matches("-Remote A (id=6) " + $0, names: names).isEmpty },
          "Siri battery hides invalid or missing readings")
    check(Reader.matches(report, names: [1: Set(["Remote A"]), 2: Set(["Remote A"])]).isEmpty,
          "Siri battery hides duplicate connected names")
    check(Reader.matches(report + "\n-Alias (id=8) 32%; charging", names: names)[1] == nil,
          "Siri battery hides conflicting accessory rows")
    check(Reader.matches(report, names: [Int: Set<String>]()).isEmpty &&
          Reader.matches("", names: names).isEmpty, "Siri battery clears absent or disconnected accessories")
    check(XiaomiRemoteModel.appleSiriRemoteA2540.lowBatteryThreshold == 20 &&
          XiaomiRemoteModel.appleSiriRemoteA2854.lowBatteryThreshold == 20 &&
          XiaomiRemoteModel.rc003.lowBatteryThreshold == 11, "Siri low battery threshold preserves Xiaomi behavior")
}

let versionOne = ATVVCapabilities.parse(Data([0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78]))
check(
    versionOne?.version == 0x0100 &&
        versionOne?.selectedCodec == 0x02 &&
        versionOne?.sampleRate == 16_000 &&
        versionOne?.frameSize == 120,
    "ATVV v1 capabilities"
)

let legacyLayout = ATVVCapabilities.parse(
    Data([0x0B, 0x01, 0x00, 0x00, 0x02, 0x00, 0x78, 0x00, 0x00])
)
check(
    legacyLayout?.selectedCodec == 0x02 && legacyLayout?.interaction == 0x03,
    "ATVV legacy codec layout"
)
check(
    ATVVCapabilities.parse(Data()) == nil &&
        ATVVCapabilities.parse(Data([0x0B, 0x01])) == nil &&
        ATVVCapabilities.parse(Data([0x00, 1, 0, 2, 3, 0, 120])) == nil,
    "ATVV malformed capabilities"
)
check(
    ATVVProtocol.microphoneOpen(version: 0x0100, codec: 2) == Data([0x0C, 0x00]) &&
        ATVVProtocol.microphoneOpen(version: 1, codec: 2) == Data([0x0C, 0x00, 0x02]) &&
        ATVVProtocol.microphoneClose(version: 0x0100, sessionID: 7) == Data([0x0D, 0x07]) &&
        ATVVProtocol.microphoneClose(version: 1, sessionID: 7) == Data([0x0D]) &&
        ATVVProtocol.microphoneExtend(version: 0x0100, sessionID: 7) == Data([0x0E, 0x07]) &&
        ATVVProtocol.microphoneExtend(version: 1, sessionID: 7) == nil,
    "ATVV microphone commands"
)
check(
    ATVVProtocol.supportsAudio(sampleRate: 16_000) &&
        !ATVVProtocol.supportsAudio(sampleRate: 8_000),
    "ATVV audio rate gate"
)

check(
    XiaomiVoiceRemoteNameMatcher.matches("MI RC") &&
        XiaomiVoiceRemoteNameMatcher.matches("mi rc") &&
        XiaomiVoiceRemoteNameMatcher.matches("  MI RC  ") &&
        XiaomiVoiceRemoteNameMatcher.matches("Xiaomi Bluetooth Remote 2") &&
        XiaomiVoiceRemoteNameMatcher.matches("xiaomi bluetooth remote 2") &&
        XiaomiVoiceRemoteNameMatcher.matches("Xiaomi Bluetooth Remote 2 Pro") &&
        XiaomiVoiceRemoteNameMatcher.matches("xiaomi bluetooth remote 2 pro") &&
        XiaomiVoiceRemoteNameMatcher.matches("小米蓝牙语音遥控器") &&
        XiaomiVoiceRemoteNameMatcher.matches(" 小米蓝牙语音遥控器 "),
    "Xiaomi voice remote matcher accepts approved candidate names"
)
check(
    !XiaomiVoiceRemoteNameMatcher.matches(nil) &&
        !XiaomiVoiceRemoteNameMatcher.matches("") &&
        !XiaomiVoiceRemoteNameMatcher.matches("   ") &&
        !XiaomiVoiceRemoteNameMatcher.matches("Mi Mouse") &&
        !XiaomiVoiceRemoteNameMatcher.matches("小米蓝牙遥控器") &&
        !XiaomiVoiceRemoteNameMatcher.matches("MI RC2") &&
        !XiaomiVoiceRemoteNameMatcher.matches("小米"),
    "Xiaomi voice remote matcher rejects blank, nil, and similar non-target names"
)

let generationOne: UInt64 = 1
let generationTwo: UInt64 = 2
let connecting = BluetoothLifecyclePhase.connecting(generationOne)
let discovering = BluetoothLifecyclePhase.discovering(generationOne)
let awaiting = BluetoothLifecyclePhase.awaitingCapabilities(generationOne)
let ready = BluetoothLifecyclePhase.ready(generationOne)
let disconnecting = BluetoothLifecyclePhase.disconnecting(generationOne)
check(
    connecting.acceptsDidConnect(generation: generationOne) &&
        connecting.acceptsDidFailToConnect(generation: generationOne) &&
        connecting.acceptsDisconnect(generation: generationOne) &&
        !connecting.acceptsDisconnect(generation: generationTwo) &&
        !connecting.acceptsDidConnect(generation: generationTwo) &&
        disconnecting.acceptsDidFailToConnect(generation: generationOne),
    "Bluetooth generation and connect phase"
)
check(
    discovering.acceptsInitializationCallback(generation: generationOne) &&
        !discovering.acceptsCapabilities(generation: generationOne) &&
        awaiting.acceptsCapabilities(generation: generationOne) &&
        !awaiting.acceptsProtocolData(generation: generationOne) &&
        ready.acceptsProtocolData(generation: generationOne) &&
        !ready.acceptsProtocolData(generation: generationTwo) &&
        disconnecting.acceptsDisconnect(generation: generationOne),
    "Bluetooth lifecycle callback gates"
)
check(
    !ATVVSessionGate.canOpenMicrophone(
        phase: awaiting,
        generation: generationOne,
        capabilitiesConfirmed: true,
        sampleRate: 16_000
    ) &&
        !ATVVSessionGate.canOpenMicrophone(
            phase: ready,
            generation: generationOne,
            capabilitiesConfirmed: false,
            sampleRate: 16_000
        ) &&
        !ATVVSessionGate.canOpenMicrophone(
            phase: ready,
            generation: generationOne,
            capabilitiesConfirmed: true,
            sampleRate: 8_000
        ) &&
        ATVVSessionGate.canOpenMicrophone(
            phase: ready,
            generation: generationOne,
            capabilitiesConfirmed: true,
            sampleRate: 16_000
        ),
    "ATVV READY microphone hard gate"
)
let cancelledOpenTime = Date(timeIntervalSince1970: 1_000)
check(
    ATVVSessionGate.cancelledOpenDate(
        microphoneOpened: false,
        streaming: false,
        now: cancelledOpenTime
    ) == nil &&
        ATVVSessionGate.shouldIgnoreStreamAfterCancelledOpen(
            cancelledAt: cancelledOpenTime,
            now: cancelledOpenTime.addingTimeInterval(1)
        ) &&
        !ATVVSessionGate.shouldIgnoreStreamAfterCancelledOpen(
            cancelledAt: cancelledOpenTime,
            now: cancelledOpenTime.addingTimeInterval(2)
        ),
    "ATVV cancelled host-open suppression window"
)

let decoder = IMAADPCMDecoder()
check(decoder.decode(Data([0x11])) == [1, 2], "ADPCM nibble order")
decoder.reset()
check(decoder.decode(Data([0x7F])) == [11, -19], "ADPCM signed decode")
decoder.reset(predictor: 100_000, stepIndex: 1_000)
check(decoder.predictor == 32_767 && decoder.stepIndex == 88, "ADPCM state clamping")

check(
    PCMPostprocessor.process([0, 1000, 0], gainDB: 0) == [0, 500, 0] &&
        PCMPostprocessor.process([20_000], gainDB: 24) == [Int16.max] &&
        PCMPostprocessor.process([20_000], gainDB: .infinity) == [20_000],
    "PCM smoothing and gain clamp"
)

var accumulator = FrameAccumulator()
let partial = accumulator.append(Data([1, 2]), frameSize: 3)
let frames = accumulator.append(Data([3, 4, 5, 6, 7]), frameSize: 3)
check(
    partial.isEmpty &&
        frames == [Data([1, 2, 3]), Data([4, 5, 6])] &&
        accumulator.pending == Data([7]),
    "frame accumulation"
)

check(
    RemoteHIDReportParser.usages(
        reportID: 1,
        data: Data([0xF1, 0x00, 0x80, 0x00, 0x00, 0x00])
    ) == Set([UInt16(0xF1), UInt16(0x80)]),
    "Xiaomi RC001/RC003 raw HID report"
)
check(
    RemoteHIDReportParser.usages(
        reportID: 1,
        data: Data([0x01, 0x35, 0x00, 0x00, 0x00, 0x00, 0x00])
    ) == Set([UInt16(0x35)]),
    "Xiaomi RC001/RC003 included report ID"
)
check(
    RemoteHIDReportParser.usages(reportID: 2, data: Data([0, 0])) == nil &&
        RemoteHIDReportParser.usages(reportID: 1, data: Data()) == nil &&
        RemoteHIDReportParser.usages(reportID: 1, data: Data([1])) == nil,
    "Xiaomi RC001/RC003 malformed report rejection"
)
check(
    Set(RemoteButton.usageMap.values).allSatisfy {
        AppSettings.defaultBindings[$0] != nil
    },
    "all known buttons have defaults"
)
check(
    RemoteButton.usageMap == [
        0x28: .ok,
        0x35: .tv,
        0x4A: .home,
        0x4F: .right,
        0x50: .left,
        0x51: .down,
        0x52: .up,
        0x65: .menu,
        0x66: .power,
        0x80: .volumeUp,
        0x81: .volumeDown,
        0xF1: .back,
    ],
    "verified Xiaomi RC001/RC003 usage table"
)
check(
    RemoteButton.up.nativeEvent == .keyboard(keyCode: 126) &&
        RemoteButton.ok.nativeEvent == .keyboard(keyCode: 36) &&
        // The shared Xiaomi RC001/RC003 keyboard interface emits keyCode 10 (ISO §) for the TV key.
        RemoteButton.tv.nativeEvent == .keyboard(keyCode: 10) &&
        RemoteButton.tv.nativeEvents == [
            .keyboard(keyCode: 10),
            .keyboard(keyCode: 50),
        ] &&
        RemoteButton.power.nativeEvent == .keyboard(keyCode: 90) &&
        RemoteButton.volumeUp.nativeEvent == .systemKey(type: 0) &&
        RemoteButton.back.nativeEvent == nil,
    "native duplicate-event descriptors"
)
check(
    !HIDPermissionGate.canMonitor(
        mappingEnabled: true,
        inputMonitoringGranted: false,
        accessibilityGranted: true,
        powerKeySuppressed: true
    ) &&
        !HIDPermissionGate.canMonitor(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: false,
            powerKeySuppressed: true
        ) &&
        !HIDPermissionGate.canMonitor(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: true,
            powerKeySuppressed: false
        ) &&
        HIDPermissionGate.canMonitor(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: true,
            powerKeySuppressed: true
        ),
    "HID permission gate fails closed"
)

let unrelatedKeyMapping = HIDUsageMapping(
    source: 0x0000_0007_0000_0004,
    destination: 0x0000_0007_0000_0005
)
check(
    RemoteVoiceFunctionMappingPolicy.applying(
        to: [unrelatedKeyMapping],
        powerMapping: RemoteVoiceFunctionMappingPolicy.suppressedRemotePowerKey
    ) == [
        unrelatedKeyMapping,
        RemoteVoiceFunctionMappingPolicy.remoteVoiceKey,
        RemoteVoiceFunctionMappingPolicy.suppressedRemotePowerKey,
    ],
    "Xiaomi RC001/RC003 power is remapped to harmless F20"
)

check(
    HIDPermissionGate.nextPermissionRequest(
        mappingEnabled: false,
        inputMonitoringGranted: false,
        accessibilityGranted: false
    ) == .none &&
        HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: true,
            inputMonitoringGranted: false,
            accessibilityGranted: false
        ) == .inputMonitoring &&
        HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: false
        ) == .accessibility &&
        HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: true,
            inputMonitoringGranted: true,
            accessibilityGranted: true
        ) == .none &&
        HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: false,
            voiceFnTapModeEnabled: true,
            inputMonitoringGranted: false,
            accessibilityGranted: false
        ) == .accessibility,
    "HID permission requests are sequential and opt-in"
)
check(
        VoiceKeyMode.function.keyCode == 63 &&
        VoiceKeyMode.leftCommand.keyCode == 55 &&
        VoiceKeyMode.rightCommand.keyCode == 54 &&
        VoiceKeyMode.leftOption.keyCode == 58 &&
        VoiceKeyMode.rightOption.keyCode == 61 &&
        VoiceKeyMode.function.eventFlags == .maskSecondaryFn &&
        VoiceKeyMode.leftCommand.eventFlags.contains(.maskCommand) &&
        VoiceKeyMode.leftCommand.eventFlags.contains(CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))) &&
        VoiceKeyMode.rightCommand.eventFlags.contains(.maskCommand) &&
        VoiceKeyMode.rightCommand.eventFlags.contains(CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))) &&
        VoiceKeyMode.leftOption.eventFlags.contains(.maskAlternate) &&
        VoiceKeyMode.leftOption.eventFlags.contains(CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK))) &&
        VoiceKeyMode.rightOption.eventFlags.contains(.maskAlternate) &&
        VoiceKeyMode.rightOption.eventFlags.contains(CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK))) &&
        HIDPermissionGate.nextPermissionRequest(
            mappingEnabled: false,
            voiceKeyMode: .leftCommand,
            inputMonitoringGranted: false,
            accessibilityGranted: false
        ) == .accessibility,
    "voice key modes keep Fn default and gate modifier modes on Accessibility"
)

var voiceFunctionKeyLatch = VoiceFunctionKeyLatch()
let firstVoicePress = voiceFunctionKeyLatch.transition(streaming: true, owner: .bluetooth)
let duplicateVoicePress = voiceFunctionKeyLatch.transition(streaming: true, owner: .bluetooth)
let overlappingMobilePress = voiceFunctionKeyLatch.transition(streaming: true, owner: .mobile)
let bluetoothReleaseWhileMobileActive = voiceFunctionKeyLatch.transition(
    streaming: false,
    owner: .bluetooth
)
let finalMobileRelease = voiceFunctionKeyLatch.transition(streaming: false, owner: .mobile)
let duplicateVoiceRelease = voiceFunctionKeyLatch.transition(streaming: false, owner: .mobile)
check(
    firstVoicePress == .press &&
        duplicateVoicePress == nil &&
        overlappingMobilePress == nil &&
        bluetoothReleaseWhileMobileActive == nil &&
        finalMobileRelease == .release &&
        duplicateVoiceRelease == nil &&
        !voiceFunctionKeyLatch.isHeld,
    "voice key latch releases only after the last source stops"
)

let failedVoicePress = voiceFunctionKeyLatch.transition(streaming: true, owner: .bluetooth)
if let failedVoicePress {
    voiceFunctionKeyLatch.rollback(failedVoicePress, owner: .bluetooth)
}
let voicePressForFailedRelease = voiceFunctionKeyLatch.transition(streaming: true, owner: .mobile)
let failedVoiceRelease = voiceFunctionKeyLatch.transition(streaming: false, owner: .mobile)
if let failedVoiceRelease {
    voiceFunctionKeyLatch.rollback(failedVoiceRelease, owner: .mobile)
}
check(
    failedVoicePress == .press &&
        voicePressForFailedRelease == .press &&
        failedVoiceRelease == .release &&
        voiceFunctionKeyLatch.isHeld,
    "voice Fn latch rolls back failed injection"
)
_ = voiceFunctionKeyLatch.transition(streaming: false, owner: .mobile)

let unrelatedMapping = HIDUsageMapping(source: 0x0000_0007_0000_0004, destination: 0x0000_0007_0000_0005)
let staleVoiceMapping = HIDUsageMapping(
    source: RemoteVoiceFunctionMappingPolicy.remoteVoiceKey.source,
    destination: 0x0000_0007_0000_00E1
)
let hardwareVoiceMappings = RemoteVoiceFunctionMappingPolicy.applying(
    to: [unrelatedMapping, staleVoiceMapping]
)
check(
    hardwareVoiceMappings == [
        unrelatedMapping,
        RemoteVoiceFunctionMappingPolicy.remoteVoiceKey,
    ],
    "Xiaomi RC001/RC003 hardware voice mapping replaces only F5 and preserves unrelated mappings"
)
check(
    RemoteVoiceFunctionMappingPolicy.applying(to: hardwareVoiceMappings) == hardwareVoiceMappings,
    "Xiaomi RC001/RC003 hardware voice mapping is idempotent"
)
check(
    RemoteVoiceFunctionMappingPolicy.applying(
        to: [unrelatedMapping],
        voiceMapping: RemoteVoiceFunctionMappingPolicy.neutralRemoteVoiceKey
    ) == [
        unrelatedMapping,
        RemoteVoiceFunctionMappingPolicy.neutralRemoteVoiceKey,
    ],
    "Xiaomi RC001/RC003 neutralized voice key drops the F5 event for tap-style voice tools"
)
var transactionalFirstMappings = [unrelatedMapping]
var transactionalFirstWrites = 0
let transactionalMapper = RemoteVoiceFunctionMapper(canWrite: { true }) {
    [
        RemoteVoiceMappingService(
            registryID: 1,
            readMappings: { transactionalFirstMappings },
            setMappings: { mappings in
                transactionalFirstWrites += 1
                transactionalFirstMappings = mappings
                return true
            }
        ),
        RemoteVoiceMappingService(
            registryID: 2,
            readMappings: { [unrelatedMapping] },
            setMappings: { _ in false }
        ),
    ]
}
check(
    !transactionalMapper.apply(neutralizeVoiceKey: true) &&
        !transactionalMapper.isVoiceKeyNeutralized &&
        transactionalFirstMappings == [unrelatedMapping] &&
        transactionalFirstWrites == 3,
    "Xiaomi RC001/RC003 neutralization rolls back partial HID mapping success"
)
let changedUnrelatedMapping = HIDUsageMapping(
    source: unrelatedMapping.source,
    destination: 0x0000_0007_0000_0006
)
check(
    RemoteVoiceFunctionMappingPolicy.restoring(
        originalVoiceMapping: staleVoiceMapping,
        originalPowerMapping: nil,
        in: [changedUnrelatedMapping, RemoteVoiceFunctionMappingPolicy.remoteVoiceKey]
    ) == [changedUnrelatedMapping, staleVoiceMapping] &&
        RemoteVoiceFunctionMappingPolicy.restoring(
            originalVoiceMapping: nil,
            originalPowerMapping: nil,
            in: [changedUnrelatedMapping, RemoteVoiceFunctionMappingPolicy.remoteVoiceKey]
        ) == [changedUnrelatedMapping],
    "Xiaomi RC001/RC003 hardware voice mapping restore preserves unrelated runtime changes"
)
check(
    HIDUsageMapping(property: RemoteVoiceFunctionMappingPolicy.remoteVoiceKey.property) ==
        RemoteVoiceFunctionMappingPolicy.remoteVoiceKey,
    "Xiaomi RC001/RC003 hardware voice mapping property round-trips"
)

check(
    TestToneGenerator.samples(sampleRate: 16_000).count == 16_000 &&
        TestToneGenerator.samples(sampleRate: 8_000).count == 8_000 &&
        TestToneGenerator.samples(sampleRate: 0).isEmpty &&
        TestToneGenerator.samples(sampleRate: -1).isEmpty,
    "test tone sample count follows duration and sample rate"
)
check(
    TestToneGenerator.duration >= 0.8 && TestToneGenerator.duration <= 1.2,
    "test tone duration stays close to 1 second"
)
check(
    TestToneGenerator.frequency >= 200 && TestToneGenerator.frequency <= 2_000,
    "test tone frequency stays in an audible mid-range"
)
check(
    TestToneGenerator.amplitude > 0 && TestToneGenerator.amplitude <= 0.2,
    "test tone amplitude stays low volume"
)
let toneSamples = TestToneGenerator.samples(sampleRate: 16_000)
let toneLimit = Int((Double(Int16.max) * TestToneGenerator.amplitude).rounded()) + 1
check(
    toneSamples.allSatisfy { abs(Int($0)) <= toneLimit },
    "test tone samples never exceed the low-volume safety limit"
)
check(
    !TestToneGate.canPlay(hasSelectedDevice: false, isStreaming: false, isPlaying: false) &&
        !TestToneGate.canPlay(hasSelectedDevice: true, isStreaming: true, isPlaying: false) &&
        !TestToneGate.canPlay(hasSelectedDevice: false, isStreaming: true, isPlaying: false) &&
        !TestToneGate.canPlay(hasSelectedDevice: true, isStreaming: false, isPlaying: true) &&
        !TestToneGate.canPlay(hasSelectedDevice: true, isStreaming: true, isPlaying: true) &&
        !TestToneGate.canPlay(hasSelectedDevice: false, isStreaming: false, isPlaying: true) &&
        !TestToneGate.canPlay(hasSelectedDevice: false, isStreaming: true, isPlaying: true) &&
        TestToneGate.canPlay(hasSelectedDevice: true, isStreaming: false, isPlaying: false),
    "test tone safety gate rejects missing device, active Xiaomi RC001/RC003 voice stream, or in-flight playback"
)

let suiteName = "RemoteMicSelfTest.\(UUID().uuidString)"
if let defaults = TestUserDefaults(suiteName: suiteName) {
    let saved = try JSONEncoder().encode([
        RemoteButton.back.rawValue: ButtonAction.disabled,
    ])
    defaults.set(saved, forKey: "buttonBindings")
    defaults.set(true, forKey: "exclusiveHID")
    let settings = AppSettings(defaults: defaults)
    check(
        settings.action(for: .back) == .disabled &&
            settings.action(for: .up) == .arrowUp &&
            settings.action(for: .power) == .escape &&
            !settings.experimentalContinuousRecordingEnabled &&
            settings.customMappingEnabled,
        "saved bindings and legacy mapping toggle migrate"
    )
    settings.setExperimentalContinuousRecordingEnabled(true)
    check(
        !settings.experimentalContinuousRecordingEnabled &&
            settings.action(for: .power) == .escape &&
            settings.customMappingEnabled,
        "unavailable continuous recording experiment cannot replace power binding"
    )
    defaults.removePersistentDomain(forName: suiteName)
} else {
    check(false, "saved bindings merge with defaults")
}

let scrollSuiteName = "RemoteMicSelfTest.scroll.\(UUID().uuidString)"
if let defaults = TestUserDefaults(suiteName: scrollSuiteName) {
    let settings = AppSettings(defaults: defaults)
    settings.setAction(.scrollUp, for: .up)
    settings.setAction(.scrollDown, for: .down)
    let reloaded = AppSettings(defaults: defaults)
    check(
        ButtonAction.scrollUp.rawValue == "scrollUp" &&
            ButtonAction.scrollDown.rawValue == "scrollDown" &&
            ButtonAction.scrollUp.category == .basicKeys &&
            ButtonAction.scrollDown.category == .basicKeys &&
            ButtonAction.scrollUp.allowsRepeat &&
            ButtonAction.scrollDown.allowsRepeat &&
            reloaded.action(for: .up) == .scrollUp &&
            reloaded.action(for: .down) == .scrollDown,
        "scroll actions repeat, stay in the basic keys and keep their stored identifiers"
    )
    defaults.removePersistentDomain(forName: scrollSuiteName)
} else {
    check(false, "scroll actions keep their stored identifiers")
}

var fnTapScheduledOperations: [() -> Void] = []
var fnTapEvents: [Bool] = []
var fnTapAudio: [[Int16]] = []
var fnTapDrainCompletion: (() -> Void)?
let fnTapController = VoiceFnTapSessionController(
    schedule: { _, operation in
        fnTapScheduledOperations.append(operation)
        return VoiceFnTapScheduledTask {}
    },
    setFunctionKeyPressed: { pressed in
        fnTapEvents.append(pressed)
        return true
    },
    enqueueAudio: { fnTapAudio.append($0) },
    drainAudio: { _, completion in fnTapDrainCompletion = completion },
    onFailure: { _ in }
)
fnTapController.setEnabled(true)
let fnTapStarted = fnTapController.startVoice()
let fnTapBuffered = fnTapController.receive([1, 2, 3])
let preRollStayedBuffered = fnTapAudio.isEmpty
fnTapScheduledOperations.removeFirst()()
fnTapScheduledOperations.removeFirst()()
let preRollFlushedAfterStart = fnTapAudio == [[1, 2, 3]]
let fnTapStopped = fnTapController.stopVoice()
let stopWaitedForDrain = fnTapEvents == [true, false]
fnTapDrainCompletion?()
// This fake scheduler's cancellation is a no-op, so cancelled work such as the drain
// deadline stays queued. Run everything queued to reach the closing key release.
while !fnTapScheduledOperations.isEmpty {
    fnTapScheduledOperations.removeFirst()()
}
check(
    fnTapStarted && fnTapBuffered && preRollStayedBuffered && preRollFlushedAfterStart &&
        fnTapStopped && stopWaitedForDrain && fnTapEvents == [true, false, true, false] &&
        fnTapController.phase == .idle,
    "Typeless Fn tap session buffers pre-roll and stops after drain"
)

let foreignProductNames = [
    "Chromecast Remote", "CHROMECAST-REMOTE", "  Chromecast   Remote  ",
    "chromecast 遥控器", "Remote-G10", "G10",
]
check(
    foreignProductNames.allSatisfy { ForeignVoiceRemoteProduct.isRejected(name: $0) },
    "other product names are rejected by the Xiaomi bridge"
)

let ownProductNames: [String?] = [nil, "", "   ", "MI RC", "小米蓝牙语音遥控器", "ARN9"]
check(
    ownProductNames.allSatisfy { !ForeignVoiceRemoteProduct.isRejected(name: $0) },
    "missing or Xiaomi names are not rejected"
)

let savedForeignIdentifier = UUID()
let savedForeignDecision = VoiceRemoteAdmission.decide(
    identifier: savedForeignIdentifier,
    targetIdentifier: savedForeignIdentifier,
    advertisesVoiceService: true,
    name: "Chromecast Remote",
    advertisedName: nil
)
let savedOwnIdentifier = UUID()
let savedOwnDecision = VoiceRemoteAdmission.decide(
    identifier: savedOwnIdentifier,
    targetIdentifier: savedOwnIdentifier,
    advertisesVoiceService: false,
    name: "客厅遥控器",
    advertisedName: nil
)
check(
    !savedForeignDecision.isAdopted && savedOwnDecision.isAdopted,
    "saved identity never overrides the foreign product veto, but still survives renaming"
)
// App 内置每款遥控器的真机图：认不出型号就不能采用，否则界面会给未验证设备套上别的型号的图。
let unsupportedFresh = VoiceRemoteAdmission.decide(
    identifier: UUID(),
    targetIdentifier: nil,
    advertisesVoiceService: true,
    name: "客厅遥控器",
    advertisedName: nil
)
let unnamedFresh = VoiceRemoteAdmission.decide(
    identifier: UUID(),
    targetIdentifier: nil,
    advertisesVoiceService: true,
    name: nil,
    advertisedName: nil
)
check(
    unsupportedFresh == .rejectUnrecognizedName("客厅遥控器") && unnamedFresh == .rejectUnnamed,
    "a voice device is adopted only with a saved identity or a verified model name"
)

check(
    OnboardingVoiceStreamPolicy.action(
        isStreaming: false,
        step: .voiceTest,
        voiceSessionStarted: true,
        sourceAccepted: false
    ) == .endVoiceAttempt,
    "onboarding voice test ends after the source is cleared"
)
check(
    OnboardingVoiceStreamPolicy.action(
        isStreaming: true,
        step: .voiceTest,
        voiceSessionStarted: false,
        sourceAccepted: false
    ) == .ignore,
    "onboarding voice test start still requires the selected source"
)

let siriAdminRule: [String: Any] = [
    "class": "user", "group": "admin", "authenticate-user": true, "shared": false,
    "timeout": 0, "identifier": FoxMicHCI.app
]
func acceptsSiriRule(_ overrides: [String: Any]) -> Bool {
    FoxMicHCI.accepts(siriAdminRule.merging(overrides) { _, new in new } as NSDictionary,
                       client: FoxMicHCI.app)
}
check(acceptsSiriRule([:]) && acceptsSiriRule(["session-owner": false, "allow-root": false]),
      "FoxMic accepts omitted or explicitly disabled session owner")
check(acceptsSiriRule(["identifier": FoxMicHCI.service]) &&
      !acceptsSiriRule(["identifier": AppleRemoteHCIConstants.machServiceName]) &&
      !acceptsSiriRule(["identifier": "unrelated"]), "Siri authorization isolates owners")
for (field, value) in [
    ("session-owner", true as Any), ("session-owner", "false"), ("session-owner", 0),
    ("authenticate-user", false), ("group", "staff"), ("shared", true), ("timeout", 1),
    ("timeout", 0.1), ("allow-root", true), ("rule", ["allow"]), ("mechanisms", ["test"])
] {
    check(!acceptsSiriRule([field: value]), "Reject unsafe Siri authorization field \(field)")
}

let packetLoggerRule = siriAdminRule.merging([
    "session-owner": false, "allow-root": true, "timeout": Int32.max,
    "requirement": "identifier \"com.ifoxox.FoxMic\""
] as [String: Any]) { _, new in new }
let appleOwner: [String: Any] = [
    "identifier": "com.apple.PacketLogger",
    "requirement": "identifier \"com.apple.PacketLogger\" and anchor apple"
]
func packetRule(_ overrides: [String: Any] = [:]) -> NSDictionary {
    packetLoggerRule.merging(overrides) { _, new in new } as NSDictionary
}
var borrowedLease = FoxMicAuthorizationLease()
check(borrowedLease.adopt(packetRule(), created: false) &&
      borrowedLease.restore(read: { packetRule() }, remove: { false }),
      "Borrow the observed PacketLogger policy without removing it")
check(!FoxMicHCI.strict(packetRule()) &&
      !borrowedLease.adopt(packetRule(["identifier": FoxMicHCI.service]), created: true),
      "Borrowed policy never qualifies for creation or cleanup")
check(borrowedLease.adopt(packetRule(appleOwner), created: false),
      "Accept the Apple-owned policy with the Apple designated requirement")
for (field, value) in [
    ("session-owner", true as Any), ("authenticate-user", false), ("group", "staff"),
    ("shared", true), ("timeout", 60), ("timeout", true), ("timeout", "2147483647"),
    ("allow-root", 1), ("allow-root", false), ("rule", ["allow"]), ("mechanisms", ["test"]),
    ("identifier", "unrelated"), ("identifier", "com.apple.PacketLogger"), ("requirement", "true"),
    ("entitled", true), ("extract-password", true)
] {
    check(!borrowedLease.adopt(packetRule([field: value]), created: false),
          "Reject changed PacketLogger policy field \(field)")
}

var siriLease = FoxMicAuthorizationLease()
let existing = siriAdminRule as NSDictionary
let created = siriAdminRule.merging(["identifier": FoxMicHCI.service]) { _, new in new } as NSDictionary
check(siriLease.adopt(existing, created: false) &&
      siriLease.restore(read: { existing }, remove: { false }), "Siri lease preserves existing rules")
check(!siriLease.adopt(existing, created: true), "Siri service cannot adopt app rule for deletion")
check(siriLease.adopt(created, created: true), "Siri lease adopts its own temporary rule")
check(!siriLease.restore(read: { existing }, remove: { true }), "Siri lease refuses a changed rule")
check(!siriLease.restore(read: { throw CocoaError(.fileReadUnknown) }, remove: { true }),
      "Siri lease refuses cleanup when lookup fails")
check(!siriLease.restore(read: { created }, remove: { false }), "Siri lease keeps failed cleanup retryable")
var siriRemovals = 0
check(siriLease.restore(read: { created }, remove: { siriRemovals += 1; return true }) &&
      siriLease.restore(read: { created }, remove: { siriRemovals += 1; return true }) &&
      siriRemovals == 1, "Siri seal and disconnect clean up exactly once")

check(FoxMicHCI.accessFlags == [.interactionAllowed, .extendRights],
      "Siri requests the zero-timeout right directly")
check(!FoxMicHCI.canUseExistingRule(packetRule(), client: "unrelated") &&
      !FoxMicHCI.accepts(packetRule(), client: FoxMicHCI.app),
      "Borrowing is exclusive to the GUI and cannot confer cleanup ownership")
var packetChecks = 0
let packetAccess = FoxMicHCI.checkedAccess(preauthorize: true) { env, flags in
    packetChecks += 1
    if packetChecks == 1 {
        return env != nil && flags == [.interactionAllowed, .extendRights, .preAuthorize]
            ? errAuthorizationSuccess : errAuthorizationDenied
    }
    return env == nil && flags.isEmpty ? errAuthorizationSuccess : errAuthorizationDenied
}
check(packetAccess == .granted && packetChecks == 2, "PacketLogger preauthorization requires silent verification")
check(FoxMicHCI.voiceSessionFlags.rawValue == 1 << 5, "Siri handoff uses a right-scoped session")
for (language, expected) in [
    ("zh-Hans", "允许狐麦接收 Siri Remote 的蓝牙音频。"),
    ("en", "Allow FoxMic to receive Bluetooth audio from your Siri Remote.")
] {
    var calls = 0
    let access = FoxMicHCI.checkedAccess(text: FoxMicHCI.prompt(language: language)) { environment, flags in
        calls += 1
        if calls == 2 { return environment == nil && flags.isEmpty ? errAuthorizationSuccess : errAuthorizationDenied }
        guard flags == FoxMicHCI.accessFlags, let environment, environment.pointee.count == 1,
              let item = environment.pointee.items?.pointee, let value = item.value,
              String(cString: item.name) == kAuthorizationEnvironmentPrompt,
              Data(bytes: value, count: item.valueLength) == Data(expected.utf8) else { return errAuthorizationDenied }
        return errAuthorizationSuccess
    }
    check(access == .granted && calls == 2, "Siri uses the FoxMic prompt in \(language) and verifies silently")
}
let expiredSiriAccess = FoxMicHCI.checkedAccess(preauthorize: true) { _, flags in
    flags.isEmpty ? errAuthorizationDenied : errAuthorizationSuccess
}
check(expiredSiriAccess == .notRetained(errAuthorizationDenied),
      "Siri cannot export a grant that only passed the interactive check")
var cancelledSiriCalls = 0
let cancelledSiriAccess = FoxMicHCI.checkedAccess { _, _ in
    cancelledSiriCalls += 1
    return errAuthorizationCanceled
}
check(cancelledSiriAccess == .denied(errAuthorizationCanceled) && cancelledSiriCalls == 1,
      "Siri cancellation terminates the request without retrying")
check(AppleRemoteXPCVoiceParser.isSupportedPacket(Data([0,0,0,9,0,0,0,0,0,0,0,0,1])),
      "Siri confirmation accepts a complete PacketLogger record")
check(AppleRemoteXPCVoiceParser.isSupportedPacket(Data([3,1,32,7,0,3,0,4,0,27,1,0])),
      "Siri confirmation also accepts macOS live inbound ACL packets")
check(!AppleRemoteXPCVoiceParser.isSupportedPacket(Data([3,1,32,7,0,3])),
      "Siri confirmation ignores a truncated packet")
do {
    let client = String(repeating: "a", count: 40)
    let helper = String(repeating: "b", count: 40)
    let pair = FoxMicLocalPair(client: client, helper: helper)!
    check(FoxMicLocalPair.pair(from: pair.definition) == pair, "Local daemon definition round-trips")
    check([client, "", helper + "\n", String(helper.dropFirst()), String(repeating: "'", count: 40)]
        .allSatisfy { FoxMicLocalPair(client: client, helper: $0) == nil },
        "Local daemon rejects duplicate, malformed or untrusted hash arguments")
    let modified = pair.definition.mutableCopy() as! NSMutableDictionary
    modified["ProgramArguments"] = ["/tmp/untrusted", client, helper]
    check(FoxMicLocalPair.pair(from: modified) == nil, "Local daemon refuses alternate executables")
    let extended = pair.definition.mutableCopy() as! NSMutableDictionary
    extended["EnvironmentVariables"] = ["EXTRA": "1"]
    check(FoxMicLocalPair.pair(from: extended) == nil, "Local daemon refuses added job properties")
    var requirement: SecRequirement?
    check([pair.helperRequirement, pair.clientRequirement].allSatisfy {
        SecRequirementCreateWithString($0 as CFString, [], &requirement) == errSecSuccess &&
            !FoxMicLocalPair.runningCodeMatches($0)
    }, "Local XPC pins parse and reject unrelated signed processes")
    for install in [true, false] {
        let command = pair.maintenanceCommand(install: install)
        let action = install ? "--install-local" : "--remove-local"
        check(command.contains(pair.helperRequirement) && command.contains(pair.clientRequirement)
              && command.hasSuffix("\"$stage/service\" \(action) \(client) \(helper)"),
              "Local maintenance stages and checks the pair for \(action)")
    }
}

private final class MemoryLiveStore: FoxMicLiveStore {
    var settings: [String: Any]?
    var saved: Data?
    var writes = 0
    var reloads = 0
    var failedReloads = 0
    var failSave = false
    var failWrite = false
    var changeAfterSave = false

    func load() throws -> FoxMicLiveJournal? {
        try saved.map { try PropertyListDecoder().decode(FoxMicLiveJournal.self, from: $0) }
    }
    func save(_ journal: FoxMicLiveJournal?) throws {
        if failSave { throw FoxMicLiveSession.Failure.recovery }
        saved = try journal.map { try PropertyListEncoder().encode($0) }
        if changeAfterSave, journal != nil { settings = ["changed": true] }
    }
    func read() throws -> [String: Any]? { settings }
    func write(_ next: [String: Any]?) throws {
        guard saved != nil, !failWrite else { throw FoxMicLiveSession.Failure.failed }
        writes += 1
        settings = next
    }
    func reload() throws {
        reloads += 1
        if failedReloads > 0 { failedReloads -= 1; throw FoxMicLiveSession.Failure.failed }
    }
}

private func testLiveRecovery() throws {
    let store = MemoryLiveStore()
    let session = FoxMicLiveSession(store: store)
    try session.activate()
    try session.activate()
    check(session.active && store.writes == 1 && store.reloads == 1 &&
          store.settings as? [String: Bool] == ["StackDebugEnabled": true, "HCILiveTraces": true],
          "Enable only live settings once after journaling")
    try session.restore()
    try session.restore()
    check(!session.active && store.settings == nil && store.saved == nil && store.reloads == 2,
          "Idempotent rollback restores absent dictionary")
    store.settings = ["StackDebugEnabled": false, "HCILiveTraces": true, "other": 1]
    try session.activate()
    store.settings?["other"] = 2
    store.settings?["HCILiveTraces"] = false
    try FoxMicLiveSession(store: store).restore()
    check(store.settings?["StackDebugEnabled"] as? Bool == false &&
          store.settings?["HCILiveTraces"] as? Bool == false && store.settings?["other"] as? Int == 2,
          "A fresh service recovers only owned changes and preserves concurrent edits")
    let next = FoxMicLiveSession(store: store)
    store.settings = [:]
    try next.activate()
    store.settings?["HCILiveTraces"] = false
    try next.restore()
    check(store.settings as? [String: Bool] == ["HCILiveTraces": false],
          "Rollback preserves externally changed live field")
    store.settings = ["HCILiveTraces": true, "StackDebugEnabled": true]
    let before = store.writes
    try next.activate()
    try next.restore()
    check(store.writes == before && store.saved == nil, "Already active system settings are borrowed")
    for input in [["HCILiveTraces": 1 as Any], ["HCIFileTraces": true], ["RawAudioTrace": true],
                  ["HIDTrace": true], ["HCISkipAuth": true]] {
        store.settings = input
        check((try? next.activate()) == nil && store.writes == before && store.saved == nil,
              "Incompatible or broader diagnostics stay untouched")
    }
    store.settings = nil
    store.changeAfterSave = true
    check((try? next.activate()) == nil && store.writes == before && store.saved == nil &&
          store.settings?["changed"] as? Bool == true, "Concurrent change prevents activation")
    store.changeAfterSave = false
    store.settings = nil
    store.failSave = true
    check((try? next.activate()) == nil && store.writes == before, "Failed journal prevents mutation")
    store.failSave = false
    store.failWrite = true
    check((try? next.activate()) == nil && store.settings == nil && store.saved == nil, "Failed write rolls back")
    store.failWrite = false
    store.failedReloads = 1
    check((try? next.activate()) == nil && store.settings == nil && store.saved == nil,
          "Failed reload rolls back both preferences and journal")
    try next.activate()
    store.failedReloads = 1
    check((try? next.restore()) == nil && store.saved != nil && (try? next.activate()) == nil,
          "Failed restoration blocks a new lease")
    try next.restore()
    check(store.saved == nil && store.settings == nil, "Pending reload retries on recovery")
    store.saved = Data([1, 2])
    check((try? next.restore()) == nil && store.saved != nil && store.settings == nil,
          "Keep malformed journal for diagnosis without touching settings")
}
do { try testLiveRecovery() } catch { check(false, "Unexpected live recovery failure") }

for (status, card, detail, busy) in [
    ("unavailable:hci_local_stream_timeout", "stream", "local_timeout", false),
    ("unavailable:hci_restore_failed", "service", "service.restore", false),
    ("unavailable:hci_service_not_installed", "service", "service.available", false),
    ("unavailable:hci_voice_tracing_disabled", "stream", "profile", false),
    ("unavailable:hci_session_closed", "service", "service.error", false),
    ("starting", "starting", "starting", true),
    ("ipc_ready", "starting", "starting", true),
    ("authorizing", "authorizing", "authorizing", true),
    ("awaiting_stream", "confirming", "confirming", true),
    ("unavailable:packet_stream_authorization_cancelled", "cancelled", "cancelled", false),
    ("unavailable:packet_stream_authorization_rejected", "rejected", "rejected", false),
    ("unavailable:packet_stream_authorization_not_retained_-60005", "not_retained", "not_retained", false),
    ("unavailable:packet_stream_authorization_timed_out", "authorization", "timeout", false),
    ("unavailable:packet_stream_authorization_confirmation_timed_out", "timeout", "confirmation_timeout", false),
    ("unavailable:authorization_user_action_required", "authorization", "authorize", false)
] {
    let voice = SiriVoiceStatus(status: status, outputReady: true, streaming: false)
    check(voice.cardKey == "local.siri.card." + card && voice.detailKey == "local.siri." + detail &&
          voice.isPreparing == busy, "Siri card and detail agree on \(status)")
}
check(SiriVoiceStatus(status: "ready", outputReady: false, streaming: false).detailKey == "local.siri.output_pending",
      "Siri requires working output before advertising readiness")
check(SiriVoiceStatus(status: "ready", outputReady: true, streaming: false).detailKey == "local.siri.ready",
      "Siri shows ready after successful retry")
check(SiriVoiceStatus(status: "ready", outputReady: true, streaming: true).detailKey == "connection.status.voice_streaming",
      "Active Siri session shows recording")

print("RESULT passed=\(passed) failed=\(failed)")
if failed > 0 {
    exit(1)
}
