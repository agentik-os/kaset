import SwiftUI

struct DiggingVersionsBoard: Equatable {
    var pinned: [DigFind]
    var unchecked: [DigFind]

    init(finds: [DigFind]) {
        let candidates = finds.filter { $0.pinnedRelease != nil || $0.subject.supportsVersionCheck }
            .sorted { $0.updatedAt > $1.updatedAt }
        self.pinned = candidates.filter { $0.pinnedRelease != nil }
        self.unchecked = candidates.filter { $0.pinnedRelease == nil }
    }

    var isEmpty: Bool {
        self.pinned.isEmpty && self.unchecked.isEmpty
    }
}

struct DiggingVersionsView: View {
    @State private var store = DiggingMemoryStore.shared

    var body: some View {
        let board = DiggingVersionsBoard(finds: self.store.finds)
        Group {
            if board.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "No versions to check yet"), systemImage: "opticaldisc")
                } description: {
                    Text(String(localized: "Save tracks to Finds, then use Which record? to pin the exact pressing. Pinned and unchecked finds appear here."))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if !board.pinned.isEmpty {
                        Section(String(localized: "Pinned records")) {
                            ForEach(board.pinned) { find in
                                self.row(find)
                            }
                        }
                    }
                    if !board.unchecked.isEmpty {
                        Section(String(localized: "Not checked yet")) {
                            ForEach(board.unchecked) { find in
                                self.row(find)
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .accessibilityIdentifier(AccessibilityID.Digging.versionsList)
            }
        }
        .navigationTitle(String(localized: "Versions"))
    }

    private func row(_ find: DigFind) -> some View {
        HStack(spacing: 12) {
            DigFindArtwork(find: find, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(find.subject.displayTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let artist = find.subject.artist, !artist.isEmpty {
                    Text(artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let pin = find.pinnedRelease {
                    PinnedReleaseBadge(pin: pin, compact: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if find.subject.supportsVersionCheck {
                Button(String(localized: "Which record?")) {
                    VersionCheckPresenter.shared.present(VersionCheckRequest(find: find))
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }
}
