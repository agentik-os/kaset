import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp navigator")
@MainActor
struct BandcampNavigatorTests {
    private func url(_ string: String) throws -> URL {
        try #require(URL(string: string))
    }

    @Test("Album and track URLs open the release page")
    func releases() throws {
        let album = try self.url("https://artist.bandcamp.com/album/name")
        #expect(BandcampNavigator.route(for: album) == .album(album))
        let track = try self.url("https://artist.bandcamp.com/track/song")
        #expect(BandcampNavigator.route(for: track) == .album(track))
    }

    @Test("Artist and label URLs open the band root")
    func bands() throws {
        let root = try self.url("https://label.bandcamp.com")
        #expect(try BandcampNavigator.route(for: self.url("https://label.bandcamp.com/music")) == .band(root))
        #expect(try BandcampNavigator.route(for: self.url("https://label.bandcamp.com/")) == .band(root))
    }

    @Test("bandcamp.com profile URLs open the fan page")
    func fans() throws {
        let fan = try self.url("https://bandcamp.com/somefan")
        #expect(BandcampNavigator.route(for: fan) == .fan(fan))
    }

    @Test("The page tracker only clears its own page")
    func pageTracker() throws {
        let tracker = DiggerPageTracker()
        let first = try self.url("https://a.bandcamp.com/album/x")
        let second = try self.url("https://b.bandcamp.com/album/y")
        tracker.show(DiggerBandcampPageContext(url: first, title: "X"))
        tracker.show(DiggerBandcampPageContext(url: second, title: "Y"))
        tracker.hide(first)
        #expect(tracker.bandcampPage?.url == second)
        tracker.hide(second)
        #expect(tracker.bandcampPage == nil)
    }
}
