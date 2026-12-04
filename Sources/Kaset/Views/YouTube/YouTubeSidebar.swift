import SwiftUI

struct YouTubeSidebar: View {
    @Binding var selection: YouTubeNavigationItem?
    var onReselect: ((YouTubeNavigationItem) -> Void)?
    @Environment(AuthService.self) private var authService

    var body: some View {
        List {
            Section {
                self.row(for: .search)
                self.row(for: .home)
                if self.hasPersonalAccount {
                    self.row(for: .subscriptions)
                }
            }

            Section(String(localized: "Discover")) {
                self.row(for: .explore)
                self.row(for: .shorts)
            }

            DiggingSidebarSection(
                host: .youtube,
                isSelected: { destination in
                    YouTubeNavigationItem(digging: destination).map { self.selection == $0 } ?? false
                },
                select: { destination in
                    if let item = YouTubeNavigationItem(digging: destination) {
                        self.select(item)
                    }
                }
            )

            if self.hasPersonalAccount {
                Section(String(localized: "Collection")) {
                    self.row(for: .likedVideos)
                    self.row(for: .watchLater)
                    self.row(for: .playlists)
                    self.row(for: .history)
                }
            }
        }
        .listStyle(.sidebar)
        .compatTranslucentSidebar()
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.container)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooterView()
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
    }

    private var hasPersonalAccount: Bool {
        self.authService.hasPersonalAccount
    }

    private func row(for item: YouTubeNavigationItem) -> some View {
        KasetSidebarRow(
            title: item.displayName,
            systemImage: item.icon,
            isSelected: self.selection == item
        ) {
            self.select(item)
        }
        .accessibilityIdentifier(AccessibilityID.YouTubeSidebar.item(for: item))
    }

    private func select(_ item: YouTubeNavigationItem) {
        if self.selection == item {
            self.onReselect?(item)
            HapticService.navigation()
            return
        }
        self.selection = item
        HapticService.navigation()
    }
}

extension YouTubeNavigationItem {
    init?(digging destination: DiggingDestination) {
        switch destination {
        case .finds: self = .diggingFinds
        case .crates: self = .diggingCrates
        case .nights: self = .diggingNights
        case .scenes: self = .diggingScenes
        case .versions: self = .diggingVersions
        case .watchList: self = .diggingWatchList
        case .influence, .communityPurchases, .communityWishlist: return nil
        }
    }

    var diggingDestination: DiggingDestination? {
        DiggingDestination.allCases.first { YouTubeNavigationItem(digging: $0) == self }
    }
}

extension AccessibilityID {
    enum YouTubeSidebar {
        static let container = "youtubeSidebar"

        static func item(for item: YouTubeNavigationItem) -> String {
            "youtubeSidebar.\(item.rawValue)"
        }
    }
}

#Preview {
    YouTubeSidebar(selection: .constant(.home))
        .frame(width: 220)
        .environment(AuthService())
}
