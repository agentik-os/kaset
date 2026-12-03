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
                case let .fan(url):
                    BandcampFanView(url: url)
                case let .band(url):
                    BandcampBandView(url: url)
                }
            }
        }
        .tint(BandcampStyle.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BandcampPlayerBar { albumURL in
                self.path.append(BandcampRoute.album(albumURL))
            }
        }
        .onChange(of: self.section) { _, _ in
            self.path = NavigationPath()
        }
    }
}

struct BandcampItemCard: View {
    let item: BandcampItem

    @State private var isHovering = false
    @State private var isStarting = false
    private let player = BandcampPlayerService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BandcampArtwork(url: self.item.artURL, cornerRadius: self.item.kind.isRelease ? 8 : 999)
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
                .overlay {
                    if self.item.kind.isRelease, self.isHovering || self.isStarting {
                        self.hoverActions
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if self.item.kind.isRelease, self.isCurrentRelease, !self.isHovering, !self.isStarting {
                        self.playButton(size: 30)
                            .padding(8)
                            .transition(.opacity)
                    }
                }
                .animation(AppAnimation.quick, value: self.isHovering)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.item.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(self.isCurrentRelease ? BandcampStyle.accent : .primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let artist = self.item.artist {
                    Text(artist)
                        .font(.system(size: 11))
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
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            self.isHovering = hovering
        }
    }

    private var isCurrentRelease: Bool {
        guard let albumURL = self.player.currentTrack?.albumURL else { return false }
        return BandcampItem.isSameRelease(albumURL, self.item.url)
    }

    private var hoverActions: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.black.opacity(0.32))
                .allowsHitTesting(false)
            HStack(spacing: 14) {
                self.playButton(size: 46)
                NavigationLink(value: self.item.route) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(.black.opacity(0.45), in: .circle)
                        .overlay {
                            Circle()
                                .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .help(String(localized: "Open tracklist"))
                .accessibilityLabel(String(localized: "Open tracklist"))
            }
        }
    }

    private func playButton(size: CGFloat) -> some View {
        Button {
            Task {
                await self.playRelease()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(BandcampStyle.accent)
                if self.isStarting {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: self.isCurrentRelease && self.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: self.isCurrentRelease && self.player.isPlaying ? 0 : size * 0.04)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .help(self.isCurrentRelease && self.player.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
        .accessibilityLabel(String(localized: "Play"))
    }

    private func playRelease() async {
        if self.isCurrentRelease {
            self.player.playPause()
            return
        }
        guard !self.isStarting else { return }
        self.isStarting = true
        defer { self.isStarting = false }
        guard let album = try? await BandcampClient.shared.album(at: self.item.url) else { return }
        HapticService.playback()
        self.player.play(album.tracks)
    }
}

struct BandcampArtwork: View {
    let url: URL?
    var cornerRadius: CGFloat = 4
    var targetSize = CGSize(width: 600, height: 600)

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                CachedAsyncImage(url: self.url, targetSize: self.targetSize) { image in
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
            }
            .clipShape(.rect(cornerRadius: self.cornerRadius, style: .continuous))
            .contentShape(.rect(cornerRadius: self.cornerRadius, style: .continuous))
    }
}

extension BandcampItem {
    var route: BandcampRoute {
        if self.kind.isRelease {
            return .album(self.url)
        }
        return self.kind == .fan ? .fan(self.url) : .band(self.url)
    }

    static func isSameRelease(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.host()?.lowercased() == rhs.host()?.lowercased()
            && lhs.path().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            == rhs.path().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
