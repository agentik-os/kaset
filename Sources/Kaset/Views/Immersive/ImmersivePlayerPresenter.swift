import Foundation
import Observation

@MainActor
@Observable
final class ImmersivePlayerPresenter {
    static let shared = ImmersivePlayerPresenter()

    private(set) var isBandcampPresented = false
    var showsUpNext = false

    @ObservationIgnored var activeSourceProvider: (() -> AppSource)?
    @ObservationIgnored var toggleMusic: (() -> Void)?
    @ObservationIgnored var toggleVideo: (() -> Void)?

    func toggle(source: AppSource? = nil) {
        switch source ?? self.activeSourceProvider?() ?? .bandcamp {
        case .bandcamp:
            self.isBandcampPresented.toggle()
        case .video:
            self.toggleVideo?()
        case .music:
            self.toggleMusic?()
        }
    }

    func toggleVideoFullView(for youtubePlayer: YouTubePlayerService) {
        if self.toggleVideo == nil {
            self.toggleVideo = {
                YouTubeVideoWindowController.shared.toggleFullView(for: youtubePlayer)
            }
        }
        self.toggle(source: .video)
    }

    func dismiss() {
        self.isBandcampPresented = false
    }
}
