import DiggerKit
import SwiftUI

struct DiggerDiggingCardContent: View {
    let payload: DiggerToolPayload
    let origin: DiggerOrigin
    let visibleRows: Int

    var body: some View {
        switch self.payload {
        case let .memory(results):
            self.memory(results)
        case let .memoryWrite(write):
            Self.line([Self.memoryWriteText(write.status), write.title, write.artist, write.count.map(String.init)].compactMap(\.self))
        case let .influence(list):
            self.listStatus(list.status, isEmpty: list.releases.isEmpty && list.influences.isEmpty)
            self.influence(list)
        case let .forYou(list):
            self.listStatus(list.status, isEmpty: list.picks.isEmpty)
            self.releases(list.picks.map { pick in
                DiggerRelease(
                    kind: .album,
                    title: pick.title,
                    artist: pick.artist,
                    url: pick.url,
                    artURL: pick.artURL,
                    supportersText: pick.reason
                )
            })
        case let .chores(result):
            self.chores(result)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func memory(_ results: DiggerMemoryResults) -> some View {
        ForEach(results.finds.prefix(self.visibleRows), id: \.id) { find in
            Self.line([find.artist.map { "\($0) – \(find.title)" } ?? find.title, find.liked ? "♥" : nil, find.verdict].compactMap(\.self))
        }
        self.more(results.finds.count)
        if !results.crates.isEmpty {
            Text(String(localized: "Crates"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(results.crates.prefix(self.visibleRows), id: \.id) { crate in
                Self.line([crate.name, String(crate.entryCount)])
            }
        }
    }

    @ViewBuilder
    private func influence(_ list: DiggerInfluenceList) -> some View {
        if !list.releases.isEmpty {
            Text(String(localized: "New releases"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            self.releases(list.releases.map { release in
                DiggerRelease(
                    kind: .album,
                    title: release.title,
                    artist: release.artist,
                    url: release.url,
                    artURL: release.artURL,
                    format: release.format
                )
            })
        }
        if !list.influences.isEmpty {
            Text(String(localized: "Influences to follow"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(Array(list.influences.prefix(self.visibleRows).enumerated()), id: \.offset) { _, candidate in
                Self.line([candidate.name, candidate.reasons.first].compactMap(\.self))
            }
        }
    }

    @ViewBuilder
    private func chores(_ result: DiggerChoreResult) -> some View {
        Self.line([result.chore, result.engine, String(result.itemCount)])
        if let ranked = result.ranked {
            ForEach(Array(ranked.prefix(self.visibleRows).enumerated()), id: \.offset) { index, entry in
                Self.line(["\(index + 1).", entry.artist.map { "\($0) – \(entry.title)" } ?? entry.title, entry.reason].compactMap(\.self))
            }
        }
        if let groups = result.duplicates {
            ForEach(Array(groups.prefix(self.visibleRows).enumerated()), id: \.offset) { _, group in
                Self.line([group.map(\.title).joined(separator: " = ")])
            }
        }
        if let tags = result.tags, !tags.isEmpty {
            Self.line([tags.prefix(10).map { "\($0.tag) (\($0.count))" }.joined(separator: ", ")])
        }
        if let summary = result.summary {
            Text(verbatim: summary)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func releases(_ releases: [DiggerRelease]) -> some View {
        ForEach(Array(releases.prefix(self.visibleRows).enumerated()), id: \.offset) { _, release in
            DiggerReleaseRow(release: release, origin: self.origin)
        }
        self.more(releases.count)
    }

    @ViewBuilder
    private func more(_ count: Int) -> some View {
        if count > self.visibleRows {
            Text(verbatim: "+\(count - self.visibleRows)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func listStatus(_ status: String, isEmpty: Bool) -> some View {
        if let text = Self.listStatusText(status), isEmpty || status == DiggerListStatus.loading {
            Self.line([text])
        }
    }

    static func listStatusText(_ status: String) -> String? {
        switch status {
        case DiggerListStatus.loading:
            String(localized: "Still loading from Bandcamp. DIGGER can ask again in a minute.")
        case DiggerListStatus.notSignedIn:
            String(localized: "Sign in to Bandcamp first.")
        case DiggerListStatus.empty:
            String(localized: "Nothing here yet.")
        default:
            nil
        }
    }

    static func memoryWriteText(_ status: String) -> String {
        switch status {
        case DiggerMemoryWrite.Status.added:
            String(localized: "Saved to Finds")
        case DiggerMemoryWrite.Status.alreadyInMemory:
            String(localized: "Already in your Finds")
        case DiggerMemoryWrite.Status.noteAdded:
            String(localized: "DIGGER note added")
        case DiggerMemoryWrite.Status.suggested:
            String(localized: "Suggested for a crate")
        default:
            status
        }
    }

    static func actionStatusText(_ status: String) -> String? {
        switch status {
        case DiggerLikeStatus.liked:
            String(localized: "Liked")
        case DiggerLikeStatus.alreadyLiked:
            String(localized: "Already liked")
        case DiggerLikeStatus.declined:
            String(localized: "You said no")
        case DiggerLikeStatus.savedToMemory:
            String(localized: "Saved to Finds only")
        case DiggerLikeStatus.pending:
            String(localized: "A like for this release is already on its way")
        case DiggerActionResult.WishlistStatus.added:
            String(localized: "Added to your Bandcamp wishlist")
        case DiggerActionResult.WishlistStatus.alreadyWishlisted:
            String(localized: "Already in your Bandcamp wishlist")
        case DiggerActionResult.WishlistStatus.notSignedIn:
            String(localized: "Sign in to Bandcamp first.")
        default:
            nil
        }
    }

    private static func line(_ parts: [String]) -> some View {
        Text(verbatim: parts.filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }
}
