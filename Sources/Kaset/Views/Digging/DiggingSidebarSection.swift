import SwiftUI

enum DiggingDestination: String, CaseIterable, Hashable, Identifiable {
    case finds
    case crates
    case nights
    case scenes

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .finds: String(localized: "Finds")
        case .crates: String(localized: "Crates")
        case .nights: String(localized: "Next nights")
        case .scenes: String(localized: "Scenes")
        }
    }

    var icon: String {
        switch self {
        case .finds: "tray.full"
        case .crates: "square.stack.3d.up"
        case .nights: "calendar"
        case .scenes: "point.3.connected.trianglepath.dotted"
        }
    }
}

enum DiggingHost: Hashable {
    case music
    case youtube
    case bandcamp
}

struct DiggingSidebarSection<Leading: View, Trailing: View>: View {
    let isSelected: (DiggingDestination) -> Bool
    let select: (DiggingDestination) -> Void
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    @State private var store = DiggingMemoryStore.shared

    init(
        isSelected: @escaping (DiggingDestination) -> Bool,
        select: @escaping (DiggingDestination) -> Void,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.isSelected = isSelected
        self.select = select
        self.leading = leading
        self.trailing = trailing
    }

    var body: some View {
        Section(String(localized: "Digging")) {
            self.leading()
            ForEach(DiggingDestination.allCases) { destination in
                self.row(for: destination)
            }
            self.trailing()
        }
    }

    @ViewBuilder
    private func row(for destination: DiggingDestination) -> some View {
        let row = KasetSidebarRow(
            title: destination.displayName,
            systemImage: destination.icon,
            isSelected: self.isSelected(destination)
        ) {
            self.select(destination)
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
        switch self.destination {
        case .finds:
            DiggingFindsView(host: self.host)
        case .crates:
            DiggingCratesView(host: self.host)
        case .nights:
            if self.host == .bandcamp {
                NextNightsView(host: self.host)
            } else {
                NextNightsView(host: self.host)
                    .sceneNavigationDestinations(host: self.host)
            }
        case .scenes:
            if self.host == .bandcamp {
                ScenesHomeView(host: self.host)
            } else {
                ScenesHomeView(host: self.host)
                    .sceneNavigationDestinations(host: self.host)
            }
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
        static let likeButton = "digging.likeButton"

        static func sidebarItem(_ destination: DiggingDestination) -> String {
            "digging.sidebar.\(destination.rawValue)"
        }
    }
}
