import SwiftUI

struct BandcampBandView: View {
    let url: URL
    @State private var band: BandcampBand?
    @State private var errorMessage: String?

    private static let columns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18)]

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
                                Link(destination: band.url) {
                                    Label(String(localized: "Open on Bandcamp"), systemImage: "arrow.up.right.square")
                                }
                            }
                        }
                        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                            ForEach(band.releases) { item in
                                NavigationLink(value: item.route) {
                                    BandcampItemCard(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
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
}
