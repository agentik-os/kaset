import SwiftUI

enum BandcampSection: String, CaseIterable, Identifiable, Hashable {
    case discover
    case vinyl
    case search

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .discover: String(localized: "Discover")
        case .vinyl: String(localized: "Vinyl")
        case .search: String(localized: "Search")
        }
    }

    var icon: String {
        switch self {
        case .discover: "sparkles"
        case .vinyl: "record.circle"
        case .search: "magnifyingglass"
        }
    }
}

enum BandcampRoute: Hashable {
    case album(URL)
    case band(URL)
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
            Section(String(localized: "Dig")) {
                self.row(for: .discover)
                self.row(for: .vinyl)
            }
        }
        .listStyle(.sidebar)
        .compatTranslucentSidebar()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFooterView()
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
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
