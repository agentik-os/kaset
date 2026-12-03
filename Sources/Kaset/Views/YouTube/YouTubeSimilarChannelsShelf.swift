import SwiftUI

struct YouTubeSimilarChannelsShelf: View {
    let channelId: String
    let videos: [YouTubeVideo]
    @State private var loader: YouTubeSimilarChannelsLoader

    init(channelId: String, videos: [YouTubeVideo], client: any YouTubeClientProtocol) {
        self.channelId = channelId
        self.videos = videos
        self._loader = State(initialValue: YouTubeSimilarChannelsLoader(channelId: channelId, client: client))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !self.loader.similar.isEmpty {
                self.row(
                    title: String(localized: "Similar channels"),
                    help: String(localized: "Channels that keep coming up next to this channel's videos"),
                    items: self.loader.similar.map {
                        Entry(
                            channelId: $0.channelId,
                            name: $0.name,
                            detail: $0.subscriberCountText,
                            thumbnailURL: $0.thumbnailURL
                        )
                    }
                )
            } else if self.loader.isLoading {
                self.placeholderRow
            }
            ForEach(self.loader.featured) { shelf in
                self.row(
                    title: shelf.title,
                    help: String(localized: "Channels this channel features"),
                    items: shelf.channels.map {
                        Entry(
                            channelId: $0.channelId,
                            name: $0.name,
                            detail: $0.subscriberCountText,
                            thumbnailURL: $0.thumbnailURL
                        )
                    }
                )
            }
        }
        .task(id: self.channelId) {
            await self.loader.load(videos: self.videos)
        }
    }

    private struct Entry: Identifiable {
        let channelId: String
        let name: String
        let detail: String?
        let thumbnailURL: URL?

        var id: String {
            self.channelId
        }
    }

    private func row(title: String, help: String, items: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.semibold))
                .help(help)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(items) { entry in
                        NavigationLink(value: YouTubeRoute.channel(channelId: entry.channelId)) {
                            VStack(spacing: 6) {
                                CachedAsyncImage(
                                    url: entry.thumbnailURL,
                                    targetSize: CGSize(width: 88, height: 88)
                                ) { image in
                                    image
                                        .resizable()
                                        .scaledToFill()
                                } placeholder: {
                                    Circle()
                                        .fill(.quaternary)
                                        .overlay {
                                            Text(entry.name.prefix(1).uppercased())
                                                .font(.title2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                        }
                                }
                                .frame(width: 88, height: 88)
                                .clipShape(.circle)
                                Text(entry.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                if let detail = entry.detail {
                                    Text(detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 104)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(entry.name)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var placeholderRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Similar channels"))
                .font(.title3.weight(.semibold))
            HStack(spacing: 18) {
                ForEach(0 ..< 6, id: \.self) { _ in
                    Circle()
                        .fill(.quaternary)
                        .frame(width: 88, height: 88)
                }
            }
            .redacted(reason: .placeholder)
        }
    }
}
