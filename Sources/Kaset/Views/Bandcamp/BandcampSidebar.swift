import SwiftUI

enum BandcampSection: String, CaseIterable, Identifiable, Hashable {
    case discover
    case vinyl
    case search
    case collection
    case wishlist
    case following
    case forYou
    case influence
    case watchlist
    case diggingFinds
    case diggingCrates
    case diggingNights
    case diggingScenes
    case diggingVersions
    case communityPurchases
    case communityWishlist

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .discover: String(localized: "Discover")
        case .vinyl: String(localized: "Vinyl")
        case .search: String(localized: "Search")
        case .collection: String(localized: "Purchases")
        case .wishlist: String(localized: "Wishlist")
        case .following: String(localized: "Following")
        case .forYou: String(localized: "For you")
        case .influence: String(localized: "Influence")
        case .watchlist: String(localized: "Watch list")
        case .diggingFinds: DiggingDestination.finds.displayName
        case .diggingCrates: DiggingDestination.crates.displayName
        case .diggingNights: DiggingDestination.nights.displayName
        case .diggingScenes: DiggingDestination.scenes.displayName
        case .diggingVersions: DiggingDestination.versions.displayName
        case .communityPurchases: String(localized: "Community purchases")
        case .communityWishlist: String(localized: "Community wishlist")
        }
    }

    var icon: String {
        switch self {
        case .discover: "sparkles"
        case .vinyl: "record.circle"
        case .search: "magnifyingglass"
        case .collection: "bag"
        case .wishlist: "heart"
        case .following: "person.2"
        case .forYou: "wand.and.stars"
        case .influence: "dot.radiowaves.up.forward"
        case .watchlist: "binoculars"
        case .diggingFinds: DiggingDestination.finds.icon
        case .diggingCrates: DiggingDestination.crates.icon
        case .diggingNights: DiggingDestination.nights.icon
        case .diggingScenes: DiggingDestination.scenes.icon
        case .diggingVersions: DiggingDestination.versions.icon
        case .communityPurchases: "person.3"
        case .communityWishlist: "heart.circle"
        }
    }
}

extension BandcampSection {
    init(digging destination: DiggingDestination) {
        switch destination {
        case .finds: self = .diggingFinds
        case .crates: self = .diggingCrates
        case .nights: self = .diggingNights
        case .scenes: self = .diggingScenes
        case .versions: self = .diggingVersions
        case .influence: self = .influence
        case .watchList: self = .watchlist
        case .communityPurchases: self = .communityPurchases
        case .communityWishlist: self = .communityWishlist
        }
    }

    var diggingDestination: DiggingDestination? {
        DiggingDestination.allCases.first { BandcampSection(digging: $0) == self }
    }
}

enum BandcampRoute: Hashable {
    case album(URL)
    case band(URL)
    case fan(URL)
    case tag(BandcampTag)
}

enum BandcampStyle {
    static let accent = Color(red: 0.11, green: 0.63, blue: 0.76)
}

struct BandcampSidebar: View {
    @Binding var selection: BandcampSection

    var body: some View {
        List {
            Section {
                self.row(for: .search)
            }
            DiggingSidebarSection(
                host: .bandcamp,
                isSelected: { self.selection == BandcampSection(digging: $0) },
                select: { destination in
                    self.selection = BandcampSection(digging: destination)
                    HapticService.navigation()
                }
            )
            Section(String(localized: "Dig")) {
                self.row(for: .discover)
                self.row(for: .vinyl)
            }
            Section(String(localized: "Your Bandcamp")) {
                self.row(for: .forYou)
                self.row(for: .collection)
                self.row(for: .wishlist)
                self.row(for: .following)
            }
        }
        .listStyle(.sidebar)
        .compatTranslucentSidebar()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooterView(account: .bandcamp)
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
        .onAppear {
            if let section = BandcampNavigator.shared.consumeSection() {
                self.selection = section
            }
        }
        .onChange(of: BandcampNavigator.shared.sectionRequestID) { _, _ in
            if let section = BandcampNavigator.shared.consumeSection() {
                self.selection = section
            }
        }
        .task {
            BandcampAccount.shared.restore()
            BandcampListeningLog.shared.startAutoHeard()
        }
    }

    private func row(for section: BandcampSection) -> some View {
        KasetSidebarRow(
            title: section.displayName,
            systemImage: section.icon,
            isSelected: self.selection == section
        ) {
            self.selection = section
            HapticService.navigation()
        }
        .accessibilityIdentifier(AccessibilityID.BandcampSidebar.item(for: section))
    }
}

extension AccessibilityID {
    enum BandcampSidebar {
        static let search = "bandcampSidebar.search"
        static let discover = "bandcampSidebar.discover"
        static let vinyl = "bandcampSidebar.vinyl"
        static let forYou = "bandcampSidebar.forYou"
        static let collection = "bandcampSidebar.collection"
        static let wishlist = "bandcampSidebar.wishlist"
        static let following = "bandcampSidebar.following"

        static func item(for section: BandcampSection) -> String {
            switch section {
            case .search: self.search
            case .discover: self.discover
            case .vinyl: self.vinyl
            case .forYou: self.forYou
            case .collection: self.collection
            case .wishlist: self.wishlist
            case .following: self.following
            default: section.diggingDestination.map(AccessibilityID.Digging.sidebarItem) ?? "bandcampSidebar.\(section.rawValue)"
            }
        }
    }
}
