import SwiftUI

struct BandcampInfluenceCandidateCard: View {
    let candidate: BandcampInfluenceCandidate
    let model: BandcampInfluenceModel
    let onFollowed: () -> Void
    let onDismiss: () -> Void

    @State private var showsSources = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            self.header
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(self.evidenceLines.prefix(3).enumerated()), id: \.offset) { _, line in
                    Label {
                        Text(line.text)
                            .lineLimit(2)
                    } icon: {
                        Image(systemName: line.symbol)
                            .foregroundStyle(BandcampStyle.accent)
                    }
                    .font(.callout)
                    .help(line.help ?? line.text)
                }
            }
            HStack(spacing: 8) {
                Text(self.sourceFootnote)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Button(String(localized: "Show sources")) {
                    self.showsSources = true
                }
                .buttonStyle(.link)
                .font(.caption)
                .popover(isPresented: self.$showsSources, arrowEdge: .bottom) {
                    self.sources
                }
            }
            if let error = self.model.candidateErrors[self.candidate.bandID] {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            self.actions
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .compatGlass(in: .rect(cornerRadius: 16))
    }

    private var header: some View {
        Group {
            if let url = self.candidate.url {
                NavigationLink(value: BandcampRoute.band(url)) {
                    self.identity
                }
                .buttonStyle(.plain)
            } else {
                self.identity
            }
        }
    }

    private var identity: some View {
        HStack(spacing: 12) {
            BandcampArtwork(url: self.candidate.imageURL, cornerRadius: 999, targetSize: CGSize(width: 160, height: 160))
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(self.candidate.name)
                    .font(.headline)
                    .lineLimit(2)
                Text([
                    self.candidate.isLabel ? String(localized: "Label") : String(localized: "Artist"),
                    self.candidate.location,
                ].compactMap(\.self).joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 8) {
            let isFollowing = self.model.isFollowing(self.candidate)
            let isWorking = self.model.followingInProgress.contains(self.candidate.bandID)
            Button {
                Task {
                    if await self.model.follow(self.candidate) {
                        self.onFollowed()
                    }
                }
            } label: {
                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                } else if isFollowing {
                    Label(String(localized: "Following"), systemImage: "checkmark")
                } else {
                    Label(String(localized: "Follow"), systemImage: "plus")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(BandcampStyle.accent)
            .disabled(isFollowing || isWorking || self.candidate.url == nil)

            Button {
                Task {
                    await self.model.preview(self.candidate)
                }
            } label: {
                if self.model.previewing.contains(self.candidate.bandID) {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(String(localized: "Preview"), systemImage: "play.fill")
                }
            }
            .buttonStyle(.bordered)

            Spacer(minLength: 0)

            Button {
                self.onDismiss()
            } label: {
                Label(String(localized: "Not interested"), systemImage: "xmark")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Not interested"))
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Show sources"))
                .font(.headline)
            ForEach(self.candidate.seeds, id: \.key) { seed in
                Button {
                    self.showsSources = false
                    BandcampNavigator.shared.push(.album(seed.url))
                } label: {
                    Label(seed.title, systemImage: "record.circle")
                }
                .buttonStyle(.link)
            }
            ForEach(self.candidate.rosterLabels, id: \.url) { label in
                Button {
                    self.showsSources = false
                    BandcampNavigator.shared.push(.band(label.url))
                } label: {
                    Label(label.name, systemImage: "building.columns")
                }
                .buttonStyle(.link)
            }
            if !self.candidate.creditedArtists.isEmpty {
                Label(self.candidate.creditedArtists.joined(separator: ", "), systemImage: "person.2")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(minWidth: 240, alignment: .leading)
    }

    private struct EvidenceLine {
        let symbol: String
        let text: String
        let help: String?
    }

    private var evidenceLines: [EvidenceLine] {
        var lines: [EvidenceLine] = []
        let records = self.candidate.recordSeeds
        if !records.isEmpty {
            lines.append(EvidenceLine(
                symbol: "record.circle",
                text: String(localized: "Recommended on \(records.count) of your records"),
                help: records.map(\.title).joined(separator: "\n")
            ))
        }
        let followedReleases = self.candidate.followedReleaseSeeds
        if !followedReleases.isEmpty {
            lines.append(EvidenceLine(
                symbol: "sparkles",
                text: String(localized: "Recommended with \(followedReleases.count) new releases you follow"),
                help: followedReleases.map(\.title).joined(separator: "\n")
            ))
        }
        if let support = self.candidate.strongestSupport {
            lines.append(EvidenceLine(
                symbol: "person.3",
                text: String(localized: "\(support.count) fans who own “\(support.seedTitle)” also bought it"),
                help: nil
            ))
        }
        let labels = self.candidate.rosterLabels
        if labels.count == 1, let label = labels.first {
            lines.append(EvidenceLine(
                symbol: "building.columns",
                text: String(localized: "On the roster of \(label.name), which you follow"),
                help: nil
            ))
        } else if labels.count > 1 {
            lines.append(EvidenceLine(
                symbol: "building.columns",
                text: String(localized: "On \(labels.count) labels you follow"),
                help: labels.map(\.name).joined(separator: "\n")
            ))
        }
        let artists = self.candidate.creditedArtists
        if !artists.isEmpty {
            lines.append(EvidenceLine(
                symbol: "person.2",
                text: String(localized: "Releases \(artists.count) artists you follow: \(artists.joined(separator: ", "))"),
                help: artists.joined(separator: "\n")
            ))
        }
        return lines
    }

    private var sourceFootnote: String {
        if !self.candidate.seeds.isEmpty {
            return String(localized: "Source: Bandcamp recommendations")
        }
        if !self.candidate.rosterLabels.isEmpty {
            return String(localized: "Source: Bandcamp label roster")
        }
        return String(localized: "Source: Bandcamp release credits")
    }
}
