import SwiftUI

struct BandcampLabelRoster: View {
    let band: BandcampBand
    @State private var artists: [BandcampItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !self.artists.isEmpty {
                BandcampSellerRow(
                    title: String(localized: "Artists on this label"),
                    sellers: self.artists.map { BandcampSimilarSeller(item: $0, occurrences: 0) }
                )
            }
        }
        .task(id: self.band.url) {
            self.artists = await BandcampClient.shared.labelArtists(at: self.band.url)
        }
    }
}
