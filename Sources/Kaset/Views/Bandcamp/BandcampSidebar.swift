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
        }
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
            Section(String(localized: "Digging")) {
                self.row(for: .influence)
                self.row(for: .watchlist)
            }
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
    }
}
