import SwiftUI

struct VersionCandidateRow: View {
    let match: VersionMatch
    let isSelected: Bool
    let isCompared: Bool
    let isPinned: Bool
    let onSelect: () -> Void
    let onCheck: () -> Void
    let onToggleCompare: () -> Void

    @State private var showsReasons = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                BandcampArtwork(url: self.match.stub?.thumbURL, cornerRadius: 4, targetSize: CGSize(width: 96, height: 96))
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(self.match.detailLine.isEmpty ? "#\(self.match.id)" : self.match.detailLine)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        if self.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(String(localized: "Pinned"))
                        }
                    }
                    self.chips
                    if let line = self.trackLine {
                        Text(line)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    self.badge
                    self.menu
                }
            }
            if !self.match.reasons.isEmpty {
                DisclosureGroup(isExpanded: self.$showsReasons) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(self.match.reasons.enumerated()), id: \.offset) { _, reason in
                            Text(reason.isFromDiscogs ? String(localized: "Discogs: \(reason.text)") : reason.text)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 56)
                } label: {
                    Text(String(localized: "Why"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.leading, 56)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(self.isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
        }
        .contentShape(.rect)
        .onTapGesture {
            guard self.match.release != nil else { return }
            self.onSelect()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(self.isSelected ? .isSelected : [])
    }

    private var trackLine: String? {
        if let track = self.match.track {
            let length = track.duration.map(VersionMatchReason.clock) ?? String(localized: "no length on Discogs")
            return [track.position, track.title, length].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        if let stub = self.match.stub, self.match.release == nil {
            return stub.formatText
        }
        return nil
    }

    private var chips: some View {
        HStack(spacing: 4) {
            ForEach(self.chipTitles, id: \.self) { title in
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.45), in: .capsule)
            }
            if self.match.release?.isUnofficial == true {
                Text(String(localized: "Unofficial"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.orange.opacity(0.12), in: .capsule)
            }
        }
    }

    private var chipTitles: [String] {
        guard let release = self.match.release else { return [] }
        let interesting: Set = ["12\"", "10\"", "7\"", "LP", "EP", "45 RPM", "33 ⅓ RPM", "White Label", "Promo", "Reissue", "Remastered", "Limited Edition", "Test Pressing"]
        var titles = release.formats.map(\.name).filter { $0 != "Vinyl" }
        titles += release.formatDescriptions.filter(interesting.contains)
        if let colour = release.colourText {
            titles.append(colour)
        }
        var seen = Set<String>()
        return titles.filter { seen.insert($0).inserted }
    }

    @ViewBuilder
    private var badge: some View {
        switch self.match.verdict {
        case .exact:
            Label(self.match.verdict.title, systemImage: "checkmark.seal")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.green)
        case .likely:
            Label(self.match.verdict.title, systemImage: "questionmark.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
        case .otherVersion, .notOnRelease:
            Text(self.match.verdict.title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .unchecked:
            HStack(spacing: 6) {
                Text(self.match.verdict.title)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Button(String(localized: "Check"), action: self.onCheck)
                    .controlSize(.small)
            }
        }
    }

    private var menu: some View {
        Menu {
            if let url = self.match.pageURL {
                Button(String(localized: "Open release on Discogs")) {
                    self.openURL(url)
                }
            }
            if let url = URL(string: "https://www.discogs.com/sell/release/\(self.match.id)") {
                Button(String(localized: "See copies on Discogs")) {
                    self.openURL(url)
                }
            }
            if self.match.release != nil {
                Divider()
                Toggle(String(localized: "Compare"), isOn: Binding(get: { self.isCompared }, set: { _ in self.onToggleCompare() }))
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(String(localized: "More"))
    }
}
