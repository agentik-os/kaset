import SwiftUI

struct BandcampBandView: View {
    let url: URL
    @State private var band: BandcampBand?
    @State private var errorMessage: String?
    @State private var actionError: String?
    @State private var isWorking = false
    @State private var queueBuilder = BandcampReleaseQueueBuilder()
    private let account = BandcampAccount.shared

    private static let columns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18, alignment: .top)]

    var body: some View {
        Group {
            if let band {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(spacing: 18) {
                            BandcampArtwork(url: band.imageURL ?? band.releases.first?.artURL, cornerRadius: 999)
                                .frame(width: 110, height: 110)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(band.name)
                                    .font(.largeTitle.bold())
                                if let location = band.location {
                                    Text(location)
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(band.releases.count) " + String(localized: "releases"))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 10) {
                                    if self.account.isSignedIn, let bandID = band.bandID {
                                        let following = self.account.isFollowing(bandID: bandID)
                                        Button {
                                            self.toggleFollow(bandID: bandID, url: band.url)
                                        } label: {
                                            Label(
                                                following ? String(localized: "Following") : String(localized: "Follow"),
                                                systemImage: following ? "checkmark" : "plus"
                                            )
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(following ? .secondary : BandcampStyle.accent)
                                        .disabled(self.isWorking)
                                    }
                                    Link(destination: band.url) {
                                        Label(String(localized: "Open on Bandcamp"), systemImage: "arrow.up.right.square")
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.top, 4)
                                if let actionError {
                                    Text(actionError)
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                            }
                        }
                        if band.isLabel {
                            BandcampLabelRoster(band: band)
                        }
                        BandcampPlayAllBar(releases: band.releases, builder: self.queueBuilder)
                        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                            ForEach(band.releases) { item in
                                NavigationLink(value: item.route) {
                                    BandcampItemCard(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        BandcampBandRecommendations(band: band)
                    }
                    .padding(28)
                }
            } else if let errorMessage {
                ContentUnavailableView(errorMessage, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(self.band?.name ?? "")
        .task(id: self.url) {
            do {
                self.band = try await BandcampClient.shared.band(at: self.url)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func toggleFollow(bandID: Int64, url: URL) {
        self.isWorking = true
        self.actionError = nil
        Task {
            defer { self.isWorking = false }
            do {
                try await self.account.toggleFollow(bandID: bandID, bandURL: url)
            } catch {
                self.actionError = error.localizedDescription
            }
        }
    }
}
