import SwiftUI

struct BandcampContentView: View {
    let section: BandcampSection
    @State private var path = NavigationPath()

    var body: some View {
        self.navigation
            .tint(BandcampStyle.accent)
            .onChange(of: self.section) { _, _ in
                self.path = NavigationPath()
            }
            .onChange(of: BandcampNavigator.shared.requestID) { _, _ in
                if let route = BandcampNavigator.shared.consume() {
                    self.path.append(route)
                }
            }
            .task {
                if let route = BandcampNavigator.shared.consume() {
                    self.path.append(route)
                }
            }
    }

    private func openAlbum(_ albumURL: URL) {
        self.path.append(BandcampRoute.album(albumURL))
    }

    private var navigation: some View {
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
                case .forYou:
                    BandcampForYouView()
                case .influence:
                    BandcampInfluenceView()
                case .watchlist:
                    VinylWatchListView()
                case .diggingFinds:
                    DiggingDestinationView(destination: .finds, host: .bandcamp)
                case .diggingCrates:
                    DiggingDestinationView(destination: .crates, host: .bandcamp)
                case .diggingNights:
                    DiggingDestinationView(destination: .nights, host: .bandcamp)
                case .diggingScenes:
                    DiggingDestinationView(destination: .scenes, host: .bandcamp)
                case .diggingVersions:
                    DiggingDestinationView(destination: .versions, host: .bandcamp)
                case .communityPurchases:
                    BandcampCommunityView(kind: .purchases)
                case .communityWishlist:
                    BandcampCommunityView(kind: .wishlist)
                }
            }
            .id(self.section)
            .bandcampPlayerBarInset(onOpenAlbum: self.openAlbum)
            .navigationDestination(for: BandcampRoute.self) { route in
                Group {
                    switch route {
                    case let .album(url):
                        BandcampAlbumView(url: url)
                    case let .fan(url):
                        BandcampFanView(url: url)
                    case let .band(url):
                        BandcampBandView(url: url)
                    case let .tag(tag):
                        BandcampDiscoverView(initialFormat: .all, initialTag: tag)
                    }
                }
                .bandcampPlayerBarInset(onOpenAlbum: self.openAlbum)
            }
            .navigationDestination(for: SceneRoute.self) { route in
                SceneRouteView(route: route, host: .bandcamp)
                    .bandcampPlayerBarInset(onOpenAlbum: self.openAlbum)
            }
            .environment(\.sceneHost, .bandcamp)
        }
    }
}

struct BandcampItemCard: View {
    let item: BandcampItem
    var showsDiggingMenu = true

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
                .overlay(alignment: .bottomTrailing) {
                    if self.item.kind.isRelease, self.isHovering || self.isStarting || self.isCurrentRelease || self.isLiked {
                        HStack(spacing: 8) {
                            if self.isHovering || self.isLiked {
                                self.likeButton(size: 32)
                            }
                            if self.isHovering || self.isStarting || self.isCurrentRelease {
                                self.playButton(size: 40)
                            }
                        }
                        .padding(8)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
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
        .diggingCaptureMenu(DigCaptureCandidateFactory.bandcampItem(self.item), isEnabled: self.showsDiggingMenu)
    }

    private var isCurrentRelease: Bool {
        guard let albumURL = self.player.currentTrack?.albumURL else { return false }
        return BandcampItem.isSameRelease(albumURL, self.item.url)
    }

    private var isLiked: Bool {
        DiggingLikeController.shared.isBandcampReleaseLiked(self.item)
    }

    private func likeButton(size: CGFloat) -> some View {
        let liked = self.isLiked
        return Button {
            DiggingLikeController.shared.toggleBandcampRelease(self.item)
        } label: {
            ZStack {
                Circle()
                    .fill(.black.opacity(0.55))
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(liked ? BandcampStyle.accent : .white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: size, height: size)
            .overlay {
                Circle()
                    .strokeBorder(.white.opacity(0.35), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .symbolEffect(.bounce, value: liked)
        .disabled(DiggingLikeController.shared.isBandcampReleasePending(self.item))
        .help(liked ? String(localized: "Liked: remove from your Bandcamp wishlist") : String(localized: "Like: add to your Bandcamp wishlist and save to Finds"))
        .accessibilityLabel(String(localized: "Like"))
        .accessibilityValue(liked ? String(localized: "Liked") : String(localized: "Not liked"))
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
        let url = self.item.url
        guard let album = try? await BandcampRequestLimiter.$isInteractive.withValue(true, operation: {
            try await DigBandcampAlbumCache.shared.album(at: url, bypassingCooldown: true)
        }) else { return }
        HapticService.playback()
        self.player.play(album.tracks)
    }
}

struct BandcampArtwork: View {
    let url: URL?
    var cornerRadius: CGFloat = 4
    var targetSize = CGSize(width: 600, height: 600)

    @State private var failedURL: URL?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                CachedAsyncImage(
                    url: self.url,
                    targetSize: self.targetSize,
                    onFailure: { self.failedURL = self.url }
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    if self.url == nil || self.failedURL == self.url {
                        Rectangle()
                            .fill(.quaternary)
                            .overlay {
                                Image(systemName: "record.circle")
                                    .font(.title)
                                    .foregroundStyle(.tertiary)
                            }
                    } else {
                        SkeletonView.rectangle(cornerRadius: 0)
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

extension View {
    func bandcampPlayerBarInset(onOpenAlbum: @escaping (URL) -> Void) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            BandcampPlayerBar(onOpenAlbum: onOpenAlbum)
        }
    }
}
