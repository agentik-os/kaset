import SwiftUI

struct YouTubePlaylistsView: View {
    let viewModel: YouTubePlaylistsViewModel
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    var body: some View {
        Group {
            switch self.viewModel.loadingState {
            case .idle, .loading:
                LoadingView()
            case let .error(error):
                ErrorView(
                    title: error.title,
                    message: error.message,
                    isRetryable: error.isRetryable
                ) {
                    Task {
                        await self.viewModel.refresh()
                    }
                }
            case .loaded, .loadingMore:
                if self.viewModel.playlists.isEmpty {
                    ContentUnavailableView {
                        Label(String(localized: "No playlists"), systemImage: "list.and.film")
                    } description: {
                        Text("Playlists you create or save appear here.", comment: "Empty YouTube playlists description")
                    }
                } else {
                    self.playlistsList
                }
            }
        }
        .navigationTitle(Text("Playlists", comment: "YouTube playlists title"))
        .task(id: ObjectIdentifier(self.viewModel)) {
            await self.viewModel.load()
        }
    }

    private static let columns = [
        GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 16),
    ]

    private var playlistsList: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 20) {
                ForEach(self.viewModel.playlists) { playlist in
                    NavigationLink(value: YouTubeRoute.playlist(playlistId: playlist.playlistId)) {
                        YouTubePlaylistCard(playlist: playlist) {
                            await self.play(playlist)
                        }
                    }
                    .buttonStyle(.interactiveCard)
                }
            }
            .padding(.vertical, 20)
            .detailScrollContentInset()
        }
    }

    private func play(_ playlist: YouTubePlaylist) async {
        guard let detail = try? await self.viewModel.client.getPlaylist(playlistId: playlist.playlistId) else { return }
        let videos = detail.videos.filter { !$0.isShort }
        guard !videos.isEmpty else { return }
        self.youtubePlayer.startChannelQueue(YouTubeChannelQueue(
            channelId: "playlist:\(playlist.playlistId)",
            channelName: playlist.title,
            order: YouTubeChannelPlaybackOrder(),
            videos: videos
        ))
    }
}
