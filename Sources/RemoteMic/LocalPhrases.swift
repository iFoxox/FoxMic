import AppKit
import SwiftUI

struct PhraseLibrary: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id = UUID()
        var title: String
        var text: String
    }

    static let keys: [RemoteButton] = [.up, .left, .ok, .right, .down]
    var items: [Item] = []
    var assignments: [String: UUID] = [:]

    func item(_ button: RemoteButton) -> Item? {
        items.first { $0.id == assignments[button.rawValue] }
    }

    mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        assignments = assignments.filter { $0.value != id }
    }

    static func examples() -> Self {
        var library = Self()
        for key in keys {
            let title = NSLocalizedString("local.phrases.\(key.rawValue)",
                                          bundle: RemoteMicResourceBundle.mainOrDevelopment, comment: "")
            let item = Item(title: title, text: title)
            library.items.append(item)
            library.assignments[key.rawValue] = item.id
        }
        return library
    }
}

struct PhraseButtonRouter {
    var owner: String?
    private var held: [String: Set<RemoteButton>] = [:]

    func claims(_ button: RemoteButton, source: String) -> Bool {
        held[source]?.contains(button) == true ||
            (owner == source && (button == .back || PhraseLibrary.keys.contains(button)))
    }

    mutating func handle(_ button: RemoteButton, phase: String, source: String) -> Bool {
        guard claims(button, source: source) else { return false }
        if phase == "press" {
            guard held[source, default: []].insert(button).inserted else { return true }
            owner = nil
        } else if phase == "release" {
            held[source]?.remove(button)
        }
        return true
    }

    mutating func reset(_ source: String) {
        held.removeValue(forKey: source)
        if owner == source { owner = nil }
    }
}

enum PhraseInsertion {
    static func insert(_ text: String, target: pid_t) -> Bool {
        guard !text.isEmpty, AXIsProcessTrusted(), !SecureInputMonitor.isEnabled(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == target else { return false }
        let app = AXUIElementCreateApplication(target)
        func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
            return value
        }
        guard let focused = read(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let field = focused as! AXUIElement
        guard let role = read(field, kAXRoleAttribute) as? String,
              [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              read(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              read(field, kAXEnabledAttribute) as? Bool != false else { return false }
        let labels = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
                      kAXIdentifierAttribute].compactMap { read(field, $0) as? String }.joined().lowercased()
        guard !["password", "token", "secret", "api key", "密码", "密钥", "令牌"].contains(where: labels.contains)
        else { return false }
        var writable = DarwinBoolean(false)
        let selected = kAXSelectedTextAttribute as CFString
        guard AXUIElementIsAttributeSettable(field, selected, &writable) == .success,
              writable.boolValue, !SecureInputMonitor.isEnabled(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == target,
              let current = read(app, kAXFocusedUIElementAttribute), CFEqual(current, field)
        else { return false }
        return AXUIElementSetAttributeValue(field, selected, text as CFString) == .success
    }
}

@MainActor
final class LocalPhrases: ObservableObject {
    private static let key = "local.phrases.v1"
    private let defaults: UserDefaults
    @Published private(set) var library: PhraseLibrary
    private(set) var readOnly = false
    private var router = PhraseButtonRouter()
    private var panel: NSPanel?
    private var target: pid_t?
    private var timeout: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if defaults.object(forKey: Self.key) == nil {
            library = .examples()
        } else if let data = defaults.data(forKey: Self.key),
                  let saved = try? JSONDecoder().decode(PhraseLibrary.self, from: data) {
            library = saved
        } else {
            library = .init()
            readOnly = true
        }
    }

    func update(_ change: (inout PhraseLibrary) -> Void) {
        guard !readOnly else { return }
        var next = library
        change(&next)
        guard let data = try? JSONEncoder().encode(next) else { return }
        defaults.set(data, forKey: Self.key)
        library = next
    }

    func open(source: String, preview: Bool = false) -> Bool {
        if panel != nil { close(); return true }
        target = preview ? nil : NSWorkspace.shared.frontmostApplication?.processIdentifier
        router.owner = preview ? nil : source
        let view = VStack(spacing: 10) {
            HStack {
                Text(preview ? "local.phrases.preview" : "local.phrases.hint")
                Spacer()
                Button { [weak self] in self?.close() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
            }
            PhrasePad(library: library, selection: nil) { [weak self] key in
                self?.choose(key)
            }
        }.padding(16).frame(width: 300).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        present(view, seconds: 15)
        AppLogger.shared.write("LOCAL PHRASES phase=opened preview=\(preview)")
        return true
    }

    private func present<V: View>(_ view: V, seconds: UInt64) {
        let content = NSHostingView(rootView: view)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = content
        panel.center()
        panel.orderFrontRegardless()
        self.panel = panel
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if !Task.isCancelled { self?.close() }
        }
    }

    func claims(_ raw: String, source: String) -> Bool {
        guard let key = RemoteButton(rawValue: raw) else { return false }
        return router.claims(key, source: source)
    }

    func handle(_ raw: String, phase: String, source: String) -> Bool {
        guard let key = RemoteButton(rawValue: raw) else { return false }
        let previous = router.owner
        let handled = router.handle(key, phase: phase, source: source)
        if previous != nil, router.owner == nil { choose(key) }
        return handled
    }

    private func choose(_ key: RemoteButton) {
        let pid = target
        close()
        guard key != .back, let pid else { return }
        let success = library.item(key).map { PhraseInsertion.insert($0.text, target: pid) } ?? false
        AppLogger.shared.write("LOCAL PHRASES phase=insert success=\(success)")
        if !success {
            present(Text("local.phrases.failed").padding().frame(width: 300)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)), seconds: 4)
        }
    }

    func reset(_ source: String) {
        if router.owner == source { close() }
        router.reset(source)
    }

    func close() {
        timeout?.cancel()
        panel?.orderOut(nil)
        panel = nil
        target = nil
        router.owner = nil
    }
}

private struct PhrasePad: View {
    let library: PhraseLibrary
    let selection: RemoteButton?
    let choose: (RemoteButton) -> Void

    var body: some View {
        VStack(spacing: 6) {
            key(.up, "↑")
            HStack(spacing: 4) {
                key(.left, "←")
                key(.ok, "OK")
                key(.right, "→")
            }
            key(.down, "↓")
        }
        .frame(width: 264, height: 264)
        .background(Color.black.opacity(0.88), in: Circle())
    }

    private func key(_ button: RemoteButton, _ label: String) -> some View {
        Button { choose(button) } label: {
            VStack(spacing: 4) {
                Text(label).font(.headline)
                Text(library.item(button)?.title ?? "—").lineLimit(2)
            }
            .frame(width: 78, height: 68)
            .background(selection == button ? Color.accentColor : Color.white.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).foregroundStyle(.white)
    }
}

struct LocalPhraseEditor: View {
    @ObservedObject var store: LocalPhrases
    let onReturn: () -> Void
    @EnvironmentObject private var localization: LocalizationStore
    @State private var draft = PhraseLibrary.Item(title: "", text: "")
    @State private var editing = false
    @State private var confirming = false
    @State private var search = ""
    @State private var assigned = false
    @State private var copied: UUID?

    private var filtered: [PhraseLibrary.Item] {
        store.library.items.filter { item in
            (!assigned || store.library.assignments.values.contains(item.id)) &&
            (search.isEmpty || item.title.localizedCaseInsensitiveContains(search)
                || item.text.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("common_phrases.title").font(.system(size: 23, weight: .bold))
                Spacer()
                Button { _ = store.open(source: "settings_example", preview: true) } label: {
                    Label("fox.preview", systemImage: "eye")
                }.buttonStyle(FoxButton())
                Button {
                    draft = .init(title: "", text: "")
                    editing = true
                } label: { Label("local.phrases.new", systemImage: "plus") }
                    .buttonStyle(FoxButton(prominent: true)).disabled(store.readOnly)
            }
            if store.readOnly { Text("local.storage.unreadable").foregroundStyle(.red) }
            HStack(spacing: 14) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("fox.phrases_search", text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                    }
                }.padding(11).background(FoxStyle.secondary, in: RoundedRectangle(cornerRadius: 10))
                Picker("", selection: $assigned) {
                    Text("fox.all").tag(false)
                    Text("fox.assigned").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
            }
            ScrollView {
                if filtered.isEmpty {
                    Label("fox.no_match", systemImage: "text.bubble").foregroundStyle(.secondary).padding(40)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 306), spacing: 14)], spacing: 14) {
                    ForEach(filtered) { item in card(item) }
                }.padding(2)
            }
            Button(action: onReturn) { Label("button_mapping.page.title", systemImage: "keyboard") }
                .buttonStyle(.plain).foregroundStyle(FoxStyle.accent)
        }.padding(.horizontal, 30).padding(.vertical, 16)
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 14) {
                Text("common_phrases.editor").font(.title2.bold())
                TextField("local.phrases.title", text: $draft.title).textFieldStyle(.roundedBorder)
                TextEditor(text: $draft.text).padding(8).frame(height: 140)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(FoxStyle.border))
                HStack {
                    Spacer()
                    Button("common.action.cancel") { editing = false }.keyboardShortcut(.cancelAction)
                    Button("fox.save") {
                        store.update { library in
                            if let index = library.items.firstIndex(where: { $0.id == draft.id }) {
                                library.items[index] = draft
                            } else { library.items.insert(draft, at: 0) }
                        }
                        editing = false
                        search = ""
                        assigned = false
                    }.keyboardShortcut(.defaultAction)
                    .disabled([draft.title, draft.text].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                }
            }.padding(24).frame(width: 424)
        }
        .confirmationDialog("local.phrases.delete", isPresented: $confirming) {
            Button("local.delete", role: .destructive) { store.update { $0.remove(draft.id) } }
        }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func card(_ item: PhraseLibrary.Item) -> some View {
        let keys = PhraseLibrary.keys.filter { store.library.item($0)?.id == item.id }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "quote.opening").foregroundStyle(FoxStyle.accent)
                Text(item.title).font(.headline).lineLimit(1)
                Spacer()
                Menu {
                    Button("fox.edit") { draft = item; editing = true }
                    if let index = store.library.items.firstIndex(where: { $0.id == item.id }) {
                        Button("common_phrases.move_up") { store.update { $0.items.swapAt(index, index - 1) } }
                            .disabled(index == 0)
                        Button("common_phrases.move_down") { store.update { $0.items.swapAt(index, index + 1) } }
                            .disabled(index + 1 == store.library.items.count)
                    }
                    Divider()
                    Button("local.delete", role: .destructive) { draft = item; confirming = true }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(store.readOnly)
            }
            Text(item.text).lineLimit(2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading).help(item.text)
            HStack {
                Menu {
                    ForEach(PhraseLibrary.keys, id: \.rawValue) { key in
                        Button {
                            store.update { $0.assignments[key.rawValue] = keys.contains(key) ? nil : item.id }
                        } label: {
                            Label(key.displayName(using: localization), systemImage: keys.contains(key) ? "checkmark" : key.systemImage)
                        }
                    }
                } label: {
                    if keys.isEmpty { Label("fox.bind", systemImage: "plus.circle") }
                    else {
                        HStack { ForEach(keys, id: \.rawValue) { Image(systemName: $0.systemImage) } }
                    }
                }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(FoxStyle.accent).disabled(store.readOnly)
                Spacer()
                Button { draft = item; editing = true } label: { Image(systemName: "pencil") }
                    .disabled(store.readOnly).help("fox.edit")
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.text, forType: .string)
                    copied = item.id
                } label: { Image(systemName: copied == item.id ? "checkmark" : "doc.on.doc") }.help("fox.copy")
            }.buttonStyle(.plain)
        }.foxPanel(17)
    }
}
