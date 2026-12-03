import SwiftUI

struct SceneLabelView: View {
    let label: SceneLabelRef

    @State private var page = SceneLoader<SceneLabelPage>()
    @State private var similar = SceneLoader<SceneSimilarResult>()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                self.header
                if let page = self.page.value {
                    if !page.showcases.isEmpty {
                        SceneEventSection(
                            title: String(localized: "Upcoming label nights"),
                            events: page.showcases,
                            limit: 12
                        )
                    }
                    self.roster(page)
                    SceneSimilarSection(result: self.similar.value, isLoading: self.similar.isLoading)
                    self.releases(page)
                    SceneAttributionFooter(sources: page.discogs == nil ? [] : [.discogs])
                } else {
                    SceneLoadingRow(text: String(localized: "Reading the label's releases…"))
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(self.label.name)
        .task(id: self.label.key) {
            let label = self.label
            let repository = SceneRepository.shared
            await self.page.load(key: label.key) {
                await repository.labelPage(label)
            }
            let roster = self.page.value?.roster.prefix(12).map(\.name) ?? []
            let url = self.page.value?.label.bandcampURL
            await self.similar.load(key: label.key) {
                await repository.similar(
                    subjectName: label.name,
                    isLabel: true,
                    artist: nil,
                    recommendations: [],
                    roster: Array(roster),
                    subjectURL: url
                )
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            SceneInitialsArtwork(name: self.label.name, url: nil)
                .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 6) {
                Text(self.label.name)
                    .font(.largeTitle.bold())
                Text(String(localized: "Label"))
                    .foregroundStyle(.secondary)
                if let parent = self.page.value?.discogs?.parent {
                    NavigationLink(value: SceneRoute.label(SceneLabelRef(name: parent.name, discogsID: parent.id))) {
                        Text(String(localized: "Part of \(parent.name)"))
                            .font(.callout)
                    }
                    .buttonStyle(.link)
                }
                HStack(spacing: 8) {
                    if let url = self.page.value?.label.bandcampURL ?? self.label.bandcampURL {
                        SceneBandcampButton(url: url)
                    }
                    if let discogs = self.page.value?.discogs?.pageURL {
                        SceneExternalLinks(links: [SceneLink(title: "Discogs", url: discogs)])
                    }
                    SceneLinkOutMenu(query: self.label.name)
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private func roster(_ page: SceneLabelPage) -> some View {
        if !page.roster.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SceneSectionTitle(
                    title: String(localized: "Artists on this label"),
                    subtitle: String(localized: "By number of releases (Discogs)")
                )
                DigFlowLayout(spacing: 6) {
                    ForEach(page.roster.prefix(40)) { entry in
                        SceneArtistChip(ref: SceneArtistRef(name: entry.name), detail: "\(entry.releases)")
                    }
                }
            }
        } else if page.discogs == nil {
            Text(String(localized: "Connect Discogs in Settings → Digging to see this label's artists and releases."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if let sublabels = page.discogs?.sublabels, !sublabels.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SceneSectionTitle(title: String(localized: "Sublabels"))
                DigFlowLayout(spacing: 6) {
                    ForEach(sublabels, id: \.id) { sublabel in
                        SceneLabelChip(label: SceneLabelRef(name: sublabel.name, discogsID: sublabel.id))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func releases(_ page: SceneLabelPage) -> some View {
        if !page.releases.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SceneSectionTitle(title: String(localized: "Latest releases"))
                ForEach(page.releases.prefix(20), id: \.id) { release in
                    HStack {
                        Text(release.catalogNumber ?? "")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 90, alignment: .leading)
                        Text([release.artist, release.title].compactMap(\.self).joined(separator: " – "))
                            .lineLimit(1)
                        Spacer()
                        if let year = release.year, year > 0 {
                            Text(String(year))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                }
            }
        }
    }
}
