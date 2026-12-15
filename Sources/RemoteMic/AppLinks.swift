import Foundation

enum AppLinks {
    static let githubRepository = URL(
        string: "https://github.com/iFoxox/FoxMic"
    )!
    static let chineseWebsite = githubRepository
    static let englishWebsite = githubRepository
    static let chineseIOSAppStore = URL(
        string: "https://apps.apple.com/app/%E6%97%A0%E7%BA%BF%E9%BA%A6/id6797208067"
    )!
    static let englishIOSAppStore = URL(
        string: "https://apps.apple.com/app/sayall/id6797208067"
    )!
    static let releases = githubRepository.appendingPathComponent("releases")
    static let feedback = releases
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/iFoxox/FoxMic/releases/latest")!
    static let vokieWebsite = URL(string: "https://vokie.com/")!

    static func iOSAppStore(for locale: Locale) -> URL {
        locale.identifier.lowercased().hasPrefix("zh")
            ? chineseIOSAppStore
            : englishIOSAppStore
    }

    static func website(for locale: Locale) -> URL {
        locale.identifier.lowercased().hasPrefix("zh")
            ? chineseWebsite
            : englishWebsite
    }
}
