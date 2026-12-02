import AppIntents
import KasetWidgetKit
import SwiftUI
import WidgetKit

@main
struct KasetWidgetBundle: WidgetBundle {
    var body: some Widget {
        KasetNowPlayingWidget()
    }
}

struct KasetNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: KasetWidgetStore.widgetKind, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    NowPlayingBackground(artwork: entry.artwork)
                }
        }
        .configurationDisplayName("Kaset Now Playing")
        .description("Cover, like, subscribe, next and volume for what Kaset is playing.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: KasetWidgetSnapshot?
    let artwork: NSImage?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in _: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), snapshot: Self.sample, artwork: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        if context.isPreview, KasetWidgetStore.readSnapshot() == nil {
            completion(NowPlayingEntry(date: Date(), snapshot: Self.sample, artwork: nil))
            return
        }
        completion(Self.currentEntry())
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let entry = Self.currentEntry()
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
    }

    private static func currentEntry() -> NowPlayingEntry {
        let snapshot = KasetWidgetStore.readSnapshot()
        let artwork = snapshot == nil ? nil : NSImage(contentsOf: KasetWidgetStore.artworkURL)
        return NowPlayingEntry(date: Date(), snapshot: snapshot, artwork: artwork)
    }

    private static let sample = KasetWidgetSnapshot(
        source: .video,
        title: "Never Gonna Give You Up",
        subtitle: "Rick Astley",
        isPlaying: true,
        isLiked: true,
        isSubscribed: false,
        canSubscribe: true,
        volume: 0.7,
        artworkURL: nil,
        queueLabel: "Channel queue 3/139"
    )
}

struct NowPlayingBackground: View {
    let artwork: NSImage?

    var body: some View {
        ZStack {
            Color.black
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 30)
                    .opacity(0.55)
            }
            LinearGradient(
                colors: [.black.opacity(0.15), .black.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowPlayingEntry

    var body: some View {
        Group {
            if let snapshot = self.entry.snapshot {
                switch self.family {
                case .systemSmall:
                    self.small(snapshot)
                case .systemLarge:
                    self.large(snapshot)
                default:
                    self.medium(snapshot)
                }
            } else {
                self.empty
            }
        }
        .foregroundStyle(.white)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "play.square.stack")
                .font(.largeTitle)
            Text("Nothing playing in Kaset")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private func small(_ snapshot: KasetWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                self.cover(size: 58)
                Spacer(minLength: 0)
                self.iconButton(
                    snapshot.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup",
                    intent: WidgetToggleLikeIntent()
                )
            }
            Spacer(minLength: 0)
            Text(snapshot.title)
                .font(.caption.bold())
                .lineLimit(2)
            HStack(spacing: 0) {
                self.iconButton("backward.fill", intent: WidgetPreviousIntent())
                Spacer(minLength: 0)
                self.iconButton(snapshot.isPlaying ? "pause.fill" : "play.fill", intent: WidgetTogglePlayPauseIntent())
                Spacer(minLength: 0)
                self.iconButton("forward.fill", intent: WidgetNextIntent())
            }
        }
    }

    private func medium(_ snapshot: KasetWidgetSnapshot) -> some View {
        HStack(spacing: 12) {
            self.cover(size: 118)
            VStack(alignment: .leading, spacing: 6) {
                self.titles(snapshot)
                Spacer(minLength: 0)
                self.transport(snapshot)
                self.extras(snapshot)
            }
        }
    }

    private func large(_ snapshot: KasetWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            self.cover(size: 200)
                .frame(maxWidth: .infinity)
            self.titles(snapshot)
            Spacer(minLength: 0)
            self.transport(snapshot)
            self.extras(snapshot)
        }
    }

    private func titles(_ snapshot: KasetWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.title)
                .font(.headline)
                .lineLimit(2)
            if let subtitle = snapshot.subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            if let queue = snapshot.queueLabel {
                Label(queue, systemImage: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
        }
    }

    private func transport(_ snapshot: KasetWidgetSnapshot) -> some View {
        HStack(spacing: 0) {
            self.iconButton("backward.fill", intent: WidgetPreviousIntent())
            Spacer(minLength: 0)
            self.iconButton(
                snapshot.isPlaying ? "pause.fill" : "play.fill",
                intent: WidgetTogglePlayPauseIntent(),
                prominent: true
            )
            Spacer(minLength: 0)
            self.iconButton("forward.fill", intent: WidgetNextIntent())
        }
    }

    private func extras(_ snapshot: KasetWidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            self.iconButton(
                snapshot.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup",
                intent: WidgetToggleLikeIntent()
            )
            if snapshot.canSubscribe {
                Button(intent: WidgetToggleSubscribeIntent()) {
                    Text(snapshot.isSubscribed == true ? "Subscribed" : "Subscribe")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            snapshot.isSubscribed == true ? Color.white.opacity(0.18) : Color.red,
                            in: .capsule
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            self.iconButton("speaker.minus.fill", intent: WidgetVolumeDownIntent())
            Text("\(Int((snapshot.volume * 100).rounded()))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.75))
                .frame(minWidth: 22)
            self.iconButton("speaker.plus.fill", intent: WidgetVolumeUpIntent())
        }
    }

    private func cover(size: CGFloat) -> some View {
        Group {
            if let artwork = self.entry.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.35))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.12))
    }

    private func iconButton(
        _ systemName: String,
        intent: some AppIntent,
        prominent: Bool = false
    ) -> some View {
        Button(intent: intent) {
            Image(systemName: systemName)
                .font(prominent ? .title2 : .body)
                .frame(width: prominent ? 40 : 28, height: prominent ? 40 : 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
