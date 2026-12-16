import AppleRemoteHCIProtocol
import Foundation
import OSLog
import SystemConfiguration

private let log = Logger(subsystem: FoxMicHCI.service, category: "live")

/// One signed, foreground user per lease. The daemon never receives packets,
/// external authorization forms, preference names or executable paths.
private final class Session: NSObject, FoxMicLiveServiceProtocol {
    static let queue = DispatchQueue(label: FoxMicHCI.service)
    private static let live = FoxMicLiveSession(store: LiveStore())
    private static weak var holder: Session?
    private var closed = false
    private let uid: uid_t
    private let id = UInt32.random(in: 1...UInt32.max)
    private var consoleCheck: DispatchSourceTimer?
    weak var connection: NSXPCConnection?

    init(uid: uid_t) { self.uid = uid }

    static func consoleUser(_ uid: uid_t) -> Bool {
        var current: uid_t = 0
        return uid != 0 && SCDynamicStoreCopyConsoleUser(nil, &current, nil) != nil && uid == current
    }

    @discardableResult
    static func recover(attempt: Int = 0) -> Bool {
        guard holder == nil else { return false }
        do {
            try live.restore()
            log.info("phase=recovery result=clean attempt=\(attempt)")
            return true
        } catch {
            log.error("phase=recovery result=failed attempt=\(attempt)")
            if attempt < 3 {
                queue.asyncAfter(deadline: .now() + 5) { recover(attempt: attempt + 1) }
            }
            return false
        }
    }

    func prepareConfiguration(reply: @escaping (Bool, String) -> Void) {
        Self.queue.sync {
            guard !closed, Self.consoleUser(uid) else { return reply(false, "hci_session_closed") }
            if Self.holder === self { return reply(true, "prepared") }
            guard Self.holder == nil else { return reply(false, "hci_service_busy") }
            guard Self.recover() else { return reply(false, "hci_restore_failed") }
            Self.holder = self
            let timer = DispatchSource.makeTimerSource(queue: Self.queue)
            timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
            timer.setEventHandler { [weak self] in
                guard let self, Self.holder === self, !Self.consoleUser(self.uid) else { return }
                self.endSession()
                self.connection?.invalidate()
            }
            consoleCheck = timer
            timer.resume()
            log.info("session=\(self.id) phase=prepare result=reserved")
            reply(true, "prepared")
        }
    }

    func activateLiveSession(reply: @escaping (Bool, String) -> Void) {
        Self.queue.sync {
            guard !closed, Self.holder === self, Self.consoleUser(uid) else {
                return reply(false, "hci_session_closed")
            }
            do {
                try Self.live.activate()
                log.info("session=\(self.id) phase=activate result=configured")
                reply(true, "configured")
            } catch {
                let reason = (error as? FoxMicLiveSession.Failure) ?? .failed
                log.error("session=\(self.id) phase=activate result=failed reason=\(reason.rawValue, privacy: .public)")
                reply(false, reason.rawValue)
            }
        }
    }

    @discardableResult
    private func endSession() -> Bool {
        closed = true
        consoleCheck?.cancel()
        consoleCheck = nil
        guard Self.holder === self else { return false }
        Self.holder = nil
        let ok = Self.recover()
        log.info("session=\(self.id) phase=release restored=\(ok)")
        return ok
    }

    func releaseConfiguration(reply: @escaping (Bool, String) -> Void) {
        let ok = Self.queue.sync { endSession() }
        reply(ok, ok ? "released" : "hci_restore_failed")
    }

    func close() { Self.queue.async { self.endSession() } }

    static func shutdown() -> Never {
        holder = nil
        exit(recover(attempt: 3) ? 0 : 1)
    }
}

private final class Listener: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard Session.consoleUser(connection.effectiveUserIdentifier) else { return false }
        let session = Session(uid: connection.effectiveUserIdentifier)
        session.connection = connection
        connection.exportedInterface = NSXPCInterface(with: FoxMicLiveServiceProtocol.self)
        connection.exportedObject = session
        connection.interruptionHandler = { session.close() }
        connection.invalidationHandler = { session.close() }
        connection.resume()
        return true
    }
}

guard geteuid() == 0 else { exit(1) }
umask(0o077)
private let arguments = CommandLine.arguments
private let requirement: String
private let serviceName: String
if arguments.count == 1, let team = FoxMicHCI.requirement(for: FoxMicHCI.app) {
    requirement = team
    serviceName = FoxMicHCI.service
} else if arguments.count == 4, ["--install-local", "--remove-local"].contains(arguments[1]),
          let pair = FoxMicLocalPair(client: arguments[2], helper: arguments[3]) {
    do {
        try LocalInstallation.run(install: arguments[1] == "--install-local", pair: pair)
        exit(0)
    } catch {
        log.error("phase=maintenance result=refused")
        exit(1)
    }
} else if arguments.count == 3, arguments[0] == FoxMicLocalPair.executable,
          let pair = FoxMicLocalPair(client: arguments[1], helper: arguments[2]),
          FoxMicLocalPair.installed() == pair, FoxMicLocalPair.runningCodeMatches(pair.helperRequirement) {
    requirement = pair.clientRequirement
    serviceName = FoxMicLocalPair.label
} else { exit(1) }
signal(SIGTERM, SIG_IGN)
private let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: Session.queue)
termination.setEventHandler { Session.shutdown() }
termination.resume()
Session.queue.sync { _ = Session.recover() }
private let delegate = Listener()
private let listener = NSXPCListener(machServiceName: serviceName)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = delegate
listener.resume()
dispatchMain()
