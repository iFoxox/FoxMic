import AppleRemoteHCIProtocol
import Foundation
import Security
import OSLog

private let log = Logger(subsystem: FoxMicHCI.service, category: "authorization")

/// Only manage a strict, temporary right. Never grant access, replace an existing
/// rule, change bluetoothd settings, receive packets, or accept paths from clients.
private final class Session: NSObject, AppleRemoteHCIServiceProtocol {
    private static let queue = DispatchQueue(label: FoxMicHCI.service)
    private static weak var holder: Session?
    private var closed = false
    private var lease = FoxMicAuthorizationLease()

    func prepareConfiguration(reply: @escaping (Bool, String) -> Void) {
        Self.queue.sync {
            guard !closed, Self.holder == nil || Self.holder === self else {
                return reply(false, "hci_service_busy")
            }
            if Self.holder === self { return reply(true, "ready") }
            var created = false
            var current: CFDictionary?
            let status = AuthorizationRightGet(FoxMicHCI.right, &current)
            if status == errAuthorizationDenied {
                var auth: AuthorizationRef?
                guard AuthorizationCreate(nil, nil, [], &auth) == errAuthorizationSuccess,
                      let auth else { return reply(false, "authorization_create_failed") }
                defer { AuthorizationFree(auth, [.destroyRights]) }
                let policy: NSDictionary = [
                    "class": "user", "group": "admin", "authenticate-user": true,
                    "shared": false, "timeout": 0, "allow-root": false,
                    "identifier": FoxMicHCI.service
                ]
                guard AuthorizationRightSet(auth, FoxMicHCI.right, policy, nil, nil, nil) == errAuthorizationSuccess else {
                    return reply(false, "authorization_rule_registration_failed")
                }
                created = true
                current = nil
                guard AuthorizationRightGet(FoxMicHCI.right, &current) == errAuthorizationSuccess else {
                    return reply(false, "authorization_rule_lookup_failed")
                }
            } else if status != errAuthorizationSuccess {
                return reply(false, "authorization_rule_lookup_failed")
            }
            guard let current, lease.adopt(current as NSDictionary, created: created) else {
                return reply(false, "authorization_rule_conflict")
            }
            Self.holder = self
            log.info("prepare result=ready created=\(created)")
            reply(true, "ready")
        }
    }

    private func restore() -> Bool {
        lease.restore {
            var value: CFDictionary?
            let status = AuthorizationRightGet(FoxMicHCI.right, &value)
            if status == errAuthorizationDenied { return nil }
            guard status == errAuthorizationSuccess, let value else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            }
            return value as NSDictionary
        } remove: {
            var auth: AuthorizationRef?
            guard AuthorizationCreate(nil, nil, [], &auth) == errAuthorizationSuccess, let auth else { return false }
            defer { AuthorizationFree(auth, [.destroyRights]) }
            return AuthorizationRightRemove(auth, FoxMicHCI.right) == errAuthorizationSuccess
        }
    }

    func sealAuthorizationRight(reply: @escaping (Bool, String) -> Void) {
        Self.queue.sync {
            let ok = !closed && Self.holder === self && restore()
            reply(ok, ok ? "sealed" : "authorization_restore_failed")
        }
    }

    func releaseConfiguration(reply: @escaping (Bool, String) -> Void) {
        Self.queue.sync {
            closed = true
            let ok = restore()
            if Self.holder === self { Self.holder = nil }
            if !ok { log.error("restore result=failed") }
            reply(ok, ok ? "released" : "authorization_restore_failed")
        }
    }

    func close() { releaseConfiguration { _, _ in } }
}

private final class Listener: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier != 0 else { return false }
        let session = Session()
        connection.exportedInterface = NSXPCInterface(with: AppleRemoteHCIServiceProtocol.self)
        connection.exportedObject = session
        connection.interruptionHandler = { session.close() }
        connection.invalidationHandler = { session.close() }
        connection.resume()
        return true
    }
}

guard geteuid() == 0, let requirement = FoxMicHCI.requirement(for: FoxMicHCI.app) else { exit(1) }
private let delegate = Listener()
private let listener = NSXPCListener(machServiceName: FoxMicHCI.service)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = delegate
listener.resume()
dispatchMain()
