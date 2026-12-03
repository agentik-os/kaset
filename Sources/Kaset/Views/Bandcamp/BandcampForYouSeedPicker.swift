import SwiftUI

struct BandcampForYouSeedPicker: View {
    @Bindable var model: BandcampForYouModel
    @Environment(\.dismiss) private var dismiss

    @State private var source: BandcampForYouSeedSource = .purchases
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "Choose a record…"))
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(String(localized: "Cancel")) {
                    self.dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            Picker(String(localized: "From"), selection: self.$source) {
                Text(BandcampForYouSeedSource.purchases.label).tag(BandcampForYouSeedSource.purchases)
                Text(BandcampForYouSeedSource.wishlist.label).tag(BandcampForYouSeedSource.wishlist)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField(String(localized: "Search"), text: self.$query)
                .textFieldStyle(.roundedBorder)
            if let items = self.model.pickerItems[self.source] {
                let filtered = self.filtered(items)
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: self.query)
                } else {
                    List(filtered) { item in
                        Button {
                            self.model.dig(fromRecord: BandcampForYouRecordSeed(item: item))
                            self.dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                BandcampArtwork(url: item.artURL, cornerRadius: 4, targetSize: CGSize(width: 100, height: 100))
                                    .frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    if let artist = item.artist {
                                        Text(artist)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.inset)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(0 ..< 6, id: \.self) { _ in
                        BandcampRowSkeleton(thumbnailSize: 40)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(20)
        .frame(width: 460, height: 540)
        .task(id: self.source) {
            await self.model.loadPickerItems(self.source)
        }
    }

    private func filtered(_ items: [BandcampItem]) -> [BandcampItem] {
        let needle = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return items }
        return items.filter { item in
            item.title.localizedCaseInsensitiveContains(needle)
                || (item.artist?.localizedCaseInsensitiveContains(needle) ?? false)
        }
    }
}
