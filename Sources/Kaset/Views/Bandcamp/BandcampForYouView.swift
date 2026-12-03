import SwiftUI

struct BandcampForYouView: View {
    private let account = BandcampAccount.shared
    @State private var releases: [BandcampRecommendation] = []
    @State private var sellers: [BandcampSimilarSeller] = []
    @State private var isLoading = false
    @State private var showsSignIn = false
    @State private var queueBuilder = BandcampReleaseQueueBuilder()

    private static let columns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18)]

    var body: some View {
        Group {
            if let fan = self.account.fan {
                self.content(fan: fan)
            } else if self.account.state == .unknown {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label(String(localized: "For you"), systemImage: "wand.and.stars")
                } description: {
                    Text(String(localized: "Sign in to Bandcamp to get releases, artists and labels picked from what you bought and wishlisted."))
                } actions: {
                    Button(String(localized: "Sign in to Bandcamp")) {
                        self.showsSignIn = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(String(localized: "For you"))
        .sheet(isPresented: self.$showsSignIn) {
            BandcampSignInSheet()
        }
    }

    private func content(fan: BandcampFan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(String(localized: "Picked from your recent purchases and wishlist: what fans who own the same records also bought."))
                    .foregroundStyle(.secondary)
                if self.isLoading, self.releases.isEmpty {
                    ProgressView(String(localized: "Digging through your records…"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }
                if !self.sellers.isEmpty {
                    BandcampSellerRow(title: String(localized: "Artists & labels you don't follow yet"), sellers: self.sellers)
                }
                if !self.releases.isEmpty {
                    HStack(spacing: 10) {
                        BandcampPlayAllBar(releases: self.releases.map(\.item), builder: self.queueBuilder)
                        let previews = self.releases.compactMap(\.previewTrack)
                        if !previews.isEmpty {
                            Button {
                                BandcampPlayerService.shared.play(previews)
                            } label: {
                                Label(String(localized: "Play previews"), systemImage: "waveform")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .help(String(localized: "Play the featured track of each release, one after another"))
                        }
                    }
                    LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                        ForEach(self.releases) { recommendation in
                            NavigationLink(value: recommendation.item.route) {
                                BandcampItemCard(item: recommendation.item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if !self.isLoading {
                    Text(String(localized: "Nothing to suggest yet. Buy or wishlist a few records first."))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .task(id: fan.id) {
            await self.load(fan: fan)
        }
    }

    private func load(fan: BandcampFan) async {
        self.isLoading = true
        defer { self.isLoading = false }
        let client = BandcampClient.shared
        async let purchases = try? client.library(.collection, fanID: fan.id, count: 8)
        async let wishlist = try? client.library(.wishlist, fanID: fan.id, count: 6)
        let seeds = await ((purchases?.items ?? []) + (wishlist?.items ?? [])).filter(\.kind.isRelease)

        let tasks = seeds.map { seed in
            Task { () -> [BandcampRecommendation] in
                (try? await client.album(at: seed.url).recommendations) ?? []
            }
        }
        var lists: [[BandcampRecommendation]] = []
        for task in tasks {
            await lists.append(task.value)
        }
        guard !Task.isCancelled else { return }

        let known = self.account.collectionKeys.union(self.account.wishlistKeys)
            .union(seeds.compactMap(\.tralbumKey))
        let ranked = BandcampForYouRanking.rank(lists, excludingKeys: known)
        self.releases = ranked
        let followedSellers = self.account.followingKeys
        let fresh = ranked.filter { recommendation in
            recommendation.artistID.map { !followedSellers.contains("b\($0)") } ?? true
        }
        let seedHosts = Set(seeds.compactMap { $0.url.host()?.lowercased() })
        self.sellers = BandcampRecommendationsParser.similarSellers(from: fresh, excludingHosts: seedHosts)
    }
}

enum BandcampForYouRanking {
    static func rank(_ lists: [[BandcampRecommendation]], excludingKeys known: Set<String>, limit: Int = 60) -> [BandcampRecommendation] {
        var tally: [String: (recommendation: BandcampRecommendation, count: Int, order: Int)] = [:]
        var order = 0
        for list in lists {
            for recommendation in list {
                if let key = recommendation.item.tralbumKey, known.contains(key) {
                    continue
                }
                order += 1
                if let existing = tally[recommendation.id] {
                    tally[recommendation.id] = (existing.recommendation, existing.count + 1, existing.order)
                } else {
                    tally[recommendation.id] = (recommendation, 1, order)
                }
            }
        }
        return tally.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.order < $1.order }
            .prefix(limit)
            .map(\.recommendation)
    }
}
