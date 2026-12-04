import SwiftUI

struct SceneSectionTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(self.title)
                .font(.title3.weight(.semibold))
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SceneSourceBadges: View {
    let sources: [SceneSource]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(Set(self.sources)).sorted { $0.rawValue < $1.rawValue }, id: \.self) { source in
                Text(source.shortName)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
                    .help(String(localized: "Documented by \(source.displayName)"))
            }
        }
    }
}

struct SceneDateBlock: View {
    let event: SceneEvent

    var body: some View {
        VStack(spacing: 0) {
            if let date = self.event.day?.date(in: SceneEventMerger.calendar) {
                Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PackageResourceLookup.brandAccent)
                Text(date.formatted(.dateTime.day()))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                Text(date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "calendar.badge.questionmark")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 48)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}

struct SceneEventRow: View {
    let event: SceneEvent
    var seeds: [SceneSeed] = []
    var reason: String?
    var origin: SceneArtistRef?

    @State private var showsWhy = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            NavigationLink(value: SceneRoute.event(self.event.id, origin: self.origin)) {
                HStack(alignment: .center, spacing: 12) {
                    SceneDateBlock(event: self.event)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(self.event.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(2)
                            if self.event.isFestival {
                                SceneTag(text: String(localized: "Festival"))
                            }
                        }
                        if let place = self.event.venue?.placeLine, !place.isEmpty, place != self.event.title {
                            Text(place)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let reason, !reason.isEmpty {
                            Text(reason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else if self.event.size > 1 {
                            Text(self.lineupPreview)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        if self.event.datePrecision == .inferredYear {
                            Text(String(localized: "Year inferred"))
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            SceneSourceBadges(sources: self.event.sources.map(\.source))
            if !self.seeds.isEmpty || self.reason != nil {
                Button(String(localized: "Why?")) {
                    self.showsWhy = true
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: self.$showsWhy) {
            SceneWhySheet(
                title: self.event.title,
                documented: SceneWhySheet.facts(for: self.event, seeds: self.seeds),
                computed: self.reason.map { [$0] } ?? [],
                score: nil,
                independentContexts: nil
            )
        }
    }

    private var lineupPreview: String {
        self.event.lineup.prefix(5).map(\.displayName).joined(separator: ", ")
    }
}

struct SceneTag: View {
    let text: String

    var body: some View {
        Text(self.text.uppercased())
            .font(.system(size: 9, weight: .heavy))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(PackageResourceLookup.brandAccent.opacity(0.18), in: .capsule)
            .foregroundStyle(PackageResourceLookup.brandAccent)
    }
}

struct SceneArtistChip: View {
    let ref: SceneArtistRef
    var isLive = false
    var detail: String?
    var origin: SceneArtistRef?

    var body: some View {
        NavigationLink(value: SceneRoute.artist(self.ref)) {
            HStack(spacing: 5) {
                Text(self.ref.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                if self.isLive {
                    SceneTag(text: String(localized: "LIVE"))
                }
                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .compatGlass(interactive: true, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

struct SceneUnlinkedChip: View {
    let name: String
    var isLive = false

    var body: some View {
        HStack(spacing: 5) {
            Text(self.name)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            if self.isLive {
                SceneTag(text: String(localized: "LIVE"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .overlay(Capsule().strokeBorder(.quaternary))
        .help(String(localized: "Not linked to an artist page by the source"))
    }
}

struct SceneWhySheet: View {
    let title: String
    let documented: [String]
    let computed: [String]
    let score: Double?
    let independentContexts: Int?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(self.title)
                .font(.headline)
            if !self.documented.isEmpty {
                GroupBox(String(localized: "Documented")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(self.documented, id: \.self) { fact in
                            Label(fact, systemImage: "doc.text")
                                .font(.callout)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(4)
                }
            }
            if !self.computed.isEmpty || self.score != nil {
                GroupBox(String(localized: "Computed by Kaset")) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(self.computed, id: \.self) { line in
                            Text(line)
                                .font(.callout)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let independentContexts {
                            Text(String(localized: "\(independentContexts) independent contexts"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let score {
                            Text(String(localized: "Score \(score.formatted(.number.precision(.fractionLength(2))))"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(String(localized: "Small, precise contexts (B2B, same room, small club nights) count more than big lineups. Artists who play everywhere are weighted down, and contexts from the same promoter or festival count once."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(4)
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "Done")) {
                    self.dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    static func facts(for event: SceneEvent, seeds: [SceneSeed]) -> [String] {
        var facts: [String] = []
        let when = event.day.map(SceneProximityEngine.format) ?? ""
        for slot in event.lineup.prefix(8) {
            let evidence = SceneEvidence(
                kind: .performs,
                subject: slot.displayName,
                object: [event.title, event.venue?.city].compactMap(\.self).joined(separator: ", "),
                detail: when.isEmpty ? nil : when,
                source: event.primarySource ?? .musicBrainz,
                sourceURL: event.sources.first?.url,
                fetchedAt: event.fetchedAt,
                assertedDay: event.day,
                datePrecision: event.datePrecision
            )
            facts.append(evidence.text)
        }
        for record in event.sources {
            facts.append(String(localized: "Source: \(record.source.displayName), updated \(record.fetchedAt.formatted(.relative(presentation: .named)))"))
        }
        if event.datePrecision == .inferredYear {
            facts.append(String(localized: "Year inferred"))
        }
        for seed in seeds {
            facts.append(seed.origin.reason(for: seed.artist.name))
        }
        return facts
    }
}

struct SceneBandcampButton: View {
    let url: URL
    @Environment(\.sceneHost) private var host

    var body: some View {
        if self.host == .bandcamp {
            NavigationLink(value: BandcampRoute.band(BandcampClient.bandRoot(of: self.url))) {
                Label(String(localized: "Bandcamp"), systemImage: "music.note.house")
            }
            .buttonStyle(.bordered)
        } else {
            Button {
                BandcampNavigator.shared.open(self.url)
            } label: {
                Label(String(localized: "Bandcamp"), systemImage: "music.note.house")
            }
            .buttonStyle(.bordered)
        }
    }
}

struct SceneExternalLinks: View {
    let links: [SceneLink]

    var body: some View {
        ForEach(self.links) { link in
            Button {
                NSWorkspace.shared.open(link.url)
            } label: {
                Label(link.title, systemImage: "arrow.up.right.square")
            }
            .buttonStyle(.bordered)
        }
    }
}

struct SceneAttributionFooter: View {
    let sources: Set<SceneSource>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !self.sources.isEmpty {
                Text(String(localized: "Sources searched: \(self.sources.map(\.displayName).sorted().joined(separator: ", "))"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if self.sources.contains(.discogs) {
                DiscogsAttribution()
            }
            if self.sources.contains(.musicBrainz) {
                Text(String(localized: "Event and artist data from MusicBrainz (CC0)"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct SceneLoadingRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(self.text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct SceneEventSection: View {
    let title: String
    let events: [SceneEvent]
    var origin: SceneArtistRef?
    var emptyText: String?
    var limit = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SceneSectionTitle(title: self.title)
            if self.events.isEmpty {
                if let emptyText {
                    Text(emptyText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(self.events.prefix(self.limit)) { event in
                        SceneEventRow(event: event, origin: self.origin)
                        Divider()
                    }
                }
            }
        }
    }
}
