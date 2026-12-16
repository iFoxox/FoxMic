import Foundation
import Security

/// No packet data or authorization tokens cross the service boundary.
public enum FoxMicHCI {
    public static let app = "com.ifoxox.FoxMic"
    public static let service = "com.ifoxox.FoxMic.SiriRemote"
    public static let right = "com.apple.PacketLogger.HCI"

    // Preauthorization can succeed without granting this zero-timeout right.
    // Only export an authorization after an actual, complete grant.
    public static let accessFlags: AuthorizationFlags = [.interactionAllowed, .extendRights]

    public static func requestAccess(_ authorization: AuthorizationRef) -> OSStatus {
        right.withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { pointer in
                var rights = AuthorizationRights(count: 1, items: pointer)
                var granted: UnsafeMutablePointer<AuthorizationRights>?
                let status = AuthorizationCopyRights(authorization, &rights, nil, accessFlags, &granted)
                defer { if let granted { AuthorizationFreeItemSet(granted) } }
                guard status == errAuthorizationSuccess else { return status }
                guard let granted, granted.pointee.count == 1,
                      let items = granted.pointee.items,
                      strcmp(items.pointee.name, name) == 0 else { return errAuthorizationDenied }
                return errAuthorizationSuccess
            }
        }
    }

    public static func requirement(for identifier: String) -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation),
                                            &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    }

    public static func strict(_ values: NSDictionary) -> Bool {
        func flag(_ key: String, _ expected: Bool, optional: Bool = false) -> Bool {
            guard let value = values[key] else { return optional }
            guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return false }
            return number.boolValue == expected
        }
        // macOS materializes omitted flags when serializing an authorization right.
        guard values["class"] as? String == "user", values["group"] as? String == "admin",
              flag("authenticate-user", true), flag("shared", false),
              flag("session-owner", false, optional: true),
              let timeout = values["timeout"] as? NSNumber, CFGetTypeID(timeout) != CFBooleanGetTypeID(),
              timeout.compare(0) == .orderedSame,
              values["rule"] == nil, values["mechanisms"] == nil else { return false }
        return true
    }

    public static func accepts(_ values: NSDictionary, client: String) -> Bool {
        guard let owner = values["identifier"] as? String, strict(values) else { return false }
        if client == app {
            guard owner == app || owner == service else { return false }
            guard let root = values["allow-root"] else { return true }
            return CFGetTypeID(root as CFTypeRef) == CFBooleanGetTypeID() && (root as? Bool) == false
        }
        return owner == client || (client == AppleRemoteHCIConstants.expectedClientIdentifier &&
            owner == AppleRemoteHCIConstants.machServiceName)
    }
}

/// A service session can clean up only the exact policy it just created.
/// Existing rules, including a rule left by a local build, are borrowed.
public struct FoxMicAuthorizationLease {
    private var owned: NSDictionary?
    public init() {}

    public mutating func adopt(_ rule: NSDictionary, created: Bool) -> Bool {
        guard FoxMicHCI.accepts(rule, client: FoxMicHCI.app) else { return false }
        if created {
            guard rule["identifier"] as? String == FoxMicHCI.service else { return false }
            owned = rule.copy() as? NSDictionary
        }
        return true
    }

    public mutating func restore(read: () throws -> NSDictionary?, remove: () -> Bool) -> Bool {
        guard let owned else { return true }
        do {
            if let current = try read() {
                guard owned.isEqual(current), remove() else { return false }
            }
            self.owned = nil
            return true
        } catch {
            return false
        }
    }
}
