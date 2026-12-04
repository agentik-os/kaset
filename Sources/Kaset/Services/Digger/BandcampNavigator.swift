import DiggerKit
import Foundation
import Observation

@MainActor
@Observable
final class BandcampNavigator {
    static let shared = BandcampNavigator()

    private(set) var pendingRoute: BandcampRoute?
    private(set) var requestID = 0
    private(set) var pendingSection: BandcampSection?
    private(set) var sectionRequestID = 0

    static func canOpenBandcamp(_ settings: SettingsManager = .shared) -> Bool {
        settings.appExperience.enforcedSource == nil
    }

    @discardableResult
    func openSection(_ section: BandcampSection, settings: SettingsManager = .shared) -> Bool {
        guard Self.canOpenBandcamp(settings) else { return false }
        self.pendingSection = section
        self.sectionRequestID += 1
        settings.appSource = .bandcamp
        return settings.appSource == .bandcamp
    }

    func consumeSection() -> BandcampSection? {
        defer { self.pendingSection = nil }
        return self.pendingSection
    }

    @discardableResult
    func open(_ url: URL) -> Bool {
        let settings = SettingsManager.shared
        guard settings.appExperience.enforcedSource == nil else { return false }
        settings.appSource = .bandcamp
        guard settings.appSource == .bandcamp else { return false }
        self.pendingRoute = Self.route(for: url)
        self.requestID += 1
        return true
    }

    func push(_ route: BandcampRoute) {
        self.pendingRoute = route
        self.requestID += 1
    }

    func consume() -> BandcampRoute? {
        defer { self.pendingRoute = nil }
        return self.pendingRoute
    }

    static func route(for url: URL) -> BandcampRoute {
        if DiggerBandcampURL.isRelease(url) {
            return .album(url)
        }
        if url.host()?.lowercased() == "bandcamp.com", url.pathComponents.count > 1 {
            return .fan(url)
        }
        return .band(BandcampClient.bandRoot(of: url))
    }
}

struct DiggerBandcampPageContext: Hashable, Sendable {
    let url: URL
    let title: String?
}

@MainActor
@Observable
final class DiggerPageTracker {
    static let shared = DiggerPageTracker()

    private(set) var bandcampPage: DiggerBandcampPageContext?
    private(set) var section: String?

    func show(_ page: DiggerBandcampPageContext) {
        self.bandcampPage = page
    }

    func hide(_ url: URL) {
        guard self.bandcampPage?.url == url else { return }
        self.bandcampPage = nil
    }

    func setSection(_ section: String?) {
        self.section = section
    }
}
