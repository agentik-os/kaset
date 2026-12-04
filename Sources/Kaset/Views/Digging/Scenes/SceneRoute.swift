import SwiftUI

enum SceneRoute: Hashable {
    case artist(SceneArtistRef)
    case event(String, origin: SceneArtistRef?)
    case venue(SceneVenue)
    case promoter(ScenePromoter)
    case label(SceneLabelRef)
}

extension SceneRoute {
    init(similar item: SceneSimilarItem) {
        switch item.kind {
        case .artist: self = .artist(item.artistRef)
        case .label: self = .label(item.labelRef)
        }
    }
}

extension EnvironmentValues {
    @Entry var sceneHost: DiggingHost = .music
}

struct SceneRouteView: View {
    let route: SceneRoute
    let host: DiggingHost

    var body: some View {
        Group {
            switch self.route {
            case let .artist(ref):
                SceneArtistView(ref: ref)
            case let .event(id, origin):
                SceneEventView(eventID: id, origin: origin)
            case let .venue(venue):
                SceneEventListView(subject: .venue(venue))
            case let .promoter(promoter):
                SceneEventListView(subject: .promoter(promoter))
            case let .label(label):
                SceneLabelView(label: label)
            }
        }
        .environment(\.sceneHost, self.host)
    }
}

extension View {
    @ViewBuilder
    func sceneNavigationDestinations(host: DiggingHost) -> some View {
        switch host {
        case .youtube:
            self.navigationDestination(for: SceneRoute.self) { route in
                SceneRouteView(route: route, host: host)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .youtubePagePlayerBarInset()
            }
            .environment(\.sceneHost, host)
        case .music, .bandcamp:
            self.navigationDestination(for: SceneRoute.self) { route in
                SceneRouteView(route: route, host: host)
            }
            .environment(\.sceneHost, host)
        }
    }
}

enum SceneLinkOuts {
    static func links(query: String, city: String?) -> [SceneLink] {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?"))) ?? query
        var links: [SceneLink] = []
        if let url = URL(string: "https://ra.co/search?query=\(encoded)") {
            links.append(SceneLink(title: String(localized: "Search on Resident Advisor"), url: url))
        }
        if let url = URL(string: "https://shotgun.live/en/search?q=\(encoded)") {
            links.append(SceneLink(title: String(localized: "Search on Shotgun"), url: url))
        }
        if let url = URL(string: "https://dice.fm/search?query=\(encoded)") {
            links.append(SceneLink(title: String(localized: "Search on Dice"), url: url))
        }
        if let city, !city.isEmpty {
            let slug = SceneIdentity.normalize(city).replacingOccurrences(of: " ", with: "-")
            if let url = URL(string: "https://xceed.me/en/\(slug)/events") {
                links.append(SceneLink(title: String(localized: "Events in \(city) on Xceed"), url: url))
            }
        }
        return links
    }
}

struct SceneLinkOutMenu: View {
    let query: String
    var city: String?

    var body: some View {
        Menu {
            ForEach(SceneLinkOuts.links(query: self.query, city: self.city)) { link in
                Button(link.title) {
                    NSWorkspace.shared.open(link.url)
                }
            }
        } label: {
            Label(String(localized: "Search tickets"), systemImage: "ticket")
        }
        .menuStyle(.button)
        .fixedSize()
        .help(String(localized: "Open a search on Resident Advisor, Shotgun or Dice in your browser"))
    }
}
