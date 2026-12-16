import AppleRemoteHCIProtocol
import Darwin
import Foundation

/// System preferences only. Never open a device database, Bluetooth trace or app container.
struct LiveStore: FoxMicLiveStore {
    typealias Failure = FoxMicLiveSession.Failure
    private let domain = "com.apple.MobileBluetooth.debug" as CFString
    private let key = "HCITraces" as CFString
    private let directory = URL(fileURLWithPath: "/private/var/db/com.ifoxox.FoxMic.SiriRemote", isDirectory: true)

    private func journalURL() throws -> URL {
        guard geteuid() == 0, mkdir(directory.path, 0o700) == 0 || errno == EEXIST else { throw Failure.recovery }
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_uid == 0,
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0 else { throw Failure.recovery }
        return directory.appendingPathComponent("session.plist")
    }

    func load() throws -> FoxMicLiveJournal? {
        let url = try journalURL()
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw Failure.recovery
        }
        guard info.st_uid == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 4096 else {
            throw Failure.recovery
        }
        return try PropertyListDecoder().decode(FoxMicLiveJournal.self, from: Data(contentsOf: url))
    }

    func save(_ journal: FoxMicLiveJournal?) throws {
        let url = try journalURL()
        if let journal {
            try PropertyListEncoder().encode(journal).write(to: url, options: .atomic)
            let file = try FileHandle(forWritingTo: url)
            defer { try? file.close() }
            try file.synchronize()
        } else if unlink(url.path) != 0 && errno != ENOENT {
            throw Failure.recovery
        }
    }

    private func synchronize() throws {
        guard CFPreferencesSynchronize(domain, kCFPreferencesAnyUser, kCFPreferencesAnyHost) else {
            throw Failure.failed
        }
    }

    func read() throws -> [String: Any]? {
        try synchronize()
        guard let value = CFPreferencesCopyValue(key, domain, kCFPreferencesAnyUser, kCFPreferencesAnyHost)
        else { return nil }
        guard let settings = value as? [String: Any] else { throw Failure.invalid }
        return settings
    }

    func write(_ settings: [String: Any]?) throws {
        guard !CFPreferencesAppValueIsForced(key, domain) else { throw Failure.conflict }
        CFPreferencesSetValue(key, settings as NSDictionary?, domain, kCFPreferencesAnyUser, kCFPreferencesAnyHost)
        try synchronize()
    }

    func reload() throws {
        // Same reload notification as the public reference. Never terminate or
        // relaunch Bluetooth, and never accept a process name or signal via XPC.
        let notify = Process()
        notify.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        notify.arguments = ["-USR1", "-u", "root", "bluetoothd"]
        notify.environment = [:]
        notify.standardInput = FileHandle.nullDevice
        notify.standardOutput = FileHandle.nullDevice
        notify.standardError = FileHandle.nullDevice
        try notify.run()
        notify.waitUntilExit()
        guard notify.terminationReason == .exit, notify.terminationStatus == 0 else { throw Failure.failed }
    }
}
