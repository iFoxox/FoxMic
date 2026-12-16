import AppleRemoteHCIProtocol
import Darwin
import Foundation
import OSLog

/// Invoked from the administrator-approved, verified staging copy only.
/// The running XPC service never exposes installation or file operations.
enum LocalInstallation {
    typealias Pair = FoxMicLocalPair
    private static let log = Logger(subsystem: FoxMicHCI.service, category: "installation")
    private static let target = "system/" + Pair.label
    private static let binary = URL(fileURLWithPath: Pair.executable)
    private static let definition = URL(fileURLWithPath: Pair.plist)
    private enum Failure: Error { case unsafe, busy, registration }

    private static func protectedDirectory(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_uid == 0 && info.st_mode & S_IFMT == S_IFDIR
            && info.st_mode & 0o022 == 0
    }

    private static func absent(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) != 0 && errno == ENOENT
    }

    private static func launch(_ arguments: [String]) throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.environment = [:]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationReason == .exit && process.terminationStatus == 0
    }

    private static func unload() throws {
        guard try launch(["bootout", target]) else { throw Failure.registration }
        for _ in 0..<30 {
            if try !launch(["print", target]) { return }
            usleep(100_000)
        }
        throw Failure.busy
    }

    private static func replace(_ url: URL, with data: Data?, mode: mode_t) throws {
        if let data {
            try data.write(to: url, options: .atomic)
            guard chmod(url.path, mode) == 0 else { throw Failure.unsafe }
        } else if unlink(url.path) != 0 && errno != ENOENT {
            throw Failure.unsafe
        }
    }

    static func run(install: Bool, pair: Pair) throws {
        guard geteuid() == 0, Pair.runningCodeMatches(pair.helperRequirement),
              Pair.bundled() == pair, protectedDirectory("/Library"),
              protectedDirectory(binary.deletingLastPathComponent().path),
              protectedDirectory(definition.deletingLastPathComponent().path) else { throw Failure.unsafe }
        // Serialize maintenance across administrator prompts, including first install.
        let lock = open("/private/var/db/com.ifoxox.FoxMic.SiriRemote.lock",
                        O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw Failure.unsafe }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure.busy }
        let old = Pair.installed()
        let loaded = try launch(["print", target])
        guard old != nil || (install && absent(binary) && absent(definition) && !loaded),
              try LiveStore().load() == nil else { throw Failure.busy }
        let oldBinary = try old.map { _ in try Data(contentsOf: binary) }
        let oldDefinition = try old.map { _ in try Data(contentsOf: definition) }
        guard let staged = Bundle.main.executableURL, staged.lastPathComponent == "service",
              staged.deletingLastPathComponent().deletingLastPathComponent().path == "/private/var/db",
              protectedDirectory(staged.deletingLastPathComponent().path) else { throw Failure.unsafe }
        let bytes = install ? try Data(contentsOf: staged) : nil
        let plist = install ? try PropertyListSerialization.data(
            fromPropertyList: pair.definition, format: .binary, options: 0) : nil
        if loaded { try unload() }
        do {
            guard try LiveStore().load() == nil else { throw Failure.busy }
            try replace(binary, with: bytes, mode: 0o755)
            try replace(definition, with: plist, mode: 0o644)
            if install {
                // Recheck the actual protected copy before launchd can execute it.
                guard Pair.installed() == pair, Pair.bundled() == pair,
                      try launch(["bootstrap", "system", Pair.plist]) else { throw Failure.registration }
            }
            log.info("phase=maintenance result=complete installed=\(install)")
        } catch {
            log.error("phase=maintenance result=failed rollback=started")
            try replace(binary, with: oldBinary, mode: 0o755)
            try replace(definition, with: oldDefinition, mode: 0o644)
            if loaded {
                guard Pair.installed() == old, try launch(["bootstrap", "system", Pair.plist])
                else { throw Failure.registration }
            }
            log.info("phase=rollback result=restored")
            throw error
        }
    }
}
