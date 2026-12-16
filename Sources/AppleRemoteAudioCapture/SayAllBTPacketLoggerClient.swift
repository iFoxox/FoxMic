import AppleRemoteAudioCore
import AppleRemoteHCIProtocol
import Foundation
import Security
import XPC

/// Narrow in-memory client for macOS's private Bluetooth packet diagnostic service.
/// Raw packet bytes stay on `stateQueue` and are never logged or written to disk.
public final class AppleRemotePacketLoggerClient: @unchecked Sendable {
    public enum Event: Equatable {
        case connecting
        case requiresAuthorization
        case authorizing
        case awaitingStream(preauthorized: Bool)
        case authorized
        case profileRequired
        case stopped
        case failed(Failure)
    }

    public enum Failure: Equatable {
        case authorizationCreate(OSStatus)
        case authorizationRuleLookup(OSStatus)
        case authorizationRuleTooWeak
        case authorizationRuleOwnedByAnotherClient
        case authorizationRuleRegistration(OSStatus)
        case authorizationRuleSealFailed
        case authorizationDenied(OSStatus)
        case authorizationNotRetained(OSStatus)
        case authorizationExternalForm(OSStatus)
        case authorizationAlreadyAttempted
        case connectionInterrupted
        case connectionInvalid
        case connectionTimedOut
        case authorizationTimedOut
        case authorizationRejected
        case authorizationConfirmationTimedOut
        case malformedMessage(count: Int, hasRequiresAuthorization: Bool, hasPacket: Bool)
        case malformedPacket
        case trafficLimitExceeded

        public var diagnosticCode: String {
            switch self {
            case .authorizationCreate(let status): return "authorization_create_\(status)"
            case .authorizationRuleLookup(let status): return "authorization_rule_lookup_\(status)"
            case .authorizationRuleTooWeak: return "authorization_rule_too_weak"
            case .authorizationRuleOwnedByAnotherClient: return "authorization_rule_owned_by_another_client"
            case .authorizationRuleRegistration(let status): return "authorization_rule_registration_\(status)"
            case .authorizationRuleSealFailed: return "authorization_rule_seal_failed"
            case .authorizationDenied(errAuthorizationCanceled): return "authorization_cancelled"
            case .authorizationDenied(let status): return "authorization_denied_\(status)"
            case .authorizationNotRetained(let status): return "authorization_not_retained_\(status)"
            case .authorizationExternalForm(let status): return "authorization_external_form_\(status)"
            case .authorizationAlreadyAttempted: return "authorization_already_attempted"
            case .connectionInterrupted: return "connection_interrupted"
            case .connectionInvalid: return "connection_invalid"
            case .connectionTimedOut: return "connection_timed_out"
            case .authorizationTimedOut: return "authorization_timed_out"
            case .authorizationRejected: return "authorization_rejected"
            case .authorizationConfirmationTimedOut: return "authorization_confirmation_timed_out"
            case .malformedMessage(let count, let hasRequiresAuthorization, let hasPacket):
                return "malformed_message_count_\(count)_requires_\(hasRequiresAuthorization)_packet_\(hasPacket)"
            case .malformedPacket: return "malformed_packet"
            case .trafficLimitExceeded: return "traffic_limit_exceeded"
            }
        }
    }

    enum State {
        case stopped
        case connecting
        case waitingForAuthorization
        case authorizing
        case awaitingStream
        case streaming
    }

    struct Handshake {
        enum Action { case requestAccess, accept, reject, ignore }
        var state = State.stopped
        private(set) var generation: UInt64 = 0

        mutating func advance(to next: State) {
            generation &+= 1
            state = next
        }

        mutating func requirement(_ required: Bool, from source: UInt64) -> Action {
            guard generation == source else { return .ignore }
            switch (state, required) {
            case (.connecting, true):
                // Both an event and a request reply can arrive on the probe.
                // Retire both before the system sheet opens, including its timer.
                advance(to: .waitingForAuthorization)
                return .requestAccess
            case (.connecting, false), (.awaitingStream, false):
                return .accept
            case (.awaitingStream, true), (.streaming, true):
                return .reject
            default:
                return .ignore
            }
        }
    }

    private enum MessageOrigin {
        case connection
        case requestReply
    }

    private struct AuthorizationGrant {
        let reference: AuthorizationRef
        let preauthorized: Bool
        // Only present for a rule created by this client. Never exported.
        let registration: AuthorizationRef?
    }

    private enum AuthorizationResult {
        case granted(AuthorizationGrant)
        case failed(Failure)
    }

    private static let serviceName = "com.apple.bluetooth.BTPacketLogger"
    private static let authorizationRight = FoxMicHCI.right
    private static let maximumRecordLength = 13 + 4 + Int(UInt16.max)
    private static let maximumBytesPerSecond = 8 * 1_024 * 1_024
    private static let maximumPacketsPerSecond = 20_000

    private let stateQueue: DispatchQueue
    private let stateQueueKey = DispatchSpecificKey<Void>()
    private static let authorizationQueue = DispatchQueue(
        label: "com.ifoxox.FoxMic.siri.authorization",
        qos: .userInitiated
    )
    private let callbackQueue: DispatchQueue
    private let allowsPacketAsAuthorization: Bool
    private let sealAuthorizationRight: (@escaping (Bool) -> Void) -> Void
    private let onPacket: (Data) -> Void
    private let onEvent: (Event) -> Void

    private var handshake = Handshake()
    private var connection: xpc_connection_t?
    private var authorization: AuthorizationRef?
    private var ruleRegistration: AuthorizationRef?
    private var authorizationAttempted = false
    private var didEmitAuthorized = false
    private var trafficWindowStartedAt: UInt64 = 0
    private var trafficBytes = 0
    private var trafficPackets = 0

    public init(
        stateQueue: DispatchQueue,
        callbackQueue: DispatchQueue,
        allowsPacketAsAuthorization: Bool = false,
        sealAuthorizationRight: @escaping (@escaping (Bool) -> Void) -> Void = { completion in
            completion(true)
        },
        onPacket: @escaping (Data) -> Void,
        onEvent: @escaping (Event) -> Void
    ) {
        self.stateQueue = stateQueue
        self.callbackQueue = callbackQueue
        self.allowsPacketAsAuthorization = allowsPacketAsAuthorization
        self.sealAuthorizationRight = sealAuthorizationRight
        self.onPacket = onPacket
        self.onEvent = onEvent
        stateQueue.setSpecific(key: stateQueueKey, value: ())
    }

    deinit {
        stopSynchronously(emitEvent: false)
        stateQueue.setSpecific(key: stateQueueKey, value: nil)
    }

    public func start() {
        stateQueue.async { [weak self] in
            self?.startOnQueue()
        }
    }

    public func requestAuthorization() {
        stateQueue.async { [weak self] in
            self?.requestAuthorizationOnQueue()
        }
    }

    public func stop() {
        stateQueue.async { [weak self] in
            self?.stopOnQueue(emitEvent: true)
        }
    }

    private func startOnQueue() {
        guard handshake.state == .stopped else { return }
        handshake.advance(to: .connecting)
        let activeGeneration = handshake.generation
        authorizationAttempted = false
        didEmitAuthorized = false
        resetTrafficBudget()
        emit(.connecting)
        openConnection(firstMessage: xpc_dictionary_create_empty(), generation: activeGeneration)

        stateQueue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.handshake.generation == activeGeneration, self.handshake.state == .connecting else { return }
            self.fail(.connectionTimedOut)
        }
    }

    private func openConnection(firstMessage: xpc_object_t, generation activeGeneration: UInt64) {
        let newConnection = Self.serviceName.withCString { serviceName in
            xpc_connection_create_mach_service(
                serviceName,
                stateQueue,
                UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED)
            )
        }
        connection = newConnection
        xpc_connection_set_event_handler(newConnection) { [weak self] object in
            self?.handle(object, origin: .connection, generation: activeGeneration)
        }
        xpc_connection_activate(newConnection)
        xpc_connection_send_message_with_reply(newConnection, firstMessage, stateQueue) { [weak self] reply in
            self?.handle(reply, origin: .requestReply, generation: activeGeneration)
        }
    }

    private func requestAuthorizationOnQueue() {
        guard handshake.state == .waitingForAuthorization else { return }
        guard !authorizationAttempted else {
            fail(.authorizationAlreadyAttempted)
            return
        }
        authorizationAttempted = true
        handshake.state = .authorizing
        let requestGeneration = handshake.generation
        emit(.authorizing)

        Self.authorizationQueue.async { [weak self] in
            guard self?.stateQueue.sync(execute: {
                self?.handshake.generation == requestGeneration && self?.handshake.state == .authorizing
            }) == true else { return }
            let result = Self.performAuthorizationRequest()
            guard let self else {
                if case .granted(let grant) = result { Self.release(grant) }
                return
            }
            self.stateQueue.async {
                self.handleAuthorizationResult(result, generation: requestGeneration)
            }
        }

        stateQueue.asyncAfter(deadline: .now() + 90) { [weak self] in
            guard let self, self.handshake.generation == requestGeneration, self.handshake.state == .authorizing else { return }
            self.fail(.authorizationTimedOut)
        }
    }

    private func handleAuthorizationResult(_ result: AuthorizationResult, generation resultGeneration: UInt64) {
        guard handshake.generation == resultGeneration, handshake.state == .authorizing else {
            if case .granted(let grant) = result {
                Self.release(grant)
            }
            return
        }
        switch result {
        case .failed(let failure):
            fail(failure)
        case .granted(let grant):
            authorization = grant.reference
            ruleRegistration = grant.registration
            let preauthorized = grant.preauthorized
            sealAuthorizationRight { [weak self] sealed in
                self?.stateQueue.async { [weak self] in
                    guard let self,
                          self.handshake.generation == resultGeneration,
                          self.handshake.state == .authorizing else {
                        return
                    }
                    guard sealed else {
                        self.fail(.authorizationRuleSealFailed)
                        return
                    }
                    self.sendAuthorizationExternalForm(generation: resultGeneration, preauthorized: preauthorized)
                }
            }
        }
    }

    private func sendAuthorizationExternalForm(generation resultGeneration: UInt64, preauthorized: Bool) {
        guard let authorization, connection == nil else {
            fail(.connectionInvalid)
            return
        }
        var externalForm = AuthorizationExternalForm()
        defer {
            _ = withUnsafeMutableBytes(of: &externalForm) { bytes in
                bytes.initializeMemory(as: UInt8.self, repeating: 0)
            }
        }
        let status = AuthorizationMakeExternalForm(authorization, &externalForm)
        guard status == errAuthorizationSuccess else {
            fail(.authorizationExternalForm(status))
            return
        }
        let message = xpc_dictionary_create_empty()
        withUnsafePointer(to: &externalForm) { pointer in
            xpc_dictionary_set_data(
                message,
                "Authentication",
                UnsafeRawPointer(pointer),
                MemoryLayout<AuthorizationExternalForm>.size
            )
        }
        // The authenticated request is always the first message on its own connection.
        handshake.state = .awaitingStream
        openConnection(firstMessage: message, generation: resultGeneration)
        emit(.awaitingStream(preauthorized: preauthorized))
        stateQueue.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.handshake.generation == resultGeneration, self.handshake.state == .awaitingStream else { return }
            self.fail(.authorizationConfirmationTimedOut)
        }
    }

    private func handle(
        _ object: xpc_object_t,
        origin: MessageOrigin,
        generation eventGeneration: UInt64
    ) {
        guard handshake.generation == eventGeneration, handshake.state != .stopped else { return }
        let type = xpc_get_type(object)
        if type == XPC_TYPE_ERROR {
            guard origin == .connection else { return }
            if xpc_equal(object, XPC_ERROR_CONNECTION_INTERRUPTED) {
                fail(.connectionInterrupted)
            } else {
                fail(.connectionInvalid)
            }
            return
        }
        guard type == XPC_TYPE_DICTIONARY else {
            fail(.malformedMessage(count: -1, hasRequiresAuthorization: false, hasPacket: false))
            return
        }
        let dictionaryCount = xpc_dictionary_get_count(object)
        let hasRequiresAuthorization = xpc_dictionary_get_value(object, "RequiresAuth") != nil
        let hasPacket = xpc_dictionary_get_value(object, "packet") != nil
        if origin == .requestReply, dictionaryCount == 0 {
            return
        }
        guard dictionaryCount == 1 else {
            fail(.malformedMessage(
                count: dictionaryCount,
                hasRequiresAuthorization: hasRequiresAuthorization,
                hasPacket: hasPacket
            ))
            return
        }

        if let requiresAuthorization = xpc_dictionary_get_value(object, "RequiresAuth") {
            guard xpc_get_type(requiresAuthorization) == XPC_TYPE_BOOL else {
                fail(.malformedMessage(
                    count: dictionaryCount,
                    hasRequiresAuthorization: true,
                    hasPacket: false
                ))
                return
            }
            switch handshake.requirement(xpc_bool_get_value(requiresAuthorization), from: eventGeneration) {
            case .requestAccess:
                invalidateConnection()
                emit(.requiresAuthorization)
            case .accept:
                markAuthorized()
            case .reject:
                fail(.authorizationRejected)
            case .ignore:
                break
            }
            return
        }

        var packetLength = 0
        guard let packetBytes = xpc_dictionary_get_data(object, "packet", &packetLength),
              packetLength > 0,
              packetLength <= Self.maximumRecordLength else {
            fail(.malformedPacket)
            return
        }
        guard consumeTrafficBudget(packetLength) else {
            fail(.trafficLimitExceeded)
            return
        }
        let packet = Data(bytes: packetBytes, count: packetLength)
        if AppleRemotePacketLoggerRecord.isProfileRequired(packet) {
            handshake.state = .stopped
            invalidateConnection()
            releaseAuthorization()
            emit(.profileRequired)
            return
        }
        if handshake.state != .streaming {
            // Early controller traffic is not evidence that the user granted access.
            guard handshake.state == .awaitingStream || (handshake.state == .connecting && allowsPacketAsAuthorization),
                  AppleRemoteXPCVoiceParser.isSupportedPacket(packet) else { return }
            markAuthorized()
        }
        onPacket(packet)
    }

    private func markAuthorized() {
        handshake.state = .streaming
        guard !didEmitAuthorized else { return }
        didEmitAuthorized = true
        // The daemon has confirmed the handoff. Don't retain a reusable
        // authorization for the lifetime of an idle Bluetooth connection.
        if let authorization {
            AuthorizationFree(authorization, [.destroyRights])
            self.authorization = nil
        }
        emit(.authorized)
    }

    private func fail(_ failure: Failure) {
        handshake.state = .stopped
        didEmitAuthorized = false
        invalidateConnection()
        releaseAuthorization()
        emit(.failed(failure))
    }

    private func stopOnQueue(emitEvent: Bool) {
        handshake.advance(to: .stopped)
        invalidateConnection()
        releaseAuthorization()
        resetTrafficBudget()
        if emitEvent { emit(.stopped) }
    }

    private func stopSynchronously(emitEvent: Bool) {
        // The last callback reference can be released on stateQueue itself.
        if DispatchQueue.getSpecific(key: stateQueueKey) != nil {
            stopOnQueue(emitEvent: emitEvent)
        } else {
            stateQueue.sync {
                stopOnQueue(emitEvent: emitEvent)
            }
        }
    }

    private func invalidateConnection() {
        if let connection {
            xpc_connection_cancel(connection)
            self.connection = nil
        }
    }

    private func releaseAuthorization() {
        if let authorization {
            AuthorizationFree(authorization, [.destroyRights])
            self.authorization = nil
        }
        if let ruleRegistration {
            Self.releaseRegistration(ruleRegistration)
            self.ruleRegistration = nil
        }
    }

    private static func release(_ grant: AuthorizationGrant) {
        AuthorizationFree(grant.reference, [.destroyRights])
        if let registration = grant.registration { releaseRegistration(registration) }
    }

    private static func releaseRegistration(_ registration: AuthorizationRef) {
        defer { AuthorizationFree(registration, [.destroyRights]) }
        guard let owner = Bundle.main.bundleIdentifier else { return }
        authorizationRight.withCString { name in
            var current: CFDictionary?
            guard AuthorizationRightGet(name, &current) == errAuthorizationSuccess,
                  let current, (current as NSDictionary)["identifier"] as? String == owner,
                  FoxMicHCI.accepts(current as NSDictionary, client: owner) else { return }
            _ = AuthorizationRightRemove(registration, name)
        }
    }

    private func emit(_ event: Event) {
        callbackQueue.async { [onEvent] in onEvent(event) }
    }

    private func consumeTrafficBudget(_ byteCount: Int) -> Bool {
        let now = DispatchTime.now().uptimeNanoseconds
        if trafficWindowStartedAt == 0 || now &- trafficWindowStartedAt >= 1_000_000_000 {
            trafficWindowStartedAt = now
            trafficBytes = 0
            trafficPackets = 0
        }
        guard byteCount <= Self.maximumBytesPerSecond,
              trafficBytes <= Self.maximumBytesPerSecond - byteCount,
              trafficPackets < Self.maximumPacketsPerSecond else { return false }
        trafficBytes += byteCount
        trafficPackets += 1
        return true
    }

    private func resetTrafficBudget() {
        trafficWindowStartedAt = 0
        trafficBytes = 0
        trafficPackets = 0
    }

    private static func performAuthorizationRequest() -> AuthorizationResult {
        var registration: AuthorizationRef?
        var borrowedPolicy: NSDictionary?
        var definition: CFDictionary?
        let lookupStatus = authorizationRight.withCString {
            AuthorizationRightGet($0, &definition)
        }
        if lookupStatus == errAuthorizationDenied {
            guard let owner = Bundle.main.bundleIdentifier else {
                return .failed(.authorizationRuleOwnedByAnotherClient)
            }
            let createStatus = AuthorizationCreate(nil, nil, [], &registration)
            guard createStatus == errAuthorizationSuccess, let registration else {
                return .failed(.authorizationCreate(createStatus))
            }
            let rule: CFDictionary = [
                "class" as CFString: "user" as CFString,
                "group" as CFString: "admin" as CFString,
                "authenticate-user" as CFString: kCFBooleanTrue as CFBoolean,
                "allow-root" as CFString: kCFBooleanFalse as CFBoolean,
                "shared" as CFString: kCFBooleanFalse as CFBoolean,
                "timeout" as CFString: 0 as CFNumber,
                "identifier" as CFString: owner as CFString,
            ] as CFDictionary
            let registrationStatus = authorizationRight.withCString {
                AuthorizationRightSet(
                    registration,
                    $0,
                    rule,
                    FoxMicHCI.prompt() as CFString,
                    nil,
                    nil
                )
            }
            guard registrationStatus == errAuthorizationSuccess else {
                AuthorizationFree(registration, [.destroyRights])
                return .failed(.authorizationRuleRegistration(registrationStatus))
            }
        } else if lookupStatus == errAuthorizationSuccess {
            guard let definition else {
                return .failed(.authorizationRuleTooWeak)
            }
            let policy = definition as NSDictionary
            guard let owner = Bundle.main.bundleIdentifier else {
                return .failed(.authorizationRuleOwnedByAnotherClient)
            }
            guard FoxMicHCI.canUseExistingRule(policy, client: owner) else {
                return .failed(FoxMicHCI.strict(policy) ? .authorizationRuleOwnedByAnotherClient : .authorizationRuleTooWeak)
            }
            if !FoxMicHCI.strict(policy) { borrowedPolicy = policy }
        } else {
            return .failed(.authorizationRuleLookup(lookupStatus))
        }

        var authorization: AuthorizationRef?
        let createStatus = AuthorizationCreate(nil, nil, FoxMicHCI.voiceSessionFlags, &authorization)
        guard createStatus == errAuthorizationSuccess, let authorization else {
            if let registration { releaseRegistration(registration) }
            return .failed(.authorizationCreate(createStatus))
        }
        let grant = AuthorizationGrant(reference: authorization, preauthorized: borrowedPolicy != nil, registration: registration)
        switch FoxMicHCI.requestAccess(authorization, preauthorize: grant.preauthorized) {
        case .denied(let status):
            release(grant)
            return .failed(.authorizationDenied(status))
        case .notRetained(let status):
            release(grant)
            return .failed(.authorizationNotRetained(status))
        case .granted:
            // The user may have changed the system policy while the dialog was open.
            if let borrowedPolicy {
                var current: CFDictionary?
                guard AuthorizationRightGet(authorizationRight, &current) == errAuthorizationSuccess,
                      let current, borrowedPolicy.isEqual(current as NSDictionary) else {
                    release(grant)
                    return .failed(.authorizationRuleOwnedByAnotherClient)
                }
            }
            return .granted(grant)
        }
    }

}
