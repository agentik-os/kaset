import SwiftUI

struct ScenesHomeView: View {
    let host: DiggingHost

    @State private var model = ScenesHomeModel()
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Scenes"))
                        .font(.largeTitle.bold())
                    Text(String(localized: "Browse who plays with whom: artist → nights and festivals → lineups → other artists → their nights. Every link comes from a documented source."))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "Artist, label, club or promoter"), text: self.$query)
                        .textFieldStyle(.plain)
                    if self.model.isSearching {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .padding(10)
                .compatGlass(interactive: true, in: .capsule)
                .frame(maxWidth: 520)
                if !self.model.searchedQuery.isEmpty {
                    self.results
                }
                if !self.model.seeds.isEmpty {
                    self.chips(String(localized: "Your artists"), refs: self.model.seeds.map(\.artist))
                }
                if !self.model.recentArtists.isEmpty {
                    self.chips(String(localized: "Recently explored"), refs: self.model.recentArtists)
                }
                if !self.model.recentLabels.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SceneSectionTitle(title: String(localized: "Labels you explored"))
                        DigFlowLayout(spacing: 6) {
                            ForEach(self.model.recentLabels) { label in
                                SceneLabelChip(label: label)
                            }
                        }
                    }
                }
                if self.model.seeds.isEmpty, self.model.recentArtists.isEmpty, self.model.searchedQuery.isEmpty {
                    ContentUnavailableView {
                        Label(String(localized: "Start with an artist"), systemImage: "point.3.connected.trianglepath.dotted")
                    } description: {
                        Text(String(localized: "Search for an artist or a label, or open Next nights once so Kaset knows the artists you listen to."))
                    }
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(String(localized: "Scenes"))
        .task {
            await self.model.load()
        }
        .task(id: self.query) {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await self.model.search(self.query)
        }
    }

    @ViewBuilder
    private var results: some View {
        let results = self.model.results
        VStack(alignment: .leading, spacing: 14) {
            if results.isEmpty, !self.model.isSearching {
                Text(String(localized: "Nothing found in the sources that are turned on."))
                    .foregroundStyle(.secondary)
            }
            if !results.artists.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SceneSectionTitle(title: String(localized: "Artists"))
                    ForEach(results.artists) { candidate in
                        NavigationLink(value: SceneRoute.artist(SceneCandidateRoute.ref(for: candidate))) {
                            HStack {
                                Text(candidate.name)
                                    .font(.callout.weight(.medium))
                                if let detail = candidate.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                SceneSourceBadges(sources: [candidate.source])
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !results.labels.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SceneSectionTitle(title: String(localized: "Labels"))
                    DigFlowLayout(spacing: 6) {
                        ForEach(results.labels) { label in
                            SceneLabelChip(label: label)
                        }
                    }
                }
            }
            if !results.promoters.isEmpty || !results.venues.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SceneSectionTitle(title: String(localized: "Promoters and clubs"))
                    DigFlowLayout(spacing: 6) {
                        ForEach(results.promoters) { promoter in
                            NavigationLink(value: SceneRoute.promoter(promoter)) {
                                Label(promoter.name, systemImage: "megaphone")
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .compatGlass(interactive: true, in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(results.venues, id: \.key) { venue in
                            NavigationLink(value: SceneRoute.venue(venue)) {
                                Label(venue.placeLine, systemImage: "building.2")
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .compatGlass(interactive: true, in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func chips(_ title: String, refs: [SceneArtistRef]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SceneSectionTitle(title: title)
            DigFlowLayout(spacing: 6) {
                ForEach(refs.prefix(40)) { ref in
                    SceneArtistChip(ref: ref)
                }
            }
        }
    }
}

struct SceneLabelChip: View {
    let label: SceneLabelRef

    var body: some View {
        NavigationLink(value: SceneRoute.label(self.label)) {
            Label(self.label.name, systemImage: "opticaldisc")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .compatGlass(interactive: true, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
