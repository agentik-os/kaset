import SwiftUI

struct YouTubeChannelPlayAllBar: View {
    let channel: YouTubeChannel
    @Bindable var builder: YouTubeChannelQueueBuilder
    let player: YouTubePlayerService

    private var activeQueue: YouTubeChannelQueue? {
        guard let queue = self.player.channelQueue, queue.channelId == self.channel.channelId else {
            return nil
        }
        return queue
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    await self.playAll()
                }
            } label: {
                Label(String(localized: "Play all"), systemImage: "play.fill")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(self.builder.isBusy)
            .help(String(localized: "Play every video of this channel, in the chosen order, without switching to other channels"))

            self.sortMenu

            self.statusView

            Spacer(minLength: 0)
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker(String(localized: "Sort by"), selection: self.$builder.order.key) {
                ForEach(YouTubeChannelSortKey.allCases) { key in
                    Label(key.label, systemImage: key.systemImage).tag(key)
                }
            }
            .pickerStyle(.inline)

            Picker(String(localized: "Order"), selection: self.$builder.order.direction) {
                ForEach(YouTubeChannelSortDirection.allCases, id: \.self) { direction in
                    Text(direction.label(for: self.builder.order.key)).tag(direction)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(
                "\(self.builder.order.key.label) · \(self.builder.order.direction.label(for: self.builder.order.key))",
                systemImage: "arrow.up.arrow.down"
            )
        }
        .menuStyle(.button)
        .controlSize(.large)
        .fixedSize()
        .disabled(self.builder.isBusy)
    }

    @ViewBuilder
    private var statusView: some View {
        switch self.builder.state {
        case let .loadingVideos(count):
            self.progressLabel(String(localized: "Loading videos… \(count)"))
        case let .countingLikes(done, total):
            self.progressLabel(String(localized: "Counting likes… \(done)/\(total)"))
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        case .idle:
            if let queue = self.activeQueue {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                    if let position = queue.position(of: self.player.currentVideo?.videoId) {
                        Text("Channel queue \(position)/\(queue.videos.count)")
                    } else {
                        Text("Channel queue · \(queue.videos.count) videos")
                    }
                    Button {
                        self.player.endChannelQueue()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "Stop the channel queue"))
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func progressLabel(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button(String(localized: "Cancel")) {
                self.builder.cancel()
            }
            .buttonStyle(.borderless)
        }
    }

    private func playAll() async {
        let videos = await self.builder.buildQueue()
        guard !videos.isEmpty else { return }
        self.player.startChannelQueue(YouTubeChannelQueue(
            channelId: self.channel.channelId,
            channelName: self.channel.name,
            order: self.builder.order,
            videos: videos
        ))
    }
}
