import SwiftUI

struct BandcampPlayerBar: View {
    private let player = BandcampPlayerService.shared
    @State private var scrubPosition: Double?

    var body: some View {
        if let track = self.player.currentTrack {
            HStack(spacing: 14) {
                BandcampArtwork(url: track.artURL)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text([track.artist, track.albumTitle].compactMap(\.self).joined(separator: " — "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(minWidth: 140, maxWidth: 260, alignment: .leading)

                HStack(spacing: 14) {
                    Button(action: self.player.previous) {
                        Image(systemName: "backward.fill")
                    }
                    .help(String(localized: "Previous"))
                    Button(action: self.player.playPause) {
                        Image(systemName: self.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .frame(width: 26)
                    }
                    Button(action: self.player.next) {
                        Image(systemName: "forward.fill")
                    }
                    .disabled(!self.player.hasNext)
                    .help(String(localized: "Next"))
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    Text(Self.time(self.scrubPosition ?? self.player.progress))
                    Slider(
                        value: Binding(
                            get: { self.scrubPosition ?? self.player.progress },
                            set: { self.scrubPosition = $0 }
                        ),
                        in: 0 ... max(self.player.duration, 1),
                        onEditingChanged: { editing in
                            if !editing, let position = self.scrubPosition {
                                self.player.seek(to: position)
                                self.scrubPosition = nil
                            }
                        }
                    )
                    Text(Self.time(self.player.duration))
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(get: { self.player.volume }, set: { self.player.volume = $0 }),
                        in: 0 ... 1
                    )
                    .frame(width: 90)
                }

                if let albumURL = track.albumURL {
                    Link(destination: albumURL) {
                        Image(systemName: "cart")
                    }
                    .help(String(localized: "Buy on Bandcamp"))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .top) {
                Divider()
            }
        }
    }

    private static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        return Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}
