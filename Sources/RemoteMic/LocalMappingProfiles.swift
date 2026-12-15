import AppKit
import Combine
import SwiftUI

/// Public builds keep device-scoped overrides separate from the base mappings.
final class LocalMappingProfiles: ObservableObject {
    struct Profile: Identifiable, Codable, Equatable {
        let id: UUID
        var name: String
        var bindings: [UnifiedButtonBinding]
        var holds: [String: String]
        var applications: [String] = []
    }

    struct Scope: Codable, Equatable {
        let device: UUID?
        var profiles: [Profile] = []
        var manual: UUID?
        var automatic = false

        func active(for bundleID: String?) -> UUID? {
            guard automatic else { return manual }
            guard let bundleID else { return nil }
            return profiles.first { $0.applications.contains(bundleID) }?.id
        }
    }

    private static let key = "local.mappingProfiles.v1"
    private let defaults: UserDefaults
    private var activation: AnyCancellable?
    private var frontmost: String?
    private var scopes: [Scope] = []
    private(set) var readOnly = false
    var editingDevice: UUID?
    var onChange: ((UUID?) -> Void)?
    let changes = PassthroughSubject<Void, Never>()

    init(defaults: UserDefaults) {
        self.defaults = defaults
        reload()
    }

    @discardableResult
    func reload() -> Bool {
        let data = defaults.data(forKey: Self.key)
        let decoded = data.flatMap { try? JSONDecoder().decode([Scope].self, from: $0) }
        readOnly = defaults.object(forKey: Self.key) != nil && decoded == nil
        scopes = decoded ?? []
        objectWillChange.send()
        return !readOnly
    }

    func observeApplications() {
        let workspace = NSWorkspace.shared
        activate(workspace.frontmostApplication?.bundleIdentifier)
        activation = workspace.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.activate(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            }
    }

    func activate(_ bundleID: String?) {
        let previous = frontmost
        frontmost = bundleID
        for scope in scopes where scope.active(for: previous) != scope.active(for: bundleID) {
            notify(scope.device)
        }
    }

    private func notify(_ device: UUID?) {
        objectWillChange.send()
        onChange?(device)
        changes.send()
        AppLogger.shared.write("LOCAL PROFILE phase=updated active=\(active(device) != nil)")
    }

    func scope(_ device: UUID?) -> Scope {
        scopes.first { $0.device == device } ?? Scope(device: device)
    }

    func active(_ device: UUID?) -> UUID? { scope(device).active(for: frontmost) }

    func profile(_ id: UUID) -> Profile? {
        scopes.lazy.compactMap { $0.profiles.first { $0.id == id } }.first
    }

    @discardableResult
    func update(_ device: UUID?, _ change: (inout Scope) -> Void) -> Bool {
        guard !readOnly else { return false }
        var next = scope(device)
        change(&next)
        let candidate = scopes.filter { $0.device != device } + [next]
        guard let data = try? JSONEncoder().encode(candidate) else { return false }
        defaults.set(data, forKey: Self.key)
        scopes = candidate
        notify(device)
        return true
    }

    @discardableResult
    func edit(_ id: UUID, _ change: (inout Profile) -> Void) -> Bool {
        guard let scope = scopes.first(where: { $0.profiles.contains { $0.id == id } }),
              let index = scope.profiles.firstIndex(where: { $0.id == id }) else { return false }
        return update(scope.device) { change(&$0.profiles[index]) }
    }

    func create(name: String, source: UUID? = nil, bindings: [UnifiedButtonBinding] = [],
                holds: [String: String] = [:]) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = scope(editingDevice)
        guard !name.isEmpty, !current.profiles.contains(where: {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else { return nil }
        let copy = current.profiles.first { $0.id == source }
        guard source == nil || copy != nil else { return nil }
        let item = Profile(id: UUID(), name: name, bindings: copy?.bindings ?? bindings,
                           holds: copy?.holds ?? holds)
        return update(editingDevice) { $0.profiles.append(item) } ? item.id : nil
    }

    func remove(_ id: UUID) {
        guard let scope = scopes.first(where: { $0.profiles.contains { $0.id == id } }) else { return }
        update(scope.device) {
            $0.profiles.removeAll { $0.id == id }
            if $0.manual == id { $0.manual = nil }
        }
    }

    func assign(_ bundleID: String, to id: UUID?, device: UUID?) {
        guard !bundleID.isEmpty else { return }
        update(device) { scope in
            for index in scope.profiles.indices {
                scope.profiles[index].applications.removeAll { $0 == bundleID }
                if scope.profiles[index].id == id {
                    scope.profiles[index].applications.append(bundleID)
                }
            }
        }
    }

    func binding(_ id: UUID?, _ button: RemoteButton, _ trigger: ButtonTrigger) -> ConfiguredButtonAction? {
        guard let id else { return nil }
        return profile(id)?.bindings.first { $0.button == button && $0.trigger == trigger }?.configured
    }

    func write(_ action: ConfiguredButtonAction?, profile id: UUID,
               button: RemoteButton, trigger: ButtonTrigger) -> Bool {
        guard let scope = scopes.first(where: { $0.profiles.contains { $0.id == id } }) else { return false }
        return edit(id) {
            $0.bindings.removeAll { $0.button == button && $0.trigger == trigger }
            if let action {
                $0.bindings.append(.init(remoteProfileID: scope.device, button: button,
                                         trigger: trigger, configured: action))
            }
        }
    }
}

struct LocalProfilesView: View {
    @ObservedObject var store: LocalMappingProfiles
    let device: UUID?
    let remoteName: String?
    let choose: ((@escaping (String) -> Void) -> Void)?
    let edit: (UUID) -> Void
    @State private var pendingDelete: LocalMappingProfiles.Profile?
    @State private var name = ""
    @State private var creating = false
    @State private var invalidName = false
    @State private var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scope = store.scope(device)
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("local.profiles.title").font(.system(size: 23, weight: .bold))
                if let remoteName { Text(remoteName).foregroundStyle(.secondary) }
                Spacer()
                Button { creating = true } label: { Label("fox.new_plan", systemImage: "plus") }
                    .buttonStyle(FoxButton(prominent: true))
            }
            if store.readOnly { Text("local.storage.unreadable").foregroundStyle(.red) }
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    FoxTile(symbol: "macwindow.on.rectangle", color: .purple)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("local.profiles.automatic").font(.headline)
                        Text("local.profiles.fallback").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("fox.auto", isOn: Binding(get: { scope.automatic }, set: { value in
                        store.update(device) { $0.automatic = value }
                    })).labelsHidden().toggleStyle(.switch)
                }
                Divider()
                HStack {
                    Text("local.profiles.manual").fontWeight(.medium)
                    Spacer()
                    if scope.automatic {
                        if let id = store.active(device), let profile = store.profile(id) {
                            Text(profile.name).foregroundStyle(FoxStyle.accent)
                        } else { Text("button_mapping.base_profile").foregroundStyle(FoxStyle.accent) }
                    } else {
                        Picker("fox.manual", selection: Binding(get: { scope.manual }, set: { id in
                            store.update(device) { $0.manual = id }
                        })) {
                            Text("button_mapping.base_profile").tag(nil as UUID?)
                            ForEach(scope.profiles) { Text($0.name).tag(Optional($0.id)) }
                        }.labelsHidden().fixedSize()
                    }
                }
            }.foxPanel()
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(scope.profiles) { profile in profileRow(profile) }
                    Text("local.profiles.help").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }.padding(2)
            }
        }.padding(.horizontal, 30).padding(.vertical, 16).disabled(store.readOnly)
        .sheet(isPresented: $creating, onDismiss: { invalidName = false; name = "" }) {
            VStack(alignment: .leading, spacing: 15) {
                Text("fox.new_plan").font(.title2.bold())
                TextField("local.profiles.name", text: $name).textFieldStyle(.roundedBorder)
                if invalidName { Text("local.profiles.invalid").foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button("common.action.cancel") { creating = false }.keyboardShortcut(.cancelAction)
                    Button("local.profiles.new") {
                        store.editingDevice = device
                        guard let id = store.create(name: name) else { invalidName = true; return }
                        creating = false
                        edit(id)
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 380)
        }
        .onChange(of: device) { _ in
            pendingDelete = nil
            creating = false
        }
        .confirmationDialog("local.profiles.delete", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { item in
            Button("local.delete", role: .destructive) { store.remove(item.id) }
        }
    }

    private func profileRow(_ profile: LocalMappingProfiles.Profile) -> some View {
        let active = store.active(device) == profile.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                FoxTile(symbol: "square.3.layers.3d", color: active ? FoxStyle.orange : .secondary)
                Text(profile.name).font(.headline).lineLimit(1)
                if active {
                    Label("fox.active", systemImage: "checkmark").foregroundStyle(FoxStyle.accent).font(.caption)
                } else if !store.scope(device).automatic {
                    Button("fox.enable") { store.update(device) { $0.manual = profile.id } }.buttonStyle(.link)
                }
                Spacer()
                Button("local.profiles.edit") { edit(profile.id) }.buttonStyle(FoxButton())
                Button { choose? { store.assign($0, to: profile.id, device: device) } } label: {
                    Label("local.profiles.assign", systemImage: "plus")
                }.buttonStyle(FoxButton()).disabled(choose == nil)
                Button(role: .destructive) { pendingDelete = profile } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).help("local.delete")
            }
            if profile.applications.isEmpty {
                Text("fox.no_apps").foregroundStyle(.secondary).font(.callout)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148))]) {
                    ForEach(profile.applications, id: \.self) { bundle in
                        HStack {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 30, height: 30)
                                    .scaleEffect(hovered == bundle && !reduceMotion ? 1.15 : 1)
                                    .animation(.easeOut(duration: 0.14), value: hovered)
                                Text(url.deletingPathExtension().lastPathComponent)
                            } else { Text(bundle) }
                            Spacer()
                            Button { store.assign(bundle, to: nil, device: device) } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }.buttonStyle(.plain).help("local.profiles.unassign")
                        }.lineLimit(1).padding(8).background(FoxStyle.secondary, in: RoundedRectangle(cornerRadius: 10))
                            .onHover { hovered = $0 ? bundle : nil }.help(bundle)
                    }
                }
            }
        }.foxPanel(16)
    }
}
