import Foundation
import Testing
@testable import RemoteMic

@Suite("FoxMic Deep Link")
struct SayAllDeepLinkTests {
    @Test func acceptsLaunchAndWhitelistedVokieStatus() throws {
        let plain = try #require(SayAllDeepLinkRequest.parse(
            URL(string: "foxmic://launch")!
        ))
        #expect(plain.source == nil)
        #expect(plain.status == nil)

        let callback = try #require(SayAllDeepLinkRequest.parse(
            URL(string: "foxmic://launch?source=vokie&status=ready&reason=ok_1")!
        ))
        #expect(callback.source == "vokie")
        #expect(callback.status == .ready)
        #expect(callback.reason == "ok_1")
    }

    @Test func rejectsWrongEndpointAndDuplicateParameters() throws {
        #expect(SayAllDeepLinkRequest.parse(
            URL(string: "https://launch?source=vokie")!
        ) == nil)
        #expect(SayAllDeepLinkRequest.parse(
            URL(string: "foxmic://other")!
        ) == nil)
        #expect(SayAllDeepLinkRequest.parse(
            URL(string: "foxmic://launch?status=ready&status=failed")!
        ) == nil)
    }

    @Test func ignoresUntrustedValuesWithoutEchoingArbitraryText() throws {
        let request = try #require(SayAllDeepLinkRequest.parse(
            URL(string: "foxmic://launch?source=attacker&status=owned&reason=Hello%20World")!
        ))
        #expect(request.source == nil)
        #expect(request.status == nil)
        #expect(request.reason == nil)
    }
}
