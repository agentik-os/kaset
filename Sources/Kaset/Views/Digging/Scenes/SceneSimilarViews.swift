import SwiftUI

struct SceneSimilarSection: View {
    let result: SceneSimilarResult?
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let result {
                if !result.labels.isEmpty {
                    SceneSimilarShelf(title: String(localized: "Similar labels"), items: result.labels)
                }
                if !result.artists.isEmpty {
                    SceneSimilarShelf(title: String(localized: "Similar artists"), items: result.artists)
                }
            } else if self.isLoading {
                SceneLoadingRow(text: String(localized: "Looking for similar labels and artists…"))
            }
        }
    }
}

struct SceneSimilarShelf: View {
    let title: String
    let items: [SceneSimilarItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SceneSectionTitle(title: self.title, subtitle: String(localized: "Each with the reason it is here. Computed by Kaset from documented sources."))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(self.items) { item in
                        SceneSimilarCard(item: item)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct SceneSimilarCard: View {
    let item: SceneSimilarItem
    @State private var showsWhy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink(value: self.route) {
                VStack(alignment: .leading, spacing: 6) {
                    SceneInitialsArtwork(name: self.item.name, url: self.item.artworkURL, isRound: self.item.kind == .artist)
                        .frame(width: 150, height: 150)
                    Text(self.item.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(self.item.oneLine)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let next = self.item.upcoming.first {
                NavigationLink(value: SceneRoute.event(next.id, origin: self.item.kind == .artist ? self.item.artistRef : nil)) {
                    Label(self.upcomingText(next), systemImage: "calendar")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PackageResourceLookup.brandAccent)
                        .lineLimit(2)
                }
                .buttonStyle(.plain)
            }
            Button(String(localized: "Why?")) {
                self.showsWhy = true
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .frame(width: 150, alignment: .leading)
        .contextMenu {
            if let url = self.item.bandcampURL {
                Button(String(localized: "Open on Bandcamp")) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .sheet(isPresented: self.$showsWhy) {
            SceneWhySheet(
                title: self.item.name,
                documented: [],
                computed: self.item.reasons.map(\.text),
                score: self.item.score,
                independentContexts: nil
            )
        }
    }

    private var route: SceneRoute {
        switch self.item.kind {
        case .artist: .artist(self.item.artistRef)
        case .label: .label(self.item.labelRef)
        }
    }

    private func upcomingText(_ event: SceneEvent) -> String {
        let when = event.day.map(SceneProximityEngine.format) ?? ""
        let place = event.venue?.city ?? event.venue?.name ?? event.title
        let more = self.item.upcoming.count - 1
        if more > 0 {
            return String(localized: "\(place) · \(when) · +\(more) more")
        }
        return "\(place) · \(when)"
    }
}

struct SceneInitialsArtwork: View {
    let name: String
    let url: URL?
    var isRound = false

    var body: some View {
        if let url {
            BandcampArtwork(url: url, cornerRadius: self.isRound ? 999 : 8)
        } else {
            ZStack {
                LinearGradient(
                    colors: [PackageResourceLookup.brandAccent.opacity(0.55), PackageResourceLookup.brandAccent.opacity(0.15)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Text(self.initials)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .clipShape(self.isRound ? AnyShape(Circle()) : AnyShape(.rect(cornerRadius: 8)))
        }
    }

    private var initials: String {
        let words = self.name.split(separator: " ").prefix(2)
        return words.compactMap(\.first).map { String($0).uppercased() }.joined()
    }
}

struct BandcampSceneSection: View {
    let band: BandcampBand
    let recommendations: [BandcampRecommendation]
    let isLoadingRecommendations: Bool

    @State private var similar = SceneLoader<SceneSimilarResult>()
    @State private var shows: [SceneEvent] = []
    @State private var isDeep = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !self.shows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SceneSectionTitle(
                        title: String(localized: "Upcoming shows"),
                        subtitle: String(localized: "From the shows listed on this Bandcamp page")
                    )
                    ForEach(self.shows) { event in
                        SceneEventRow(event: event, origin: self.ref)
                        Divider()
                    }
                }
            }
            SceneSimilarSection(result: self.similar.value, isLoading: self.similar.isLoading || self.isLoadingRecommendations)
            if self.similar.value?.usesDiscogs == true {
                DiscogsAttribution()
            }
            HStack(spacing: 10) {
                NavigationLink(value: self.band.isLabel ? SceneRoute.label(self.labelRef) : SceneRoute.artist(self.ref)) {
                    Label(String(localized: "Explore the scene"), systemImage: "point.3.connected.trianglepath.dotted")
                }
                .buttonStyle(.bordered)
                if !self.isDeep {
                    Button {
                        self.isDeep = true
                    } label: {
                        Label(String(localized: "More reasons"), systemImage: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .disabled(self.similar.isLoading || self.isLoadingRecommendations)
                    .help(String(localized: "Look up Discogs, Resident Advisor and Bandcamp shows for more similar labels and artists"))
                }
                SceneLinkOutMenu(query: self.band.name)
            }
        }
        .task(id: self.band.url) {
            self.isDeep = false
            await self.loadShows()
        }
        .task(id: "\(self.band.url.absoluteString)|\(self.isLoadingRecommendations)|\(self.isDeep)") {
            guard !self.isLoadingRecommendations else { return }
            await self.loadSimilar(deep: self.isDeep)
        }
    }

    private var ref: SceneArtistRef {
        SceneArtistRef(name: self.band.name, bandcampURL: self.band.url)
    }

    private var labelRef: SceneLabelRef {
        SceneLabelRef(name: self.band.name, bandcampURL: self.band.url)
    }

    private func loadShows() async {
        guard SceneSettings.isBandcampShowsEnabled else { return }
        let repository = SceneRepository.shared
        let ref = self.ref
        let bandID = self.band.bandID
        let url = self.band.url
        let events = await repository.bandcampShows(for: ref, url: url, bandID: bandID) ?? []
        await repository.store.upsert(events)
        await repository.store.mark(ref.key, source: .bandcamp, upcoming: events.map(\.id), past: [])
        let today = repository.today
        self.shows = events.filter { $0.isUpcoming(today: today) }.sorted { ($0.day ?? today) < ($1.day ?? today) }
    }

    private func loadSimilar(deep: Bool) async {
        let sellers = BandcampRecommendationsParser.similarSellers(
            from: self.recommendations,
            excludingHosts: Set([self.band.url.host()?.lowercased()].compactMap(\.self))
        )
        let name = self.band.name
        let isLabel = self.band.isLabel
        let ref = self.ref
        let url = self.band.url
        let repository = SceneRepository.shared
        let roster = isLabel ? await BandcampClient.shared.labelArtists(at: self.band.url).map(\.title) : []
        await self.similar.load(key: "\(self.band.url.absoluteString)|\(deep)") {
            var artist: SceneArtist?
            if !isLabel {
                artist = deep ? await repository.resolve(ref) : await repository.store.artist(ref.key) ?? SceneArtist(ref: ref, resolvedAt: .distantPast)
            }
            return await repository.similar(
                subjectName: name,
                isLabel: isLabel,
                artist: artist,
                recommendations: sellers,
                roster: roster,
                subjectURL: url,
                deep: deep
            )
        }
    }
}
