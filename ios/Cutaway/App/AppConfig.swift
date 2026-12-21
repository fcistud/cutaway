import Foundation

/// The few things to change when you fork or rename the app. See README.md.
enum AppConfig {
    static let appName = "Cutaway"
    /// The GitHub Pages site in docs/. Share links open docs/r/ there.
    static let website = URL(string: "https://fcistud.github.io/cutaway/")!
    static let viewerURL = URL(string: "https://fcistud.github.io/cutaway/r/")!
    static let privacyURL = URL(string: "https://fcistud.github.io/cutaway/privacy.html")!
    static let supportURL = URL(string: "https://fcistud.github.io/cutaway/support.html")!
    static let inspirationURL = URL(string: "https://github.com/TiElixir/blender-anything")!
    /// Ask for an App Store rating after this many finished scans or shares (Apple shows it at most 3 times a year).
    static let reviewAfterActions = 3

    /// Fill in once the app is live: the number in its App Store address (apps.apple.com/app/id123456789).
    static let appStoreID = ""
    /// Optional: the provider token from App Store Connect's campaign link generator, so downloads are counted
    /// per source in App Analytics. Leave empty to send plain links.
    static let providerToken = ""

    /// The App Store page, tagged with where the link was shared from (letters and digits, 30 at most).
    /// Before launch it points at the website.
    static func appStoreURL(campaign: String) -> URL {
        guard !appStoreID.isEmpty, var c = URLComponents(string: "https://apps.apple.com/app/id\(appStoreID)") else { return website }
        var q = [URLQueryItem(name: "mt", value: "8")]
        if !providerToken.isEmpty {
            q += [URLQueryItem(name: "pt", value: providerToken), URLQueryItem(name: "ct", value: campaign)]
        }
        c.queryItems = q
        return c.url ?? website
    }

    /// The website, tagged so its download button can credit the right source (see docs/assets/config.js).
    static func websiteLink(from source: String) -> URL {
        website.appending(queryItems: [URLQueryItem(name: "from", value: source)])
    }
}
