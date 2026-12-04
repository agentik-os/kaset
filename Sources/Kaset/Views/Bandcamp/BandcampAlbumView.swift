import SwiftUI

struct BandcampAlbumView: View {
    let url: URL
    @State private var album: BandcampAlbum?
    @State private var errorMessage: String?
    @State private var actionError: String?
    @State private var downloadRequest: BandcampDownloadRequest?
    private let player = BandcampPlayerService.shared
    private let account = BandcampAccount.shared

    var body: some View {
        Group {
            if let album {
                self.content(album)
            } else if let errorMessage {
                ContentUnavailableView(errorMessage, systemImage: "exclamationmark.triangle")
            } else {
                BandcampAlbumSkeleton()
            }
        }
        .navigationTitle(self.album?.title ?? "")
        .diggerPageContext(url: self.url, title: self.album?.title)
        .sheet(item: self.$downloadRequest) { request in
            BandcampDownloadSheet(request: request)
        }
        .task(id: self.url) {
            do {
                let album = try await BandcampClient.shared.album(at: self.url, interactive: true)
                self.album = album
                DiggingLikeController.shared.albums.remember(album)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func content(_ album: BandcampAlbum) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .bottom, spacing: 22) {
                    BandcampArtwork(url: album.artURL)
                        .frame(width: 230, height: 230)
                        .shadow(radius: 12, y: 6)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(album.title)
                            .font(.largeTitle.bold())
                            .lineLimit(3)
                        if let bandURL = album.bandURL {
                            NavigationLink(value: BandcampRoute.band(bandURL)) {
                                Text(album.artist)
                                    .font(.title3)
                                    .foregroundStyle(BandcampStyle.accent)
                            }
                            .buttonStyle(.plain)
                        }
                        let meta = [
                            album.releaseDate?.formatted(date: .long, time: .omitted),
                            "\(album.tracks.count) " + String(localized: "tracks"),
                            album.digitalPriceText.map { String(localized: "Digital") + " " + $0 },
                        ].compactMap(\.self)
                        Text(meta.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Button {
                                self.player.play(album.tracks)
                            } label: {
                                Label(String(localized: "Play"), systemImage: "play.fill")
                                    .padding(.horizontal, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(!album.tracks.contains(where: \.isStreamable))
                            if self.account.isSignedIn, album.tralbumKey != nil {
                                self.wishlistButton(album)
                            }
                            Link(destination: album.url) {
                                Label(
                                    self.account.owns(album) ? String(localized: "Open on Bandcamp") : String(localized: "Buy on Bandcamp"),
                                    systemImage: self.account.owns(album) ? "safari" : "cart"
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            if self.account.owns(album), let key = album.tralbumKey {
                                Button {
                                    self.downloadRequest = BandcampDownloadRequest(
                                        key: key,
                                        artist: album.artist,
                                        title: album.title,
                                        artURL: album.artURL
                                    )
                                } label: {
                                    Label(String(localized: "Download"), systemImage: "arrow.down.circle")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .help(String(localized: "Download your purchase in FLAC, WAV or MP3 320"))
                            }
                            Button {
                                VinylFinderPresenter.shared.present(VinylQuery(
                                    artist: album.artist,
                                    title: album.title,
                                    sourceURL: album.url
                                ))
                            } label: {
                                Label(String(localized: "Where to buy"), systemImage: "record.circle")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .help(String(localized: "Where to buy: vinyl and digital"))
                        }
                        .padding(.top, 6)
                        if self.account.owns(album) {
                            Label(String(localized: "In your collection"), systemImage: "checkmark.seal.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(BandcampStyle.accent)
                        }
                        if let actionError {
                            Text(actionError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }

                if !album.packages.isEmpty {
                    self.formats(album.packages, albumURL: album.url)
                }

                self.tracklist(album)

                self.tagSection(album)

                if let about = album.about {
                    Text(about)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                BandcampAlbumRecommendations(album: album)
            }
            .padding(28)
        }
    }

    private func wishlistButton(_ album: BandcampAlbum) -> some View {
        let wishlisted = self.account.isWishlisted(album)
        let isPending = DiggingLikeController.shared.isBandcampAlbumPending(album)
        let title = switch (isPending, wishlisted) {
        case (true, true): String(localized: "Removing…")
        case (true, false): String(localized: "Adding…")
        case (false, true): String(localized: "In Wishlist")
        case (false, false): String(localized: "Wishlist")
        }
        return Button {
            self.toggleWishlist(album)
        } label: {
            Label(title, systemImage: wishlisted ? "heart.fill" : "heart")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(wishlisted ? .pink : nil)
        .disabled(isPending || self.account.owns(album))
        .help(String(localized: "Add to or remove from your Bandcamp wishlist"))
    }

    private func toggleWishlist(_ album: BandcampAlbum) {
        self.actionError = nil
        let controller = DiggingLikeController.shared
        guard let task = controller.toggleBandcampAlbum(album) else { return }
        Task {
            await task.value
            self.actionError = controller.bandcampFailure(for: album.url)
        }
    }

    private func formats(_ packages: [BandcampPackage], albumURL _: URL) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Physical formats"))
                .font(.headline)
            ForEach(packages) { package in
                HStack(spacing: 10) {
                    Image(systemName: package.isVinyl ? "record.circle.fill" : "shippingbox")
                        .foregroundStyle(package.isVinyl ? BandcampStyle.accent : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(package.typeName)
                            .font(.system(size: 13, weight: .semibold))
                        if let title = package.title {
                            Text(title)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if package.isSoldOut {
                        Text(String(localized: "Sold out"))
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                    } else if let price = package.priceText {
                        Text(price)
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    @ViewBuilder
    private func tagSection(_ album: BandcampAlbum) -> some View {
        if !album.tagLinks.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(album.tagLinks) { tag in
                        NavigationLink(value: BandcampRoute.tag(tag)) {
                            Text(tag.name)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.12), in: .capsule)
                        .help(String(localized: "Show releases tagged \(tag.name)"))
                    }
                }
            }
        } else if !album.tags.isEmpty {
            Text(album.tags.joined(separator: " · "))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func tracklist(_ album: BandcampAlbum) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { index, track in
                let isCurrent = self.player.currentTrack?.id == track.id
                Button {
                    self.player.play(album.tracks, startingAt: index)
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if isCurrent, self.player.isPlaying {
                                Image(systemName: "speaker.wave.2.fill")
                                    .foregroundStyle(BandcampStyle.accent)
                            } else {
                                Text("\(track.trackNumber ?? index + 1)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 24, alignment: .trailing)
                        .monospacedDigit()
                        Text(track.title)
                            .fontWeight(isCurrent ? .semibold : .regular)
                            .foregroundStyle(track.isStreamable ? .primary : .tertiary)
                            .lineLimit(1)
                        if track.artist != album.artist {
                            Text(track.artist)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(Duration.seconds(track.duration).formatted(.time(pattern: .minuteSecond)))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.system(size: 13))
                    .padding(.vertical, 7)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!track.isStreamable)
                .diggingCaptureMenu(DigCaptureCandidateFactory.bandcampTrack(track, pageContext: album.title))
                Divider()
            }
        }
        .frame(maxWidth: 760)
    }
}
