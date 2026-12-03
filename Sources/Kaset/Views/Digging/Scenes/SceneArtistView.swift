import SwiftUI

enum ScenePastFilter: String, CaseIterable, Identifiable {
    case all
    case clubs
    case festivals
    case b2b
    case live

    var id: String {
        self.rawValue
    }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .clubs: String(localized: "Clubs")
        case .festivals: String(localized: "Festivals")
        case .b2b: String(localized: "B2B")
        case .live: String(localized: "Live")
        }
    }

    func matches(_ event: SceneEvent, artistKey: String) -> Bool {
        let slot = event.lineup.first { SceneIdentity.key(for: $0.displayName) == artistKey }
        switch self {
        case .all: return true
        case .clubs: return !event.isFestival
        case .festivals: return event.isFestival
        case .b2b: return slot?.b2bGroup != nil
        case .live: return slot?.isLive == true
        }
    }
}

struct SceneArtistView: View {
    let ref: SceneArtistRef

    @State private var page = SceneLoader<SceneArtistPage>()
    @State private var similar = SceneLoader<SceneSimilarResult>()
    @State private var pastFilter: ScenePastFilter = .all
    @State private var whyItem: SceneProximity?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let page = self.page.value {
                    self.header(page.artist)
                    if !page.artist.candidates.isEmpty {
                        self.possibleMatches(page.artist)
                    }
                    SceneEventSection(
                        title: String(localized: "Upcoming"),
                        events: page.upcoming,
                        origin: page.artist.ref,
                        emptyText: String(localized: "No upcoming dates in the sources that are turned on.")
                    )
                    self.past(page)
                    self.close(page)
                    SceneSimilarSection(result: self.similar.value, isLoading: self.similar.isLoading)
                    if !page.artist.related.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SceneSectionTitle(
                                title: String(localized: "Resident Advisor lists as related"),
                                subtitle: String(localized: "Computed by Resident Advisor, not by Kaset")
                            )
                            DigFlowLayout(spacing: 6) {
                                ForEach(page.artist.related) { other in
                                    SceneArtistChip(ref: other)
                                }
                            }
                        }
                    }
                    self.labels(page.artist)
                    self.aliases(page.artist)
                    SceneAttributionFooter(sources: page.sources)
                } else {
                    Text(self.ref.name)
                        .font(.largeTitle.bold())
                    SceneLoadingRow(text: String(localized: "Reading MusicBrainz, Bandcamp and Discogs…"))
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(self.ref.name)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await self.load(force: true) }
                } label: {
                    Label(String(localized: "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(self.page.isLoading)
            }
        }
        .task(id: self.ref.key) {
            await self.load(force: false)
        }
        .sheet(item: self.$whyItem) { proximity in
            SceneWhySheet(
                title: proximity.candidate.name,
                documented: proximity.topContexts.map { hit in
                    [hit.context.title, hit.context.place, hit.context.day.map(SceneProximityEngine.format), hit.context.source.displayName]
                        .compactMap(\.self).joined(separator: " · ")
                },
                computed: [SceneProximityEngine.reason(for: proximity)],
                score: proximity.score,
                independentContexts: proximity.independentContexts
            )
        }
    }

    private func load(force: Bool) async {
        let ref = self.ref
        let repository = SceneRepository.shared
        if !force, let cached = await repository.cachedArtistPage(ref) {
            self.page.preview(cached, key: ref.key)
        }
        await self.page.load(key: ref.key, force: force) {
            await repository.artistPage(ref, force: force, enrich: false)
        }
        guard let artist = self.page.value?.artist else { return }
        let enriched = await repository.enrichedArtistPage(artist)
        guard !Task.isCancelled else { return }
        self.page.replace(enriched, key: ref.key)
        await self.similar.load(key: ref.key, force: force) {
            await repository.similar(subjectName: artist.name, isLabel: false, artist: artist, recommendations: [], roster: [])
        }
    }

    private func header(_ artist: SceneArtist) -> some View {
        HStack(alignment: .top, spacing: 18) {
            SceneInitialsArtwork(name: artist.name, url: artist.imageURL, isRound: true)
                .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 6) {
                Text(artist.name)
                    .font(.largeTitle.bold())
                HStack(spacing: 8) {
                    if let country = artist.countryCode {
                        Text(SceneIdentity.countryName(for: country))
                            .foregroundStyle(.secondary)
                    }
                    if artist.confidence == .nameOnly, artist.mbid == nil, artist.raSlug == nil, artist.discogsID == nil {
                        Text(String(localized: "Not matched in any source yet"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                let alsoAs = artist.aliases.filter { $0.kind == .alias }.prefix(4).map(\.name)
                if !alsoAs.isEmpty {
                    Text(String(localized: "Also as \(alsoAs.joined(separator: ", "))"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if let url = artist.bandcampURL {
                        SceneBandcampButton(url: url)
                    }
                    SceneExternalLinks(links: artist.links)
                    SceneLinkOutMenu(query: artist.name)
                }
                .padding(.top, 4)
            }
        }
    }

    private func possibleMatches(_ artist: SceneArtist) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SceneSectionTitle(
                title: String(localized: "Possible matches"),
                subtitle: String(localized: "Same name, but no source confirms it is the same artist.")
            )
            ForEach(artist.candidates) { candidate in
                HStack {
                    Text(String(localized: "Is this \(artist.name)?"))
                    Text([candidate.source.displayName, candidate.detail].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                    if let url = candidate.url {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            Image(systemName: "arrow.up.right.square")
                        }
                        .buttonStyle(.borderless)
                    }
                    Spacer()
                    Button(String(localized: "Confirm")) {
                        Task {
                            await SceneRepository.shared.confirm(candidate, for: artist.id)
                            await self.load(force: true)
                        }
                    }
                    Button(String(localized: "Not this artist")) {
                        Task {
                            await SceneRepository.shared.reject(candidate, for: artist.id)
                            await self.load(force: true)
                        }
                    }
                }
                .font(.callout)
            }
        }
        .padding(12)
        .compatGlass(in: .rect(cornerRadius: 12))
    }

    @ViewBuilder
    private func past(_ page: SceneArtistPage) -> some View {
        let key = page.artist.id
        let filtered = page.past.filter { self.pastFilter.matches($0, artistKey: key) }
        let byYear = Dictionary(grouping: filtered) { $0.day?.year ?? 0 }
        VStack(alignment: .leading, spacing: 10) {
            SceneSectionTitle(title: String(localized: "Past contexts"), subtitle: String(localized: "Nights, festivals and stages where this artist played"))
            HStack(spacing: 6) {
                ForEach(ScenePastFilter.allCases) { filter in
                    DigChip(title: filter.title, isSelected: self.pastFilter == filter) {
                        self.pastFilter = filter
                    }
                }
            }
            if filtered.isEmpty {
                Text(String(localized: "Nothing documented yet."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(byYear.keys.sorted(by: >), id: \.self) { year in
                VStack(alignment: .leading, spacing: 2) {
                    Text(year == 0 ? String(localized: "Undated") : String(year))
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    ForEach((byYear[year] ?? []).prefix(30)) { event in
                        SceneEventRow(event: event, origin: page.artist.ref)
                        Divider()
                    }
                }
            }
        }
    }

    private func close(_ page: SceneArtistPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SceneSectionTitle(
                title: String(localized: "Close in the scene"),
                subtitle: String(localized: "Artists who shared small, precise contexts with \(page.artist.name)")
            )
            if page.close.isEmpty {
                Text(String(localized: "Open a few nights or festivals to fill this in. Kaset only counts documented line-ups."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(page.close) { proximity in
                        VStack(alignment: .leading, spacing: 4) {
                            SceneArtistChip(ref: proximity.candidate)
                            Text(SceneProximityEngine.reason(for: proximity))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                            Button(String(localized: "Why?")) {
                                self.whyItem = proximity
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func labels(_ artist: SceneArtist) -> some View {
        if !artist.labels.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SceneSectionTitle(title: String(localized: "Labels"))
                DigFlowLayout(spacing: 6) {
                    ForEach(artist.labels) { label in
                        SceneLabelChip(label: label)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func aliases(_ artist: SceneArtist) -> some View {
        let others = artist.aliases.filter { $0.kind != .realName }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SceneSectionTitle(title: String(localized: "Aliases & groups"))
                DigFlowLayout(spacing: 6) {
                    ForEach(others) { alias in
                        SceneArtistChip(ref: SceneArtistRef(name: alias.name), detail: Self.aliasDetail(alias))
                    }
                }
            }
        }
    }

    private static func aliasDetail(_ alias: SceneAlias) -> String {
        let kind = switch alias.kind {
        case .alias: String(localized: "alias")
        case .group: String(localized: "group")
        case .member: String(localized: "member")
        case .realName: String(localized: "real name")
        }
        return "\(kind) · \(alias.source.shortName)"
    }
}
