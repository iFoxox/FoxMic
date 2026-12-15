import Foundation
import Testing
@testable import RemoteMic

@Suite("Onboarding 输入工具与控制来源配对")
struct OnboardingVoicePairingPlanTests {
    @Test func firstRunHasNoReturnDestination() throws {
        let defaults = try #require(TestUserDefaults(suiteName: UUID().uuidString))
        let settings = AppSettings(defaults: defaults)
        settings.recordFirstUseEvent(.passed, step: .audio)
        settings.restartOnboarding()
        let resumed = AppSettings(defaults: defaults)
        #expect(resumed.onboardingOrigin == nil)
        #expect(resumed.cancelOnboardingRestart() == nil)
        #expect(!resumed.isOnboardingComplete)
    }

    @Test func cancellingFromConnectionRestoresThePreviousSetupAcrossLaunches() throws {
        let defaults = try #require(TestUserDefaults(suiteName: UUID().uuidString))
        let settings = AppSettings(defaults: defaults)
        settings.setOnboardingControlSource(.xiaomiRemote)
        settings.setOnboardingXiaomiRemoteModel(.rc003)
        settings.setOnboardingVoiceTool(.other)
        settings.voiceKeyMode = .rightOption
        settings.voiceFnTapModeEnabled = false
        settings.selectedAudioDeviceUID = "original"
        settings.outputVolumePercent = 125
        settings.customMappingEnabled = false
        settings.completeOnboarding()
        let profile = settings.registerHIDRemote(fingerprint: "existing")
        settings.selectRemoteProfile(profile)
        settings.restartOnboarding(from: .connection)
        #expect(settings.onboardingOrigin == .connection)
        let second = settings.registerHIDRemote(fingerprint: "temporary")
        #expect(second != profile)
        settings.selectRemoteProfile(second)
        settings.setOnboardingStep(.voiceTest)
        settings.setOnboardingControlSource(.siriRemote)
        settings.setOnboardingVoiceTool(.typeless)
        settings.selectedAudioDeviceUID = "trial"
        settings.outputVolumePercent = 400
        settings.customMappingEnabled = true
        let plan = try #require(OnboardingVoicePairingPlan.resolve(
            tool: .typeless, controlSource: .xiaomiRemote
        ))
        settings.beginOnboardingVoiceTrial(plan)
        settings.verifyOnboardingVoiceBinding()
        let resumed = AppSettings(defaults: defaults)
        #expect(resumed.cancelOnboardingRestart() == .connection)
        #expect(resumed.cancelOnboardingRestart() == nil)
        let restored = AppSettings(defaults: defaults)
        #expect(restored.isOnboardingComplete)
        #expect(restored.onboardingStep == .complete)
        #expect(restored.onboardingOrigin == nil)
        #expect(restored.onboardingControlSource == .xiaomiRemote)
        #expect(restored.onboardingXiaomiRemoteModel == .rc003)
        #expect(restored.onboardingVoiceTool == .other)
        #expect(restored.voiceKeyMode == .rightOption)
        #expect(!restored.voiceFnTapModeEnabled)
        #expect(restored.verifiedVoiceToolBinding == nil)
        #expect(restored.selectedAudioDeviceUID == "original")
        #expect(restored.outputVolumePercent == 125)
        #expect(!restored.customMappingEnabled)
        #expect(restored.selectedRemoteProfileID == profile)
        #expect(restored.firstUseEvents.filter { $0.kind == .completed }.count == 1)
    }

    @Test func restartReturnsToSettingsAndSuccessfulCompletionClearsReturnState() throws {
        let defaults = try #require(TestUserDefaults(suiteName: UUID().uuidString))
        let settings = AppSettings(defaults: defaults)
        settings.completeOnboarding()
        settings.restartOnboarding(from: .settings)
        #expect(settings.cancelOnboardingRestart() == .settings)
        settings.restartOnboarding(from: .connection)
        settings.setOnboardingVoiceTool(.typeless)
        settings.completeOnboarding()
        #expect(settings.cancelOnboardingRestart() == nil)
        #expect(defaults.data(forKey: "onboarding.restart") == nil)
        #expect(settings.onboardingVoiceTool == .typeless)
    }

    @Test func legacyRestartCanReturnWithoutCompletingSetupAgain() throws {
        let defaults = try #require(TestUserDefaults(suiteName: UUID().uuidString))
        let settings = AppSettings(defaults: defaults)
        settings.completeOnboarding()
        defaults.set(0, forKey: "onboarding.completedVersion")
        defaults.set("welcome", forKey: "onboarding.step")
        let resumed = AppSettings(defaults: defaults)
        #expect(resumed.onboardingOrigin == .connection)
        #expect(resumed.cancelOnboardingRestart() == .connection)
        #expect(resumed.isOnboardingComplete)
    }

    @Test func selectedRemotePhotoFollowsTheControlSource() {
        #expect(
            OnboardingRemotePhotoKind.resolve(
                source: .xiaomiRemote,
                selectedModel: nil
            ) == .bundled(resourceName: "RC003-remote-photo")
        )
        #expect(
            OnboardingRemotePhotoKind.resolve(
                source: .xiaomiRemote,
                selectedModel: .rc001
            ) == .bundled(resourceName: "RC001-remote-photo")
        )
        #expect(
            OnboardingRemotePhotoKind.resolve(
                source: .xiaomiRemote,
                selectedModel: .rc003
            ) == .bundled(resourceName: "RC003-remote-photo")
        )
        #expect(
            OnboardingRemotePhotoKind.resolve(
                source: .siriRemote,
                selectedModel: nil
            ) == .siriRemote
        )
        #expect(
            OnboardingRemotePhotoKind.resolve(
                source: .chromecastRemote,
                selectedModel: nil
            ) == .chromecastRemote
        )
        #expect(
            OnboardingRemotePhotoKind.resolve(
                source: .xiaomiRemote,
                selectedModel: .unknown
            ) == .bundled(resourceName: "RC003-remote-photo")
        )
    }

    @Test func verifiedBindingWinsDuringOnboardingRerun() throws {
        let suiteName = "RemoteMicTests.Onboarding.VerifiedBindingPriority.\(UUID().uuidString)"
        let defaults = try #require(TestUserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        let learned = VoiceToolUserBinding(
            tool: .other,
            shortcut: .rightCommand,
            gestureMode: .toggle,
            source: .userLearned,
            validationState: .verified,
            verifiedToolVersion: nil,
            verifiedAt: Date(timeIntervalSince1970: 1)
        )
        settings.setOnboardingVoiceTool(.other)
        settings.setOnboardingControlSource(.chromecastRemote)

        let learnedPlan = try #require(OnboardingVoicePairingPlan.resolve(
            tool: settings.onboardingVoiceTool,
            controlSource: settings.onboardingControlSource,
            userBinding: learned
        ))
        settings.beginOnboardingVoiceTrial(learnedPlan)
        settings.verifyOnboardingVoiceBinding(at: Date(timeIntervalSince1970: 2))

        let plan = try #require(OnboardingVoicePairingPlan.resolve(
            tool: settings.onboardingVoiceTool,
            controlSource: settings.onboardingControlSource,
            userBinding: settings.verifiedVoiceToolBinding
        ))
        #expect(plan.binding.shortcut == .rightCommand)
        #expect(plan.binding.source == .userLearned)
    }

    @Test func documentedDefaultsMatchTheCapabilityMatrix() throws {
        for tool in [OnboardingVoiceTool.typeless, .vokie] {
            let profile = VoiceToolAdapterProfile.profile(for: tool)
            #expect(profile.defaultShortcutByMode[.toggle] == .function)
        }
        #expect(VoiceToolAdapterProfile.profile(for: .vokie).defaultShortcutByMode[.hold] == nil)
    }

    @Test func holdOnlyRemoteUsesNativeHoldForGenericToolAndFnConversionForToggleOnlyTools() throws {
        let genericTool = try #require(OnboardingVoicePairingPlan.resolve(
            tool: .other,
            controlSource: .xiaomiRemote
        ))
        #expect(genericTool.binding.gestureMode == .hold)
        #expect(genericTool.binding.shortcut == .function)
        #expect(!genericTool.fnTapModeEnabled)

        for tool in [OnboardingVoiceTool.typeless, .vokie] {
            let plan = try #require(OnboardingVoicePairingPlan.resolve(
                tool: tool,
                controlSource: .xiaomiRemote
            ))
            #expect(plan.binding.gestureMode == .toggle)
            #expect(plan.binding.shortcut == .function)
            #expect(plan.fnTapModeEnabled)
        }
    }

    @Test func chromecastUsesNativeToggleWithoutFnTapConversion() throws {
        let genericTool = try #require(OnboardingVoicePairingPlan.resolve(
            tool: .other,
            controlSource: .chromecastRemote
        ))
        #expect(genericTool.binding.gestureMode == .toggle)
        #expect(genericTool.binding.shortcut == .function)
        #expect(!genericTool.fnTapModeEnabled)
        #expect(genericTool.chromecastVoiceMode == .toggle)

        let typeless = try #require(OnboardingVoicePairingPlan.resolve(
            tool: .typeless,
            controlSource: .chromecastRemote
        ))
        #expect(typeless.binding.shortcut == .function)
        #expect(!typeless.fnTapModeEnabled)
    }

    @Test func appleAndWebExposeHoldAndToggle() {
        #expect(OnboardingControlSource.appleCompanion.supportedGestureModes == [.hold, .toggle])
        #expect(OnboardingControlSource.webRemote.supportedGestureModes == [.hold, .toggle])
    }

    @Test func learnedBindingWinsAndIncompatibleConversionIsRejected() throws {
        let learned = VoiceToolUserBinding(
            tool: .other,
            shortcut: .rightCommand,
            gestureMode: .toggle,
            source: .userLearned,
            validationState: .verified,
            verifiedToolVersion: nil,
            verifiedAt: Date(timeIntervalSince1970: 1)
        )
        let chromecast = try #require(OnboardingVoicePairingPlan.resolve(
            tool: .other,
            controlSource: .chromecastRemote,
            userBinding: learned
        ))
        #expect(chromecast.binding == learned)

        #expect(OnboardingVoicePairingPlan.resolve(
            tool: .other,
            controlSource: .xiaomiRemote,
            userBinding: learned
        ) == nil)
    }

    @Test func restartDoesNotOverwriteExistingVoiceConfiguration() throws {
        let suiteName = "RemoteMicTests.Onboarding.BindingRestart.\(UUID().uuidString)"
        let defaults = try #require(TestUserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.voiceKeyMode = .rightOption
        settings.voiceFnTapModeEnabled = false
        settings.restartOnboarding()

        #expect(settings.voiceKeyMode == .rightOption)
        #expect(!settings.voiceFnTapModeEnabled)
    }

    @Test func stagedBindingRestoresOnFailureAndCommitsOnlyAfterVerification() throws {
        let suiteName = "RemoteMicTests.Onboarding.BindingTransaction.\(UUID().uuidString)"
        let defaults = try #require(TestUserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.voiceKeyMode = .rightOption
        settings.voiceFnTapModeEnabled = false
        settings.setOnboardingVoiceTool(.typeless)
        settings.setOnboardingControlSource(.xiaomiRemote)
        let plan = try #require(OnboardingVoicePairingPlan.resolve(
            tool: .typeless,
            controlSource: .xiaomiRemote
        ))
        settings.beginOnboardingVoiceTrial(plan)
        #expect(settings.voiceKeyMode == .function)
        #expect(settings.voiceFnTapModeEnabled)
        #expect(settings.verifiedVoiceToolBinding == nil)

        settings.discardOnboardingVoiceTrial()
        #expect(settings.voiceKeyMode == .rightOption)
        #expect(!settings.voiceFnTapModeEnabled)

        settings.beginOnboardingVoiceTrial(plan)
        settings.verifyOnboardingVoiceBinding(at: Date(timeIntervalSince1970: 2))
        #expect(settings.verifiedVoiceToolBinding?.validationState == .verified)
        #expect(settings.voiceKeyMode == .function)
        #expect(settings.voiceFnTapModeEnabled)

        let resumed = AppSettings(defaults: defaults)
        #expect(resumed.verifiedVoiceToolBinding?.tool == .typeless)
        #expect(resumed.voiceKeyMode == .function)
        #expect(resumed.voiceFnTapModeEnabled)
    }

    @Test func publicBuildOnlyOffersXiaomiRemote() {
        #if SAYALL_SIRI_REMOTE_ENABLED || SAYALL_CHROMECAST_ENABLED || SAYALL_MAC_REMOTE_ENABLED
        #expect(OnboardingBuildCapabilities.availableControlSources.contains(.xiaomiRemote))
        #else
        #expect(OnboardingBuildCapabilities.availableControlSources == [.xiaomiRemote])
        #endif
    }
}
