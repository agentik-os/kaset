import DiggerKit
import Foundation
import Testing

@Suite("DIGGER context text")
struct DiggerContextTextTests {
    private let date = Date(timeIntervalSince1970: 1_796_299_200)
    private let utc = TimeZone(identifier: "UTC") ?? .current

    @Test("Bandcamp playback and an open album page")
    func bandcamp() {
        let text = DiggerContextText.handoffText(
            nowPlaying: DiggerNowPlaying(
                source: .bandcamp,
                isPlaying: true,
                title: "Phylyps Trak",
                artist: "Basic Channel",
                album: "BCD",
                url: "https://basicchannel.bandcamp.com/album/bcd"
            ),
            page: DiggerPage(source: "bandcamp", section: "search", bandcampURL: "https://x.bandcamp.com/album/y", title: "Y"),
            date: self.date,
            timeZone: self.utc
        )
        #expect(text == "Kaset context (2026-12-03). Playing on Bandcamp: \"Phylyps Trak\" by Basic Channel (from \"BCD\"), "
            + "https://basicchannel.bandcamp.com/album/bcd. Open page: Bandcamp album \"Y\" https://x.bandcamp.com/album/y. "
            + "Dig from here with kasetctl (see the Kaset instructions).")
    }

    @Test("Nothing playing and a music view")
    func nothing() {
        let text = DiggerContextText.handoffText(
            nowPlaying: .nothing,
            page: DiggerPage(source: "music", section: "home"),
            date: self.date,
            timeZone: self.utc
        )
        #expect(text == "Kaset context (2026-12-03). Nothing is playing. Open view: YouTube Music, home. Dig from here with kasetctl (see the Kaset instructions).")
    }

    @Test("Paused YouTube video with quotes in the title")
    func video() {
        let text = DiggerContextText.handoffText(
            nowPlaying: DiggerNowPlaying(source: .video, isPlaying: false, title: "Live \"set\"\nB2B", artist: "Boiler Room", videoId: "abc123"),
            page: DiggerPage(source: "video"),
            date: self.date,
            timeZone: self.utc
        )
        #expect(text.contains("Paused on YouTube: \"Live 'set' B2B\" by Boiler Room, videoId abc123."))
        #expect(!text.contains("\n"))
    }

    @Test("The text contains no account details")
    func noSecrets() {
        let text = DiggerContextText.panelContext(nowPlaying: .nothing, page: DiggerPage(source: "bandcamp"), date: self.date, timeZone: self.utc)
        #expect(text == "Today is 2026-12-03.\nNothing is playing.\nOpen view: Bandcamp.")
    }
}
