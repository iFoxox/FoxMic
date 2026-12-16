import Foundation
import Security

/// No packet data or authorization tokens cross the service boundary.
public enum FoxMicHCI {
    public static let app = "com.ifoxox.FoxMic"
    public static let service = "com.ifoxox.FoxMic.SiriRemote"
    public static let right = "com.apple.PacketLogger.HCI"

    // Apple's open-source AuthorizationPriv.h calls this kAuthorizationFlagLeastPrivileged.
    // It scopes the reference to the approved right instead of a general user
    // credential. The public SDK doesn't name the option. Verify actual retention
    // without interaction before exporting, including on systems that ignore it.
    public static let voiceSessionFlags = AuthorizationFlags(rawValue: 1 << 5)
    public static let accessFlags: AuthorizationFlags = [.interactionAllowed, .extendRights]

    public static func prompt(language: String = Locale.preferredLanguages.first ?? "en") -> String {
        language.hasPrefix("zh")
            ? "允许狐麦接收 Siri Remote 的蓝牙音频。"
            : "Allow FoxMic to receive Bluetooth audio from your Siri Remote."
    }

    public enum AccessResult: Equatable {
        case granted
        case denied(OSStatus)
        case notRetained(OSStatus)
    }

    public static func requestAccess(_ authorization: AuthorizationRef) -> AccessResult {
        checkedAccess { environment, flags in
            copyVoiceRight(authorization, environment: environment, flags: flags)
        }
    }

    static func checkedAccess(
        text: String = prompt(),
        copy: (UnsafePointer<AuthorizationEnvironment>?, AuthorizationFlags) -> OSStatus
    ) -> AccessResult {
        let status = withPrompt(text) { copy($0, accessFlags) }
        guard status == errAuthorizationSuccess else { return .denied(status) }
        // No interaction, extension or preauthorization on the second check.
        let verification = copy(nil, [])
        return verification == errAuthorizationSuccess ? .granted : .notRetained(verification)
    }

    private static func withPrompt(
        _ text: String, perform: (UnsafePointer<AuthorizationEnvironment>) -> OSStatus
    ) -> OSStatus {
        var bytes = text.utf8CString
        return kAuthorizationEnvironmentPrompt.withCString { name in
            bytes.withUnsafeMutableBufferPointer { buffer in
                var item = AuthorizationItem(
                    name: name, valueLength: buffer.count - 1, value: buffer.baseAddress, flags: 0
                )
                return withUnsafeMutablePointer(to: &item) { pointer in
                    var environment = AuthorizationEnvironment(count: 1, items: pointer)
                    return perform(&environment)
                }
            }
        }
    }

    private static func copyVoiceRight(
        _ authorization: AuthorizationRef,
        environment: UnsafePointer<AuthorizationEnvironment>?,
        flags: AuthorizationFlags
    ) -> OSStatus {
        right.withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { pointer in
                var rights = AuthorizationRights(count: 1, items: pointer)
                var granted: UnsafeMutablePointer<AuthorizationRights>?
                let status = AuthorizationCopyRights(authorization, &rights, environment, flags, &granted)
                defer { if let granted { AuthorizationFreeItemSet(granted) } }
                guard status == errAuthorizationSuccess else { return status }
                guard let granted, granted.pointee.count == 1,
                      let items = granted.pointee.items,
                      items.pointee.flags == 0,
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
