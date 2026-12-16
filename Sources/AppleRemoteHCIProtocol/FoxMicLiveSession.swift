import Foundation

/// Fixed per-service operations. The caller cannot supply settings, paths or commands.
@objc public protocol FoxMicLiveServiceProtocol {
    func prepareConfiguration(reply: @escaping (Bool, String) -> Void)
    func activateLiveSession(reply: @escaping (Bool, String) -> Void)
    func releaseConfiguration(reply: @escaping (Bool, String) -> Void)
}

/// The journal contains only the previous states of switches this lease changed.
/// Keep the capture process, authentication and audio out of the privileged service.
public struct FoxMicLiveJournal: Codable, Equatable {
    public enum Field: String, Codable, CaseIterable {
        case stack = "StackDebugEnabled"
        case live = "HCILiveTraces"
    }
    public enum Previous: String, Codable { case absent, disabled }
    let version: Int
    let hadDictionary: Bool
    let previous: [Field: Previous]
}

public protocol FoxMicLiveStore {
    func load() throws -> FoxMicLiveJournal?
    func save(_ journal: FoxMicLiveJournal?) throws
    func read() throws -> [String: Any]?
    func write(_ settings: [String: Any]?) throws
    func reload() throws
}

/// Called only on the service's serial queue. No session changes a shared right.
public final class FoxMicLiveSession {
    public enum Failure: String, Error {
        case invalid = "hci_configuration_invalid"
        case conflict = "hci_configuration_conflict"
        case failed = "hci_configuration_failed"
        case recovery = "hci_restore_failed"
    }
    private let store: FoxMicLiveStore
    public private(set) var active = false

    public init(store: FoxMicLiveStore) { self.store = store }

    private static func boolean(_ value: Any) throws -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID()
        else { throw Failure.invalid }
        return number.boolValue
    }

    private static func equal(_ lhs: [String: Any]?, _ rhs: [String: Any]?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case (let a?, let b?): return (a as NSDictionary).isEqual(b as NSDictionary)
        default: return false
        }
    }

    public func activate() throws {
        guard !active else { return }
        guard try store.load() == nil else { throw Failure.recovery }
        let original = try store.read()
        var settings = original ?? [:]
        // Never enable file, HID or raw-audio recording, or relax authentication.
        // Refuse to activate a broader diagnostic configuration left by another tool.
        for key in ["HCIFileTraces", "HIDTrace", "RawAudioTrace", "HCISkipAuth"] {
            if let existing = settings[key], try Self.boolean(existing) { throw Failure.conflict }
        }
        var previous: [FoxMicLiveJournal.Field: FoxMicLiveJournal.Previous] = [:]
        for field in FoxMicLiveJournal.Field.allCases {
            if let value = settings[field.rawValue] {
                if try Self.boolean(value) { continue }
                previous[field] = .disabled
            } else {
                previous[field] = .absent
            }
            settings[field.rawValue] = true
        }
        if !previous.isEmpty {
            let journal = FoxMicLiveJournal(version: 1, hadDictionary: original != nil, previous: previous)
            try store.save(journal)
            guard Self.equal(try store.read(), original) else {
                try store.save(nil)
                throw Failure.conflict
            }
            do {
                try store.write(settings)
                guard Self.equal(try store.read(), settings) else { throw Failure.failed }
                try store.reload()
            } catch {
                do { try restore() } catch { throw Failure.recovery }
                throw error
            }
        }
        active = true
    }

    public func restore() throws {
        active = false
        guard let journal = try store.load() else { return }
        guard journal.version == 1, !journal.previous.isEmpty else { throw Failure.recovery }
        let current = try store.read()
        if var merged = current {
            for (field, prior) in journal.previous {
                guard let value = merged[field.rawValue], try Self.boolean(value) else { continue }
                switch prior {
                case .disabled: merged[field.rawValue] = false
                case .absent: merged.removeValue(forKey: field.rawValue)
                }
            }
            let target = merged.isEmpty && !journal.hadDictionary ? nil : merged
            if !Self.equal(current, target) {
                guard Self.equal(try store.read(), current) else { throw Failure.conflict }
                try store.write(target)
                guard Self.equal(try store.read(), target) else { throw Failure.recovery }
            }
        }
        // A previous process may have persisted the rollback and died before reload.
        try store.reload()
        try store.save(nil)
    }
}
