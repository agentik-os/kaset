import SwiftUI

struct BandcampAlbumView: View {
    let url: URL
    @State private var album: BandcampAlbum?
    @State private var errorMessage: String?
    private let player = BandcampPlayerService.shared

    var body: some View {
        Group {
            if let album {
                self.content(album)
            } else if let errorMessage {
                ContentUnavailableView(errorMessage, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(self.album?.title ?? "")
        .task(id: self.url) {
            do {
                self.album = try await BandcampClient.shared.album(at: self.url)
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
                            Link(destination: album.url) {
                                Label(String(localized: "Buy on Bandcamp"), systemImage: "cart")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        }
                        .padding(.top, 6)
                    }
                }

                if !album.packages.isEmpty {
                    self.formats(album.packages, albumURL: album.url)
                }

                self.tracklist(album)

                if !album.tags.isEmpty {
                    Text(album.tags.joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let about = album.about {
                    Text(about)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(28)
        }
    }

    private func formats(_ packages: [BandcampPackage], albumURL: URL) -> some View {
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
                Divider()
            }
        }
        .frame(maxWidth: 760)
    }
}
