import Foundation
import Testing
@testable import RemoteMic

struct FeedbackLinkTests {
    @Test func projectLinksPointToTheForkWithoutAccountParameters() {
        #expect(AppLinks.feedback.absoluteString == "https://github.com/iFoxox/FoxMic/releases")
        #expect(AppLinks.latestReleaseAPI.absoluteString == "https://api.github.com/repos/iFoxox/FoxMic/releases/latest")
    }

    @Test func releaseChecksHandleEmptyRepositoriesAndNumericVersions() throws {
        let data = Data(#"{"tag_name":"v2.10.0","body":"New","draft":false,"prerelease":false}"#.utf8)
        #expect(try FoxMicRelease.candidate(data: data, status: 200, current: "2.9.9") == FoxMicRelease(version: "2.10.0", notes: "New"))
        #expect(try FoxMicRelease.candidate(data: data, status: 200, current: "2.10.0") == nil)
        #expect(try FoxMicRelease.candidate(data: Data(), status: 404, current: "2.9.9") == nil)
        #expect(throws: UpdateFeedResolutionError.self) {
            try FoxMicRelease.candidate(data: data, status: 403, current: "2.9.9")
        }
        #expect(throws: UpdateFeedResolutionError.self) {
            try FoxMicRelease.candidate(data: Data(), status: 200, current: "2.9.9")
        }
    }

    @Test func aboutPageOwnsFeedbackWithoutKeepingTheStatusMenuEntry() throws {
        let appSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/RemoteMic/RemoteMicApp.swift"
            ),
            encoding: .utf8
        )
        let settingsSource = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/RemoteMic/SettingsView.swift"
            ),
            encoding: .utf8
        )

        #expect(!appSource.contains("#selector(openFeedback)"))
        #expect(!appSource.contains("@objc private func openFeedback()"))
        #expect(settingsSource.contains("Link(destination: AppLinks.feedback)"))
        #expect(settingsSource.contains("about.support.feedback_action"))
    }
}

private var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}
