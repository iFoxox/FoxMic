import Foundation
import Security

/// An administrator authorizes exactly one local app/helper pair. No Team ID
/// requirement is replaced in the distribution build.
public struct FoxMicLocalPair: Equatable, Sendable {
    public static let label = FoxMicHCI.service + ".Local"
    public static let appPath = "/Applications/FoxMic.app"
    public static let embedded = appPath + "/Contents/Helpers/FoxMicSiriService"
    public static let executable = "/Library/PrivilegedHelperTools/" + label
    public static let plist = "/Library/LaunchDaemons/" + label + ".plist"
    public let clientHash: String
    public let helperHash: String

    public init?(client: String, helper: String) {
        guard client != helper, [client, helper].allSatisfy({
            $0.utf8.count == 40 && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }) else { return nil }
        clientHash = client
        helperHash = helper
    }

    public var clientRequirement: String {
        "identifier \"\(FoxMicHCI.app)\" and cdhash H\"\(clientHash)\""
    }
    public var helperRequirement: String {
        "identifier \"\(FoxMicHCI.service)\" and cdhash H\"\(helperHash)\""
    }

    /// All paths and actions are fixed. Only the validated lower-case hashes vary.
    /// Never execute the copy inside a user-writable app with administrator privileges.
    public func maintenanceCommand(install: Bool) -> String {
        let action = install ? "--install-local" : "--remove-local"
        return """
        set -eu
        umask 077
        stage=$(/usr/bin/mktemp -d /private/var/db/foxmic.XXXXXXXX)
        trap '/bin/rm -f "$stage/service"; /bin/rmdir "$stage"' EXIT
        /usr/bin/install -o root -g wheel -m 0700 '\(Self.embedded)' "$stage/service"
        /usr/bin/codesign --verify --strict --all-architectures -R='\(helperRequirement)' "$stage/service"
        /usr/bin/codesign --verify --strict --deep -R='\(clientRequirement)' '\(Self.appPath)'
        "$stage/service" \(action) \(clientHash) \(helperHash)
        """
    }
    public var definition: NSDictionary {
        [
            "Label": Self.label,
            "ProgramArguments": [Self.executable, clientHash, helperHash],
            "MachServices": [Self.label: true],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ThrottleInterval": 15,
        ]
    }

    public static func pair(from definition: NSDictionary) -> Self? {
        guard let args = definition["ProgramArguments"] as? [String], args.count == 3,
              let pair = Self(client: args[1], helper: args[2]),
              definition.isEqual(pair.definition) else { return nil }
        return pair
    }

    private static func localHash(at path: String, identifier: String) -> String? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, [], nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any],
              values[kSecCodeInfoIdentifier as String] as? String == identifier,
              values[kSecCodeInfoTeamIdentifier as String] == nil,
              let flags = values[kSecCodeInfoFlags as String] as? UInt32,
              SecCodeSignatureFlags(rawValue: flags).isSuperset(of: [.adhoc, .runtime]),
              let hash = values[kSecCodeInfoUnique as String] as? Data else { return nil }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    public static func bundled() -> Self? {
        guard let app = localHash(at: appPath, identifier: FoxMicHCI.app),
              let helper = localHash(at: embedded, identifier: FoxMicHCI.service) else { return nil }
        return Self(client: app, helper: helper)
    }

    public static func runningCodeMatches(_ requirement: String) -> Bool {
        var code: SecCode?
        var check: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &check) == errSecSuccess,
              let check else { return false }
        return SecCodeCheckValidity(code, [], check) == errSecSuccess
    }

    public static func installed() -> Self? {
        for path in [plist, executable] {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_uid == 0, info.st_nlink == 1,
                  info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o022 == 0 else { return nil }
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plist)),
              let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
              let pair = pair(from: dictionary),
              localHash(at: executable, identifier: FoxMicHCI.service) == pair.helperHash else { return nil }
        return pair
    }
}
