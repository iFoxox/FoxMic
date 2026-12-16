@testable import AppleRemotePacketLogger
import Foundation
import Testing

@Suite("Apple Remote packet logger lifecycle")
struct AppleRemotePacketLoggerLifecycleTests {
    @Test func lateProbeReplyCannotDecideTheAuthenticatedConnection() {
        var handshake = AppleRemotePacketLoggerClient.Handshake()
        handshake.advance(to: .connecting)
        let probe = handshake.generation
        let request = handshake.requirement(true, from: probe)
        #expect(request == .requestAccess)
        #expect(handshake.state == .waitingForAuthorization)
        let current = handshake.generation
        #expect(current != probe)
        handshake.state = .authorizing
        let duplicate = handshake.requirement(true, from: probe)
        #expect(duplicate == .ignore)
        handshake.state = .awaitingStream
        for required in [true, false] {
            let stale = handshake.requirement(required, from: probe)
            #expect(stale == .ignore)
        }
        let accepted = handshake.requirement(false, from: current)
        #expect(accepted == .accept)
    }

    @Test func currentRejectionAndRevocationRemainAuthoritative() {
        var handshake = AppleRemotePacketLoggerClient.Handshake()
        handshake.advance(to: .connecting)
        let initial = handshake.generation
        let alreadyAuthorized = handshake.requirement(false, from: initial)
        #expect(alreadyAuthorized == .accept)
        handshake.advance(to: .awaitingStream)
        let current = handshake.generation
        let rejected = handshake.requirement(true, from: current)
        #expect(rejected == .reject)
        handshake.state = .streaming
        let revoked = handshake.requirement(true, from: current)
        #expect(revoked == .reject)
        handshake.advance(to: .stopped)
        handshake.advance(to: .connecting)
        let lateSuccess = handshake.requirement(false, from: current)
        #expect(lateSuccess == .ignore)
    }

    @Test func releasesOnStateQueue() {
        let queue = DispatchQueue(label: "test.packetLogger.state")
        queue.sync {
            var client: AppleRemotePacketLoggerClient? = makeClient(stateQueue: queue)
            weak var releasedClient = client
            client = nil
            #expect(releasedClient == nil)
        }
    }

    @Test func releasesOutsideStateQueue() {
        let queue = DispatchQueue(label: "test.packetLogger.state")
        var client: AppleRemotePacketLoggerClient? = makeClient(stateQueue: queue)
        weak var releasedClient = client
        client = nil
        #expect(releasedClient == nil)
    }

    @Test func clientsCanShareStateQueue() {
        let queue = DispatchQueue(label: "test.packetLogger.shared")
        queue.sync {
            var first: AppleRemotePacketLoggerClient? = makeClient(stateQueue: queue)
            var second: AppleRemotePacketLoggerClient? = makeClient(stateQueue: queue)
            weak var releasedFirst = first
            weak var releasedSecond = second
            first = nil
            second = nil
            #expect(releasedFirst == nil)
            #expect(releasedSecond == nil)
        }
    }

    @Test func releasesAfterQueuedCallback() {
        let queue = DispatchQueue(label: "test.packetLogger.state")
        let ownerReleased = DispatchSemaphore(value: 0)
        var client: AppleRemotePacketLoggerClient? = makeClient(stateQueue: queue)
        weak var releasedClient = client
        // Model a callback holding the final reference after its owner stops.
        queue.async { [retainedClient = client!] in
            #expect(ownerReleased.wait(timeout: .now() + 5) == .success)
            withExtendedLifetime(retainedClient) {}
        }
        client = nil
        ownerReleased.signal()
        queue.sync {}
        #expect(releasedClient == nil)
    }

    @Test func explicitStopsEmitEventsButDeinitDoesNot() {
        let queue = DispatchQueue(label: "test.packetLogger.state")
        let callbackQueue = DispatchQueue(label: "test.packetLogger.callback")
        var events: [AppleRemotePacketLoggerClient.Event] = []
        var client: AppleRemotePacketLoggerClient? = AppleRemotePacketLoggerClient(
            stateQueue: queue,
            callbackQueue: callbackQueue,
            onPacket: { _ in },
            onEvent: { events.append($0) }
        )
        client?.stop()
        client?.stop()
        queue.sync {}
        callbackQueue.sync { #expect(events == [.stopped, .stopped]) }
        weak var releasedClient = client
        client = nil
        #expect(releasedClient == nil)
        callbackQueue.sync { #expect(events == [.stopped, .stopped]) }
    }

    private func makeClient(stateQueue: DispatchQueue) -> AppleRemotePacketLoggerClient {
        AppleRemotePacketLoggerClient(
            stateQueue: stateQueue,
            callbackQueue: DispatchQueue(label: "test.packetLogger.callback"),
            onPacket: { _ in },
            onEvent: { _ in }
        )
    }
}
