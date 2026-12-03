import Foundation
import Testing
@testable import Kaset

@Suite("Now playing links")
struct NowPlayingLinkTests {
    @Test("Music and YouTube links use their own hosts")
    func links() {
        #expect(NowPlayingLink.music(videoId: "abc123")?.absoluteString == "https://music.youtube.com/watch?v=abc123")
        #expect(NowPlayingLink.youtube(videoId: "abc123")?.absoluteString == "https://www.youtube.com/watch?v=abc123")
    }

    @Test("Copy link is the first option in both player bars")
    func controls() {
        #expect(PlayerBarControl.playbackOptions.first == .copyLink)
        #expect(YouTubePlayerBarControl.options.first == .copyLink)
    }
}
