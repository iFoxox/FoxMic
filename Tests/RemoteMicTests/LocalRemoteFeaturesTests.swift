import AppKit
import Testing
@testable import RemoteMic

@Suite("Local remote features")
struct LocalRemoteFeaturesTests {
    private func defaults() -> UserDefaults {
        TestUserDefaults(suiteName: "LocalRemote.\(UUID().uuidString)")!
    }

    @Test @MainActor func phrasesSurviveEditsAndDeleteAllAssignments() throws {
        let storage = defaults()
        let store = LocalPhrases(defaults: storage)
        let item = PhraseLibrary.Item(title: "测试", text: "One\n二")
        store.update {
            $0.items.append(item)
            $0.assignments["ok"] = item.id
            $0.assignments["left"] = item.id
        }
        let restored = LocalPhrases(defaults: storage)
        #expect(restored.library.item(.ok) == item)
        restored.update { $0.remove(item.id) }
        #expect(restored.library.item(.ok) == nil)
        #expect(restored.library.item(.left) == nil)
        #expect(restored.library.item(.right) != nil)
    }

    @Test func ownedPressConsumesRepeatsAndReleaseAfterClosing() {
        var router = PhraseButtonRouter()
        router.owner = "remote"
        let foreign = router.handle(.ok, phase: "press", source: "different")
        #expect(!foreign)
        #expect(!router.claims(.volumeUp, source: "remote"))
        let pressed = router.handle(.ok, phase: "press", source: "remote")
        #expect(pressed)
        #expect(router.owner == nil)
        let repeated = router.handle(.ok, phase: "press", source: "remote")
        let released = router.handle(.ok, phase: "release", source: "remote")
        #expect(repeated && released)
        #expect(!router.claims(.ok, source: "remote"))
        router.owner = "remote"
        let back = router.handle(.back, phase: "press", source: "remote")
        #expect(back)
        router.reset("remote")
        #expect(!router.claims(.back, source: "remote"))
    }

    @Test @MainActor func unreadableLocalDataCannotBeOverwritten() {
        let storage = defaults()
        let unknown = Data("future format".utf8)
        storage.set(unknown, forKey: "local.mappingProfiles.v1")
        storage.set(unknown, forKey: "local.phrases.v1")
        let store = LocalMappingProfiles(defaults: storage)
        let phrases = LocalPhrases(defaults: storage)
        #expect(store.readOnly && phrases.readOnly)
        #expect(store.create(name: "Work") == nil)
        phrases.update { $0 = .examples() }
        #expect(storage.data(forKey: "local.mappingProfiles.v1") == unknown)
        #expect(storage.data(forKey: "local.phrases.v1") == unknown)
    }

    @Test @MainActor func automaticMatchingAndManualFallbackAreDeviceScoped() throws {
        let storage = defaults()
        let device = UUID()
        let store = LocalMappingProfiles(defaults: storage)
        store.editingDevice = device
        let original = try #require(store.create(name: "A"))
        let other = try #require(store.create(name: "B"))
        #expect(store.create(name: " a ") == nil)
        store.update(device) { $0.manual = other }
        store.assign("com.example.app", to: original, device: device)
        store.activate("com.example.app")
        #expect(store.active(device) == other)
        store.update(device) { $0.automatic = true }
        #expect(store.active(device) == original)
        #expect(store.active(nil) == nil)
        var cancelled: [UUID?] = []
        store.onChange = { cancelled.append($0) }
        store.activate("com.example.another")
        #expect(store.active(device) == nil)
        #expect(cancelled == [device])
        store.assign("com.example.app", to: other, device: device)
        #expect(store.profile(original)?.applications.isEmpty == true)
        let restored = LocalMappingProfiles(defaults: storage)
        restored.activate("com.example.app")
        #expect(restored.active(device) == other)
        restored.remove(other)
        #expect(restored.active(device) == nil)
        #expect(restored.scope(device).manual == nil)
    }

    #if !canImport(SayAllButtonProfiles)
    @Test @MainActor func selectedShortcutReachesActionResolverAndRespectsBaseSwitch() throws {
        let storage = defaults()
        let settings = AppSettings(defaults: storage)
        let store = LocalMappingProfiles(defaults: storage)
        let device = settings.selectedRemoteProfileID
        store.editingDevice = device
        let id = try #require(store.create(name: "Edit"))
        let shortcut = CustomKeyboardShortcut(keyCode: 8, modifierFlags: .command, keyLabel: "C")
        let binding = ConfiguredButtonAction(action: .customShortcut, shortcut: shortcut)
        #expect(store.write(binding, profile: id, button: .ok, trigger: .doubleClick))
        store.update(device) { $0.manual = id }
        let integration = MacroFeatureIntegration()
        integration.attachBindings(to: settings) { _ in }
        settings.customMappingEnabled = true
        #expect(settings.configuredAction(for: .ok, trigger: .doubleClick) == binding)
        #expect(settings.configuredAction(for: .ok, trigger: .doubleClick, profileID: UUID()) != binding)
        settings.customMappingEnabled = false
        #expect(settings.configuredAction(for: .ok, trigger: .doubleClick) != binding)
    }
    #endif
}
