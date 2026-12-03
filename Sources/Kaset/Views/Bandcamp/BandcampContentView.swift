import SwiftUI

struct BandcampContentView: View {
    let section: BandcampSection
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: self.$path) {
            Group {
                switch self.section {
                case .discover:
                    BandcampDiscoverView(initialFormat: .all)
                case .vinyl:
                    BandcampDiscoverView(initialFormat: .vinyl)
                case .search:
                    BandcampSearchView()
                case .collection:
                    BandcampLibraryView(kind: .collection)
                case .wishlist:
                    BandcampLibraryView(kind: .wishlist)
                case .following:
                    BandcampLibraryView(kind: .following)
                }
            }
            .id(self.section)
            .navigationDestination(for: BandcampRoute.self) { route in
                switch route {
                case let .album(url):
                    BandcampAlbumView(url: url)
                case let .band(url):
                    BandcampBandView(url: url)
                }
            }
        }
        .tint(BandcampStyle.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BandcampPlayerBar()
        }
        .onChange(of: self.section) { _, _ in
            self.path = NavigationPath()
        }
    }
}

struct BandcampItemCard: View {
    let item: BandcampItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BandcampArtwork(url: self.item.artURL, cornerRadius: self.item.kind.isRelease ? 4 : 999)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if let format = self.item.physicalFormat {
                        Text(format.uppercased())
                            .font(.system(size: 9, weight: .heavy))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(BandcampStyle.accent, in: .capsule)
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }
            Text(self.item.title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
            if let artist = self.item.artist {
                Text(artist)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let subtitle = self.item.subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}

struct BandcampArtwork: View {
    let url: URL?
    var cornerRadius: CGFloat = 4

    var body: some View {
        CachedAsyncImage(url: self.url, targetSize: CGSize(width: 600, height: 600)) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay {
                    Image(systemName: "record.circle")
                        .font(.title)
                        .foregroundStyle(.tertiary)
                }
        }
        .clipShape(.rect(cornerRadius: self.cornerRadius))
    }
}

extension BandcampItem {
    var route: BandcampRoute {
        self.kind.isRelease ? .album(self.url) : .band(self.url)
    }
}
