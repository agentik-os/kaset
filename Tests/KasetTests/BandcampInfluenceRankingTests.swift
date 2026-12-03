import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp Influence ranking")
struct BandcampInfluenceRankingTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT") ?? .gmt
        return calendar
    }

    private static func url(_ string: String) -> URL {
        URL(string: string) ?? URL(fileURLWithPath: "/")
    }

    private static let artistPage = BandcampFollowedPage(bandID: 1, name: "Noisia", url: url("https://noisia.bandcamp.com"))
    private static let labelPage = BandcampFollowedPage(
        bandID: 2, name: "Deep Jungle", url: url("https://deepjungle.bandcamp.com"), isLabel: true
    )

    private static func release(
        _ key: String,
        daysAgo: Double?,
        formats: Set<BandcampPhysicalFormat> = [],
        source: BandcampFollowedPage = Self.artistPage,
        preorder: Bool = false,
        tags: [String] = [],
        label: (Int64, String)? = nil,
        order: Int = 0
    ) -> BandcampInfluenceRelease {
        let date = daysAgo.map { Self.now.addingTimeInterval(-$0 * 86400) }
        let details = BandcampReleaseDetails(
            key: key, itemID: Int64(key.dropFirst()) ?? 0, isTrack: false,
            url: Self.url("https://example.bandcamp.com/album/\(key)"),
            title: "Release \(key)", artist: source.isLabel ? "Someone" : source.name, sellerName: source.name,
            bandID: source.bandID, artID: nil, releaseDate: date, isPreorder: preorder, formats: formats,
            packageTitles: [], tags: tags.map { BandcampTag(name: $0, slug: $0) }, locationTags: [],
            labelName: label?.1, labelID: label?.0, merchSoldOut: false, featuredTrackID: nil, fetchedAt: Self.now
        )
        return BandcampInfluenceRelease(details: details, source: source, releaseDate: date, order: order)
    }

    private static func keys(
        _ releases: [BandcampInfluenceRelease],
        filter: BandcampInfluenceFilter,
        heard: Set<String> = []
    ) -> [String] {
        BandcampInfluenceRanking.filter(
            releases,
            filter: filter,
            isHeard: { heard.contains($0.id) },
            now: Self.now,
            calendar: Self.calendar
        ).map(\.id)
    }

    @Test("Period boundaries, with pre-orders always in")
    func periods() {
        let releases = [
            Self.release("a6", daysAgo: 6),
            Self.release("a8", daysAgo: 8),
            Self.release("a99", daysAgo: -10, preorder: true),
        ]
        var filter = BandcampInfluenceFilter(period: .week)
        #expect(Set(Self.keys(releases, filter: filter)) == ["a6", "a99"])
        filter.period = .all
        #expect(Self.keys(releases, filter: filter).count == 3)
    }

    @Test("Vinyl and digital-only filters")
    func formats() {
        let releases = [
            Self.release("a1", daysAgo: 1, formats: [.vinyl]),
            Self.release("a2", daysAgo: 2),
            Self.release("a3", daysAgo: 3, formats: [.cd, .cassette]),
        ]
        #expect(Self.keys(releases, filter: BandcampInfluenceFilter(format: .vinyl)) == ["a1"])
        #expect(Self.keys(releases, filter: BandcampInfluenceFilter(format: .digitalOnly)) == ["a2"])
        #expect(Self.keys(releases, filter: BandcampInfluenceFilter(format: .cassette)) == ["a3"])
    }

    @Test("Source filter splits labels and artists")
    func sources() {
        let releases = [Self.release("a1", daysAgo: 1), Self.release("a2", daysAgo: 2, source: Self.labelPage)]
        #expect(Self.keys(releases, filter: BandcampInfluenceFilter(source: .labels)) == ["a2"])
        #expect(Self.keys(releases, filter: BandcampInfluenceFilter(source: .artists)) == ["a1"])
    }

    @Test("Unheard only drops heard and owned releases")
    func unheard() {
        let releases = [Self.release("a1", daysAgo: 1), Self.release("a2", daysAgo: 2), Self.release("a3", daysAgo: 3)]
        let filter = BandcampInfluenceFilter(unheardOnly: true)
        #expect(Self.keys(releases, filter: filter, heard: ["a1", "a3"]) == ["a2"])
    }

    @Test("Tag filter")
    func tagFilter() {
        let releases = [Self.release("a1", daysAgo: 1, tags: ["jungle"]), Self.release("a2", daysAgo: 2, tags: ["techno"])]
        #expect(Self.keys(releases, filter: BandcampInfluenceFilter(tagSlug: "techno")) == ["a2"])
    }

    @Test("Pre-orders come first, soonest first, then newest first")
    func sorting() {
        let releases = [
            Self.release("a1", daysAgo: 10, order: 0),
            Self.release("a2", daysAgo: -20, preorder: true, order: 1),
            Self.release("a3", daysAgo: 1, order: 2),
            Self.release("a4", daysAgo: -5, order: 3),
            Self.release("a5", daysAgo: 1, order: 1),
        ]
        let sorted = BandcampInfluenceRanking.sorted(releases, now: Self.now).map(\.id)
        #expect(sorted == ["a4", "a2", "a5", "a3", "a1"])
    }

    @Test("Releases fall into date buckets")
    func grouping() {
        let releases = [
            Self.release("a1", daysAgo: -3, preorder: true),
            Self.release("a2", daysAgo: 3),
            Self.release("a3", daysAgo: 20),
            Self.release("a4", daysAgo: 60),
            Self.release("a5", daysAgo: 200),
            Self.release("a6", daysAgo: 500),
            Self.release("a7", daysAgo: nil),
        ]
        let groups = BandcampInfluenceRanking.group(releases, now: Self.now, calendar: Self.calendar)
        #expect(groups.map(\.group) == BandcampInfluenceGroup.allCases)
        #expect(groups.last?.releases.map(\.id) == ["a6", "a7"])
    }

    @Test("Each page keeps its newest six releases of the last year, or its newest one")
    func pickEntries() {
        func entry(_ id: Int64, daysAgo: Double) -> BandcampDiscographyEntry {
            BandcampDiscographyEntry(
                itemID: id, isTrack: false, title: "\(id)", artist: "A", bandID: 1, artID: nil,
                releaseDate: Self.now.addingTimeInterval(-daysAgo * 86400)
            )
        }
        let recent = (1 ... 8).map { entry(Int64($0), daysAgo: Double($0)) } + [entry(99, daysAgo: -5)]
        #expect(BandcampInfluenceRanking.pickEntries(recent, now: Self.now).map(\.itemID) == [99, 1, 2, 3, 4, 5])
        let old = [entry(1, daysAgo: 900), entry(2, daysAgo: 400)]
        #expect(BandcampInfluenceRanking.pickEntries(old, now: Self.now).map(\.itemID) == [2])
    }

    @Test("Top tags are counted across releases")
    func topTags() {
        let releases = [
            Self.release("a1", daysAgo: 1, tags: ["jungle", "dnb"]),
            Self.release("a2", daysAgo: 2, tags: ["dnb"]),
        ]
        #expect(BandcampInfluenceRanking.topTags(releases).map(\.slug) == ["dnb", "jungle"])
        #expect(BandcampInfluenceRanking.topTags(releases, limit: 1).map(\.slug) == ["dnb"])
    }

    @Test("The active tag keeps its chip after the filters drop it from the top tags")
    func activeTagChip() {
        let pool = [Self.release("a1", daysAgo: 1, tags: ["dnb"])]
        let all = pool + [Self.release("a2", daysAgo: 200, tags: ["dub-techno"])]
        #expect(BandcampInfluenceRanking.tagChips(pool, active: nil).map(\.slug) == ["dnb"])
        #expect(BandcampInfluenceRanking.tagChips(pool, active: "dnb").map(\.slug) == ["dnb"])
        #expect(BandcampInfluenceRanking.tagChips(pool, active: "dub-techno", fallback: all).map(\.slug) == ["dub-techno", "dnb"])
        #expect(BandcampInfluenceRanking.tagChips([], active: "gone").map(\.name) == ["gone"])
    }

    @Test("Duplicates keep the release from the earliest followed page")
    func merging() {
        let fromLabel = Self.release("a1", daysAgo: 1, source: Self.labelPage, order: 3)
        let fromArtist = Self.release("a1", daysAgo: 1, order: 1)
        let merged = BandcampInfluenceRanking.mergeReleases([fromLabel, fromArtist, Self.release("a2", daysAgo: 2, order: 2)])
        #expect(merged.map(\.id) == ["a1", "a2"])
        #expect(merged.first?.source.bandID == Self.artistPage.bandID)
    }

    private static func seed(_ key: String, kind: BandcampInfluenceSeedKind = .purchase) -> BandcampInfluenceSeed {
        BandcampInfluenceSeed(key: key, title: "Seed \(key)", url: Self.url("https://seed.bandcamp.com/album/\(key)"), kind: kind)
    }

    private static func recommendation(artistID: String?, artist: String = "Harmony", supporters: String? = nil) -> BandcampRecommendation {
        BandcampRecommendation(
            item: BandcampItem(
                id: "rec-\(artistID ?? "none")", kind: .album, title: "Rec", artist: artist,
                url: Self.url("https://\(artist.lowercased().replacingOccurrences(of: " ", with: "")).bandcamp.com/album/rec"),
                tralbumKey: "a5"
            ),
            artistID: artistID,
            supportersText: supporters,
            comment: nil,
            commentAuthor: nil,
            previewTrack: nil
        )
    }

    @Test("Two seeds recommending the same page count twice")
    func seedsAccumulate() throws {
        let groups = [
            BandcampInfluenceSeedRecommendations(seed: Self.seed("a1"), recommendations: [Self.recommendation(artistID: "10")]),
            BandcampInfluenceSeedRecommendations(
                seed: Self.seed("a2", kind: .wishlist),
                recommendations: [Self.recommendation(artistID: "10", supporters: "supported by 99 fans who also own “X”")]
            ),
            BandcampInfluenceSeedRecommendations(seed: Self.seed("a3", kind: .followedRelease), recommendations: [Self.recommendation(artistID: "10")]),
        ]
        let candidates = BandcampInfluenceRanking.candidates(recommendations: groups, rosters: [], labelCredits: [], excluded: [])
        let candidate = try #require(candidates.first)
        #expect(candidate.bandID == 10)
        #expect(candidate.recordSeeds.count == 2)
        #expect(candidate.followedReleaseSeeds.count == 1)
        #expect(candidate.strongestSupport?.count == 99)
        #expect(candidate.url?.absoluteString == "https://harmony.bandcamp.com")
        #expect(abs(candidate.score - (6 + 1.5 + 1)) < 0.0001)
    }

    @Test("Followed, dismissed and id-less recommendations are left out")
    func exclusions() {
        let groups = [
            BandcampInfluenceSeedRecommendations(seed: Self.seed("a1"), recommendations: [
                Self.recommendation(artistID: "10"),
                Self.recommendation(artistID: "11", artist: "Other"),
                Self.recommendation(artistID: "12", artist: "Third"),
                Self.recommendation(artistID: nil, artist: "Nobody"),
            ]),
        ]
        let candidates = BandcampInfluenceRanking.candidates(recommendations: groups, rosters: [], labelCredits: [], excluded: [10, 11])
        #expect(candidates.map(\.bandID) == [12])
    }

    @Test("Roster evidence adds up across labels and credits count distinct artists")
    func rostersAndCredits() throws {
        let harmony = BandcampRosterArtist(bandID: 20, name: "Harmony", imageID: nil, location: "London, UK")
        let rosters = [
            BandcampInfluenceRoster(labelName: "Deep Jungle", labelURL: Self.url("https://deepjungle.bandcamp.com"), artists: [harmony]),
            BandcampInfluenceRoster(labelName: "Other Label", labelURL: Self.url("https://other.bandcamp.com"), artists: [harmony]),
        ]
        let credits = [
            BandcampInfluenceLabelCredit(labelID: 30, labelName: "VISION", artistName: "Noisia"),
            BandcampInfluenceLabelCredit(labelID: 30, labelName: "VISION", artistName: "Phace"),
            BandcampInfluenceLabelCredit(labelID: 30, labelName: "VISION", artistName: "Noisia"),
        ]
        let candidates = BandcampInfluenceRanking.candidates(recommendations: [], rosters: rosters, labelCredits: credits, excluded: [])
        let rostered = try #require(candidates.first { $0.bandID == 20 })
        #expect(rostered.rosterLabels.count == 2)
        #expect(rostered.score == 4)
        #expect(rostered.url == nil)
        #expect(rostered.location == "London, UK")
        let label = try #require(candidates.first { $0.bandID == 30 })
        #expect(label.isLabel)
        #expect(label.creditedArtists == ["Noisia", "Phace"])
        #expect(label.score == 4)
    }

    @Test("Ties keep first-seen order and the limit holds")
    func tiesAndLimit() {
        let groups = [
            BandcampInfluenceSeedRecommendations(seed: Self.seed("a1"), recommendations: (1 ... 5).map {
                Self.recommendation(artistID: "\($0)", artist: "Artist \($0)")
            }),
        ]
        let candidates = BandcampInfluenceRanking.candidates(recommendations: groups, rosters: [], labelCredits: [], excluded: [], limit: 3)
        #expect(candidates.map(\.bandID) == [1, 2, 3])
    }

    @Test("Label credits come only from artist pages, for labels other than the page")
    func labelCredits() {
        let releases = [
            Self.release("a1", daysAgo: 1, label: (30, "VISION")),
            Self.release("a2", daysAgo: 1, label: (1, "Noisia")),
            Self.release("a3", daysAgo: 1, source: Self.labelPage, label: (40, "Sub")),
            Self.release("a4", daysAgo: 2, label: (30, "VISION")),
        ]
        let credits = BandcampInfluenceRanking.labelCredits(releases)
        #expect(credits == [BandcampInfluenceLabelCredit(labelID: 30, labelName: "VISION", artistName: "Noisia")])
    }

    @Test("A release card carries its format badge and source")
    func releaseItem() {
        let release = Self.release("a1", daysAgo: -2, formats: [.vinyl], source: Self.labelPage, preorder: true)
        let item = release.item(now: Self.now)
        #expect(item.id == "influence-a1")
        #expect(item.physicalFormat == BandcampFormat.vinyl.label)
        #expect(item.tralbumKey == "a1")
        #expect(item.subtitle?.contains("Deep Jungle") == true)
        let own = Self.release("a2", daysAgo: 3).item(now: Self.now)
        #expect(own.subtitle?.contains("Noisia") == false)
    }

    @Test("Followed items become pages with their band id")
    func followedPages() {
        let item = BandcampItem(
            id: "following-5", kind: .band, title: "Waeys", url: Self.url("https://waeys.bandcamp.com"),
            subtitle: "Amsterdam, Netherlands", tralbumKey: "b5"
        )
        let page = BandcampFollowedPage(followedItem: item)
        #expect(page?.bandID == 5)
        #expect(page?.location == "Amsterdam, Netherlands")
        let fan = BandcampItem(id: "fan", kind: .fan, title: "Fan", url: Self.url("https://bandcamp.com/fan"), tralbumKey: "f1")
        #expect(BandcampFollowedPage(followedItem: fan) == nil)
    }
}
