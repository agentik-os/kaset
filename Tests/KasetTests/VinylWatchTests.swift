import Foundation
import Testing
@testable import Kaset

@Suite("Vinyl watch list")
struct VinylWatchTests {
    private static let labelReleases = """
    {"pagination":{"items":4},"releases":[
    {"id":301,"title":"Heike","artist":"Ricardo Villalobos","catno":"RV 03R","year":2025,"format":"12\\", RE","thumb":"https://i.discogs.com/a.jpg","status":"Accepted"},
    {"id":300,"title":"Mondectro","artist":"Ricardo Villalobos","catno":"RV 11","year":2026,"format":"12\\"","thumb":"","status":"Accepted"},
    {"id":200,"title":"Heike","artist":"Ricardo Villalobos","catno":"RV 03","year":2003,"format":"12\\"","thumb":"","status":"Accepted"},
    {"id":199,"title":"Digital Only","artist":"Someone","catno":"none","year":2024,"format":"File, MP3","thumb":""}
    ]}
    """

    @Test("Label releases parse and drop digital-only formats")
    func parsesLabelReleases() {
        let releases = DiscogsWatchParser.releases(from: Data(Self.labelReleases.utf8)).filter(\.isVinyl)
        #expect(releases.map(\.id) == [301, 300, 200])
        #expect(releases.first?.catalogNumber == "RV 03R")
        #expect(releases.first?.thumbURL?.absoluteString == "https://i.discogs.com/a.jpg")
        #expect(releases.last?.catalogNumber == "RV 03")
    }

    @Test("A later pressing of an earlier title is a repress, and unseen releases are new")
    func marksRepressesAndNew() {
        let releases = DiscogsWatchParser.releases(from: Data(Self.labelReleases.utf8)).filter(\.isVinyl)
        let marked = WatchedReleaseFeed.mark(releases, seen: [200, 301], isFirstCheck: false)
        #expect(marked.first { $0.id == 301 }?.isRepress == true)
        #expect(marked.first { $0.id == 200 }?.isRepress == false)
        #expect(marked.filter(\.isNew).map(\.id) == [300])

        let first = WatchedReleaseFeed.mark(releases, seen: [], isFirstCheck: true)
        #expect(first.allSatisfy { !$0.isNew })
        #expect(WatchedReleaseFeed.sorted(marked).first?.id == 300)
    }

    @Test("Artist releases keep main roles only")
    func artistRoles() {
        let json = """
        {"releases":[{"id":1,"type":"master","title":"Kunststoff","artist":"Move D","role":"Main","year":1995},
        {"id":2,"type":"release","title":"Remix for someone","artist":"Other","role":"Remix","year":2001}]}
        """
        let releases = DiscogsWatchParser.releases(from: Data(json.utf8))
        #expect(releases.map(\.id) == [1])
        #expect(releases.first?.pageURL?.absoluteString == "https://www.discogs.com/master/1")
    }

    @Test("Search results map to labels or artists")
    func entities() {
        let json = #"{"results":[{"id":1818,"title":"Perlon","thumb":"","type":"label"}]}"#
        let entities = DiscogsWatchParser.entities(from: Data(json.utf8), kind: .label)
        #expect(entities == [DiscogsEntity(id: 1818, kind: .label, name: "Perlon", thumbURL: nil)])
    }
}
