import SwiftUI

enum DiggingDestination: String, CaseIterable, Hashable, Identifiable {
    case finds
    case crates
    case nights
    case scenes
    case versions
    case influence
    case watchList
    case communityPurchases
    case communityWishlist

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .finds: String(localized: "Finds")
        case .crates: String(localized: "Crates")
        case .nights: String(localized: "Next nights")
        case .scenes: String(localized: "Scenes")
        case .versions: String(localized: "Versions")
        case .influence: String(localized: "Influence")
        case .watchList: String(localized: "Watch list")
        case .communityPurchases: String(localized: "Community purchases")
        case .communityWishlist: String(localized: "Community wishlist")
        }
    }

    var icon: String {
        switch self {
        case .finds: "tray.full"
        case .crates: "square.stack.3d.up"
        case .nights: "calendar"
        case .scenes: "point.3.connected.trianglepath.dotted"
        case .versions: "opticaldisc"
        case .influence: "dot.radiowaves.up.forward"
        case .watchList: "binoculars"
        case .communityPurchases: "person.3"
        case .communityWishlist: "heart.circle"
        }
    }

    var bandcampSection: BandcampSection? {
        switch self {
        case .influence: .influence
        case .communityPurchases: .communityPurchases
        case .communityWishlist: .communityWishlist
        case .finds, .crates, .nights, .scenes, .versions, .watchList: nil
        }
    }

    static func rows(for host: DiggingHost, bandcampReachable: Bool) -> [DiggingDestination] {
        guard host != .bandcamp, !bandcampReachable else { return allCases }
        return allCases.filter { $0.bandcampSection == nil }
    }

    func registersSceneRoutes(in host: DiggingHost) -> Bool {
        host != .bandcamp && (self == .nights || self == .scenes)
    }
}

enum DiggingHost: Hashable, CaseIterable {
    case music
    case youtube
    case bandcamp
}

struct DiggingSidebarSection: View {
    let host: DiggingHost
    let isSelected: (DiggingDestination) -> Bool
    let select: (DiggingDestination) -> Void

    @State private var store = DiggingMemoryStore.shared
    @State private var settings = SettingsManager.shared

    var body: some View {
        Section(String(localized: "Digging")) {
            ForEach(DiggingDestination.rows(for: self.host, bandcampReachable: BandcampNavigator.canOpenBandcamp(self.settings))) { destination in
                self.row(for: destination)
            }
        }
    }

    @ViewBuilder
    private func row(for destination: DiggingDestination) -> some View {
        let row = KasetSidebarRow(
            title: destination.displayName,
            systemImage: destination.icon,
            isSelected: self.isSelected(destination)
        ) {
            if self.host != .bandcamp, let section = destination.bandcampSection {
                BandcampNavigator.shared.openSection(section)
                HapticService.navigation()
            } else {
                self.select(destination)
            }
        }
        .accessibilityIdentifier(AccessibilityID.Digging.sidebarItem(destination))

        if destination == .finds, self.store.inboxCount > 0 {
            row.badge(self.store.inboxCount)
        } else {
            row
        }
    }
}

struct DiggingDestinationView: View {
    let destination: DiggingDestination
    let host: DiggingHost

    var body: some View {
        if self.destination.registersSceneRoutes(in: self.host) {
            self.page
                .sceneNavigationDestinations(host: self.host)
        } else {
            self.page
        }
    }

    @ViewBuilder
    private var page: some View {
        switch self.destination {
        case .finds:
            DiggingFindsView(host: self.host)
        case .crates:
            DiggingCratesView(host: self.host)
        case .nights:
            NextNightsView(host: self.host)
        case .scenes:
            ScenesHomeView(host: self.host)
        case .versions:
            DiggingVersionsView()
        case .influence:
            BandcampInfluenceView()
        case .watchList:
            VinylWatchListView()
        case .communityPurchases:
            BandcampCommunityView(kind: .purchases)
        case .communityWishlist:
            BandcampCommunityView(kind: .wishlist)
        }
    }
}

extension AccessibilityID {
    enum Digging {
        static let toast = "digging.toast"
        static let toastUndoButton = "digging.toast.undo"
        static let findsList = "digging.finds.list"
        static let inspector = "digging.finds.inspector"
        static let cratesGrid = "digging.crates.grid"
        static let versionsList = "digging.versions.list"
        static let likeButton = "digging.likeButton"
        static let coverLikeButton = "digging.coverLikeButton"
        static let immersiveButton = "digging.immersiveButton"

        static func sidebarItem(_ destination: DiggingDestination) -> String {
            "digging.sidebar.\(destination.rawValue)"
        }
    }
}
