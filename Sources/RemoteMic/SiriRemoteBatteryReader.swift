import Foundation

/// Public macOS accessory power information. Names exist only for matching
/// a live HID interface and must never be saved or included in diagnostics.
enum SiriRemoteBatteryReader {
    struct Reading: Equatable {
        let level: Int
        let state: RemotePowerState
    }

    enum Failure: String, Error { case launch, timeout, unavailable }

    static func read() -> Result<String, Failure> {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "accps"]
        process.environment = ["LC_ALL": "C", "LANG": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return .failure(.launch) }
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: timeout)
        defer { timeout.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit else { return .failure(.timeout) }
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            return .failure(.unavailable)
        }
        return .success(text)
    }

    static func matches<Key: Hashable>(_ text: String, names: [Key: Set<String>]) -> [Key: Reading] {
        // An accessory name is not a stable identifier. Require a unique match
        // in both directions and never use the first available battery.
        var result: [Key: Reading] = [:]
        var seen = Set<Key>()
        for line in text.split(whereSeparator: \.isNewline) {
            let row = line.trimmingCharacters(in: .whitespaces)
            guard row.hasPrefix("-"), let marker = row.range(of: " (id=", options: .backwards),
                  let end = row[marker.upperBound...].firstIndex(of: ")") else { continue }
            let name = String(row[row.index(after: row.startIndex)..<marker.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            let candidates = names.keys.filter { names[$0]?.contains(name) == true }
            guard !name.isEmpty, candidates.count == 1, let key = candidates.first else { continue }
            guard seen.insert(key).inserted else {
                result.removeValue(forKey: key)
                continue
            }
            let fields = row[row.index(after: end)...].lowercased()
                .components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 2, fields[0].hasSuffix("%"),
                  let level = Int(fields[0].dropLast()), (0...100).contains(level),
                  !fields.contains(where: { $0.contains("present: false") }) else { continue }
            let state: RemotePowerState
            switch fields[1].components(separatedBy: " present:").first {
            case "discharging": state = .onBattery
            case "charging", "finishing charge": state = .charging
            case "charged", "ac attached", "external power": state = .externalPower
            default: state = .unknown
            }
            result[key] = Reading(level: level, state: state)
        }
        return result
    }
}
