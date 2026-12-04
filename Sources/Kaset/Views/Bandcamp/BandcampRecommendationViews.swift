import SwiftUI

struct BandcampShelfRow<Content: View>: View {
    let title: String
    var trailing: AnyView?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(self.title)
                    .font(.title3.weight(.semibold))
                Spacer(minLength: 0)
                if let trailing {
                    trailing
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    self.content()
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct BandcampReleaseRow: View {
    let title: String
    let recommendations: [BandcampRecommendation]

    var body: some View {
        BandcampShelfRow(title: self.title, trailing: self.playButton) {
            ForEach(self.recommendations) { recommendation in
                NavigationLink(value: recommendation.item.route) {
                    BandcampItemCard(item: recommendation.item)
                        .frame(width: 160)
                }
                .buttonStyle(.plain)
                .help(recommendation.comment.map { "“\($0)” — \(recommendation.commentAuthor ?? "")" } ?? recommendation.item.title)
            }
        }
    }

    private var playButton: AnyView? {
        let previews = self.recommendations.compactMap(\.previewTrack)
        guard !previews.isEmpty else { return nil }
        return AnyView(
            Button {
                BandcampPlayerService.shared.play(previews)
            } label: {
                Label(String(localized: "Play previews"), systemImage: "play.fill")
            }
            .buttonStyle(.bordered)
            .help(String(localized: "Play the featured track of each release, one after another"))
        )
    }
}

struct BandcampSellerRow: View {
    let title: String
    let sellers: [BandcampSimilarSeller]

    var body: some View {
        BandcampShelfRow(title: self.title) {
            ForEach(self.sellers) { seller in
                NavigationLink(value: seller.item.route) {
                    VStack(spacing: 6) {
                        BandcampArtwork(url: seller.item.artURL, cornerRadius: 999)
                            .frame(width: 96, height: 96)
                        Text(seller.item.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text(seller.item.kind == .label ? String(localized: "Label") : String(localized: "Artist"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 110)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct BandcampSupportersRow: View {
    let supporters: [BandcampSupporter]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            BandcampShelfRow(title: String(localized: "Fans who bought this")) {
                ForEach(self.supporters) { supporter in
                    NavigationLink(value: supporter.fan.route) {
                        VStack(spacing: 6) {
                            BandcampArtwork(url: supporter.fan.artURL, cornerRadius: 999)
                                .frame(width: 64, height: 64)
                            Text(supporter.fan.title)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .frame(width: 78)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Open this fan's collection"))
                }
            }
            let reviews = self.supporters.filter { $0.review != nil }.prefix(4)
            if !reviews.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(reviews)) { supporter in
                        NavigationLink(value: supporter.fan.route) {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "quote.opening")
                                    .foregroundStyle(BandcampStyle.accent)
                                Text("\(supporter.review ?? "") — \(supporter.fan.title)")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
            }
        }
    }
}

struct BandcampAlbumRecommendations: View {
    let album: BandcampAlbum
    @State private var supporters: [BandcampSupporter] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !self.album.recommendations.isEmpty {
                BandcampReleaseRow(
                    title: String(localized: "If you like \(self.album.title)"),
                    recommendations: self.album.recommendations
                )
                let sellers = BandcampRecommendationsParser.similarSellers(
                    from: self.album.recommendations,
                    excludingHosts: Set([self.album.url.host()?.lowercased()].compactMap(\.self))
                )
                if !sellers.isEmpty {
                    BandcampSellerRow(title: String(localized: "Similar artists & labels"), sellers: sellers)
                }
            }
            if !self.supporters.isEmpty {
                BandcampSupportersRow(supporters: self.supporters)
            }
        }
        .task(id: self.album.url) {
            self.supporters = (try? await BandcampClient.shared.supporters(of: self.album)) ?? []
        }
    }
}

struct BandcampBandRecommendations: View {
    let band: BandcampBand
    @State private var recommendations: [BandcampRecommendation] = []
    @State private var isLoading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            let sellers = BandcampRecommendationsParser.similarSellers(
                from: self.recommendations,
                excludingHosts: Set([self.band.url.host()?.lowercased()].compactMap(\.self))
            )
            if !sellers.isEmpty {
                BandcampSellerRow(title: String(localized: "Similar artists & labels"), sellers: sellers)
            } else if self.isLoading {
                HStack(spacing: 16) {
                    ForEach(0 ..< 6, id: \.self) { _ in
                        Circle()
                            .fill(.quaternary)
                            .frame(width: 96, height: 96)
                    }
                }
            }
            let outside = self.recommendations.filter { $0.item.url.host() != self.band.url.host() }
            if !outside.isEmpty {
                BandcampReleaseRow(title: String(localized: "Fans also bought"), recommendations: Array(outside.prefix(24)))
            }
            BandcampSceneSection(band: self.band, recommendations: self.recommendations, isLoadingRecommendations: self.isLoading)
        }
        .task(id: self.band.url) {
            self.isLoading = true
            self.recommendations = await BandcampClient.shared.recommendations(forReleases: self.band.releases)
            self.isLoading = false
        }
    }
}
