import SwiftUI

struct BandcampFanView: View {
    let url: URL
    @State private var profile: BandcampFanProfile?
    @State private var errorMessage: String?
    @State private var shelf: BandcampLibraryKind = .collection
    @State private var items: [BandcampItem] = []
    @State private var isLoadingItems = false
    @State private var itemsError: String?
    @State private var filter = ""
    @State private var queueBuilder = BandcampReleaseQueueBuilder()

    private static let columns = BandcampLayout.gridColumns

    var body: some View {
        Group {
            if let profile {
                self.content(profile)
            } else if let errorMessage {
                ContentUnavailableView(errorMessage, systemImage: "exclamationmark.triangle")
            } else {
                BandcampProfileSkeleton()
            }
        }
        .navigationTitle(self.profile?.name ?? "")
        .task(id: self.url) {
            do {
                self.profile = try await BandcampClient.shared.fanProfile(at: self.url)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private var visibleItems: [BandcampItem] {
        let query = self.filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return self.items }
        return self.items.filter {
            $0.title.lowercased().contains(query) || ($0.artist?.lowercased().contains(query) ?? false)
        }
    }

    private func content(_ profile: BandcampFanProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 18) {
                    BandcampArtwork(url: profile.imageURL, cornerRadius: 999)
                        .frame(width: 110, height: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(profile.name)
                            .font(.largeTitle.bold())
                            .lineLimit(2)
                        let meta = [
                            profile.location,
                            profile.favoriteGenre,
                            profile.collectionCount.map { String(localized: "\($0) purchases") },
                            profile.wishlistCount.map { String(localized: "\($0) in wishlist") },
                        ].compactMap(\.self)
                        if !meta.isEmpty {
                            Text(meta.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                        if let bio = profile.bio {
                            Text(bio)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        Link(destination: profile.url) {
                            Label(String(localized: "Open on Bandcamp"), systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(.bordered)
                        .padding(.top, 4)
                    }
                }

                HStack(spacing: 12) {
                    Picker(String(localized: "Shelf"), selection: self.$shelf) {
                        Text(String(localized: "Collection")).tag(BandcampLibraryKind.collection)
                        Text(String(localized: "Wishlist")).tag(BandcampLibraryKind.wishlist)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    TextField(String(localized: "Filter"), text: self.$filter)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 240)
                    Spacer(minLength: 0)
                }

                BandcampPlayAllBar(releases: self.visibleItems, builder: self.queueBuilder)

                if let itemsError {
                    Label(itemsError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if self.isLoadingItems, self.items.isEmpty {
                    BandcampGridSkeleton(count: 8)
                } else if self.isLoadingItems {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if self.items.isEmpty, self.itemsError == nil {
                    Text(self.shelf == .wishlist
                        ? String(localized: "This wishlist is empty or private.")
                        : String(localized: "This collection is empty or private."))
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                    ForEach(self.visibleItems) { item in
                        NavigationLink(value: item.route) {
                            BandcampItemCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(28)
        }
        .task(id: "\(profile.fan.id)-\(self.shelf.rawValue)") {
            await self.loadShelf(fanID: profile.fan.id)
        }
    }

    private func loadShelf(fanID: Int64) async {
        self.queueBuilder.cancel()
        self.items = []
        self.itemsError = nil
        self.isLoadingItems = true
        defer { self.isLoadingItems = false }
        do {
            self.items = try await BandcampClient.shared.allItems(self.shelf, fanID: fanID)
        } catch is CancellationError {
        } catch {
            self.itemsError = error.localizedDescription
        }
    }
}
