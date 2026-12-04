import SwiftUI

struct VideoRowView: View {
    let video: YouTubeVideo

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VideoThumbnailView(video: self.video, targetSize: CGSize(width: 160, height: 90))
                .frame(width: 160)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.video.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.video.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                let meta = [self.video.viewCountText, self.video.publishedText].compactMap(\.self)
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ChannelRowView: View {
    let channel: YouTubeChannel

    var body: some View {
        HStack(spacing: 12) {
            CachedAsyncImage(
                url: self.channel.thumbnailURL,
                targetSize: CGSize(width: 48, height: 48)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Circle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "person.fill")
                            .foregroundStyle(.tertiary)
                    }
            }
            .frame(width: 48, height: 48)
            .clipShape(.circle)

            VStack(alignment: .leading, spacing: 3) {
                Text(self.channel.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                let meta = [self.channel.handle, self.channel.subscriberCountText]
                    .compactMap(\.self)
                if !meta.isEmpty {
                    Text(meta.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let snippet = self.channel.descriptionSnippet {
                    Text(snippet)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct YouTubePlaylistRowView: View {
    let playlist: YouTubePlaylist

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CachedAsyncImage(
                url: self.playlist.thumbnailURL,
                targetSize: CGSize(width: 160, height: 90)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "list.and.film")
                            .foregroundStyle(.tertiary)
                    }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(width: 160)
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .bottomTrailing) {
                if let videoCountText = self.playlist.videoCountText {
                    Text(videoCountText)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .padding(6)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(self.playlist.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.playlist.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Text("Playlist", comment: "Kind label on playlist rows")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct YouTubePlaylistCard: View {
    let playlist: YouTubePlaylist
    var onPlay: (() async -> Void)?

    @State private var isHovering = false
    @State private var isStarting = false
    @FocusState private var isHeartFocused: Bool

    private var isLiked: Bool {
        DiggingLikeController.shared.isYouTubePlaylistLiked(self.playlist)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedAsyncImage(
                url: self.playlist.thumbnailURL,
                targetSize: CGSize(width: 320, height: 180)
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "list.and.film")
                            .font(.system(size: 24))
                            .foregroundStyle(.tertiary)
                    }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 8))
            .overlay {
                if self.onPlay != nil, self.isHovering || self.isStarting {
                    Button {
                        Task {
                            guard !self.isStarting, let onPlay = self.onPlay else { return }
                            self.isStarting = true
                            HapticService.playback()
                            await onPlay()
                            self.isStarting = false
                        }
                    } label: {
                        ZStack {
                            if self.isStarting {
                                ProgressView()
                                    .controlSize(.small)
                                    .frame(width: 44, height: 44)
                                    .compatGlass(in: .circle)
                            } else {
                                LiquidGlassPlayIcon(size: CGSize(width: 44, height: 44), interactive: true)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Play"))
                    .accessibilityLabel(String(localized: "Play \(self.playlist.title)"))
                    .transition(.opacity)
                }
            }
            .overlay {
                let isVisible = DigCoverHeartButton.isVisible(
                    isHovering: self.isHovering,
                    isFocused: self.isHeartFocused,
                    isLiked: self.isLiked
                )
                DigCoverHeartButton(
                    isLiked: self.isLiked,
                    help: String(localized: "Like: saves to Finds with where you heard it")
                ) {
                    DiggingLikeController.shared.toggleYouTubePlaylist(self.playlist)
                }
                .focused(self.$isHeartFocused)
                .offset(x: self.onPlay == nil ? 0 : 46)
                .opacity(isVisible ? 1 : 0)
                .allowsHitTesting(isVisible)
            }
            .animation(AppAnimation.quick, value: self.isHovering)
            .animation(AppAnimation.quick, value: self.isHeartFocused)
            .overlay(alignment: .bottomTrailing) {
                if let videoCountText = self.playlist.videoCountText {
                    Text(videoCountText)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .padding(6)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(self.playlist.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let channelName = self.playlist.channelName {
                    Text(channelName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            self.isHovering = hovering
        }
        .accessibilityElement(children: .contain)
    }
}
