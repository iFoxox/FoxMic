import AppleRemoteHCIProtocol
import Foundation
import Security

final class AppleRemoteHCIConfigurationClient {
    #if LOCAL_SIRI_REMOTE
    private typealias Service = FoxMicLiveServiceProtocol
    #else
    private typealias Service = AppleRemoteHCIServiceProtocol
    #endif
    var onLost: (() -> Void)?
    enum Result: Equatable {
        case ready
        case failed(String)
    }

    private var connection: NSXPCConnection?
    private var prepared = false

    deinit {
        stop()
    }

    func prepare(completion: @escaping (Result) -> Void) {
        guard connection == nil else {
            completion(.failed(
                prepared
                    ? "configuration_already_prepared"
                    : "configuration_in_progress"
            ))
            return
        }
        #if LOCAL_SIRI_REMOTE
        let name: String
        let requirement: String
        if let team = FoxMicHCI.requirement(for: FoxMicHCI.service) {
            name = FoxMicHCI.service
            requirement = team
        } else if let pair = FoxMicLocalService.pair, pair == FoxMicLocalPair.installed() {
            name = FoxMicLocalPair.label
            requirement = pair.helperRequirement
        } else {
            completion(.failed("hci_service_signature"))
            return
        }
        let connection = NSXPCConnection(machServiceName: name, options: .privileged)
        connection.setCodeSigningRequirement(requirement)
        AppLogger.shared.write("FOXMIC SIRI SERVICE phase=connecting")
        #else
        let connection = NSXPCConnection(
            machServiceName: AppleRemoteHCIConstants.machServiceName,
            options: .privileged
        )
        AppLogger.shared.write(
            "APPLE REMOTE HCI XPC phase=connecting service=present " +
                Self.clientSignatureDiagnostic()
        )
        #endif
        connection.remoteObjectInterface = NSXPCInterface(with: Service.self)
        let identity = ObjectIdentifier(connection)
        connection.invalidationHandler = { [weak self] in
            DispatchQueue.main.async { self?.connectionLost(identity) }
        }
        connection.interruptionHandler = { [weak self] in
            DispatchQueue.main.async { self?.connectionLost(identity) }
        }
        connection.resume()
        self.connection = connection

        let latch = CompletionLatch()
        let remote = connection.remoteObjectProxyWithErrorHandler { error in
            guard latch.claim() else { return }
            AppLogger.shared.write(
                "APPLE REMOTE HCI XPC phase=failed result=remote_proxy_error " +
                    AppLogger.errorFields(error)
            )
            completion(.failed(
                "hci_helper_unreachable_\((error as NSError).code)"
            ))
        }
        guard let helper = remote as? Service else {
            if latch.claim() {
                completion(.failed("hci_helper_interface_unavailable"))
            }
            return
        }
        helper.prepareConfiguration { [weak self] succeeded, status in
            guard latch.claim() else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.connection === connection else { return completion(.failed("hci_session_closed")) }
                self.prepared = succeeded
                completion(succeeded ? .ready : .failed(status))
            }
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 8) {
            guard latch.claim() else { return }
            completion(.failed("hci_helper_timed_out"))
        }
    }

    private func connectionLost(_ identity: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == identity else { return }
        self.connection = nil
        prepared = false
        connection.invalidate()
        AppLogger.shared.write("APPLE REMOTE HCI XPC phase=disconnected result=unexpected")
        onLost?()
    }

    private static func clientSignatureDiagnostic() -> String {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(
            Bundle.main.bundleURL as CFURL,
            [],
            &staticCode
        ) == errSecSuccess, let staticCode else {
            return "client_signature=unavailable"
        }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &information
        ) == errSecSuccess,
        let values = information as? [String: Any]
        else {
            return "client_signature=unavailable"
        }
        let identifier = values[kSecCodeInfoIdentifier as String] as? String
        let teamIdentifier = values[kSecCodeInfoTeamIdentifier as String] as? String
        let isAdHoc = teamIdentifier == nil
        return "client_identifier_matches=\(identifier == AppleRemoteHCIConstants.expectedClientIdentifier) " +
            "client_team_matches=\(teamIdentifier == AppleRemoteHCIConstants.expectedTeamIdentifier) " +
            "client_signature_adhoc=\(isAdHoc)"
    }

    func stop(completion: @escaping (Bool) -> Void = { _ in }) {
        guard let connection else { return completion(false) }
        self.connection = nil
        guard prepared else { connection.invalidate(); return completion(false) }
        prepared = false
        // Keep the connection alive until rollback is acknowledged, even on deinit.
        let latch = CompletionLatch()
        let finish: (Bool) -> Void = { ok in
            guard latch.claim() else { return }
            connection.invalidate()
            AppLogger.shared.write("APPLE REMOTE HCI XPC phase=release restored=\(ok)")
            completion(ok)
        }
        guard let service = connection.remoteObjectProxyWithErrorHandler({ _ in finish(false) }) as? Service
        else { return finish(false) }
        service.releaseConfiguration { ok, _ in finish(ok) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { finish(false) }
    }

    #if LOCAL_SIRI_REMOTE
    static func confirmRestoredBeforeRemoval() async -> Bool {
        await withCheckedContinuation { continuation in
            let client = AppleRemoteHCIConfigurationClient()
            client.prepare { result in
                guard case .ready = result else { return continuation.resume(returning: false) }
                client.stop { continuation.resume(returning: $0) }
            }
        }
    }
    #endif

    func sealAuthorizationRight(completion: @escaping (Bool) -> Void) {
        guard let connection else {
            completion(false)
            return
        }
        let latch = CompletionLatch()
        let remote = connection.remoteObjectProxyWithErrorHandler { _ in
            guard latch.claim() else { return }
            completion(false)
        }
        guard let helper = remote as? Service else {
            completion(false)
            return
        }
        let reply: (Bool, String) -> Void = { succeeded, _ in
            guard latch.claim() else { return }
            AppLogger.shared.write("APPLE REMOTE HCI XPC phase=prepare_stream configured=\(succeeded)")
            completion(succeeded)
        }
        #if LOCAL_SIRI_REMOTE
        helper.activateLiveSession(reply: reply)
        #else
        helper.sealAuthorizationRight(reply: reply)
        #endif
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 8) {
            guard latch.claim() else { return }
            completion(false)
        }
    }

    private final class CompletionLatch: @unchecked Sendable {
        private let lock = NSLock()
        private var completed = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !completed else { return false }
            completed = true
            return true
        }
    }
}
