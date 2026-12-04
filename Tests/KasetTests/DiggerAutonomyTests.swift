import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("DIGGER autonomy, quotas, follow, versions and scenes", .serialized, .tags(.service))
@MainActor
struct DiggerAutonomyTests {
    private final class Clock {
        var date = Date(timeIntervalSince1970: 1_796_000_000)
    }

    private final class State {
        var liked = false
        var alerts = 0
        var answer = true
        var wishlisted = false
        var removed = 0
        var following = false
        var follows: [Bool] = []
        var undo: (@MainActor () async throws -> Void)?
        var undoMessage: String?
    }

    private let scratch: ScratchDefaults

    init() throws {
        self.scratch = try ScratchDefaults(prefix: "digger-autonomy")
    }

    private static func calendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    private func autonomy(clock: Clock = Clock(), enabled: Bool = true) -> DiggerAutonomy {
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults, calendar: Self.calendar(), now: { clock.date })
        autonomy.isEnabled = enabled
        return autonomy
    }

    private static func album() -> BandcampAlbum {
        var album = BandcampAlbum(
            title: "Synthetic Release",
            artist: "Synthetic Artist",
            url: URL(string: "https://x.bandcamp.com/album/y") ?? URL(fileURLWithPath: "/"),
            artURL: nil,
            releaseDate: nil,
            about: nil,
            tags: [],
            tracks: [],
            packages: [],
            bandURL: nil,
            digitalPriceText: nil
        )
        album.itemID = 1
        album.itemType = "a"
        return album
    }

    private func toolbox(_ state: State, autonomy: DiggerAutonomy) -> DiggerToolbox {
        let toolbox = DiggerToolbox(log: DiggerActivityLog())
        toolbox.autonomy = autonomy
        toolbox.isBandcampSignedIn = { true }
        toolbox.fetchBandcampAlbum = { _ in Self.album() }
        toolbox.isBandcampWishlisted = { _ in state.wishlisted }
        toolbox.addToBandcampWishlist = { _ in state.wishlisted = true }
        toolbox.removeFromBandcampWishlist = { _ in
            state.removed += 1
            state.wishlisted = false
        }
        toolbox.confirmWishlist = { _, _, _ in
            state.alerts += 1
            return state.answer
        }
        toolbox.confirmLike = { _, _ in
            state.alerts += 1
            return state.answer
        }
        toolbox.confirmFollow = { _, _ in
            state.alerts += 1
            return state.answer
        }
        toolbox.likeTarget = { _ in
            DiggerLikeTarget(
                key: "music:synthetic",
                title: "Synthetic Track",
                artist: nil,
                source: .music,
                writesAccount: true,
                isLiked: { state.liked },
                like: {
                    state.liked = true
                    return nil
                }
            )
        }
        toolbox.fetchBandcampBand = { url in
            var band = BandcampBand(name: "Synthetic Label", url: url, imageURL: nil, location: nil, releases: [])
            band.bandID = 42
            return band
        }
        toolbox.isBandcampFollowing = { _ in state.following }
        toolbox.setBandcampFollowing = { _, _, follow in
            state.follows.append(follow)
            state.following = follow
        }
        toolbox.showUndo = { message, undo in
            state.undoMessage = message
            state.undo = undo
        }
        return toolbox
    }

    private func call(
        _ toolbox: DiggerToolbox,
        _ tool: DiggerTool,
        _ arguments: DiggerJSON = [:],
        origin: DiggerOrigin = .external(client: "codex")
    ) async -> DiggerToolEnvelope {
        await toolbox.execute(tool: tool.rawValue, arguments: arguments, origin: origin)
    }

    @Test("Quotas count per day, refill the next day and can be turned off")
    func quotas() throws {
        let clock = Clock()
        let autonomy = self.autonomy(clock: clock)
        #expect(autonomy.isEnabled)
        #expect(autonomy.quota(.like) == 30)
        #expect(autonomy.quota(.wishlist) == 15)
        #expect(autonomy.quota(.follow) == 10)
        autonomy.setQuota(2, for: .follow)
        let day = try #require(autonomy.reserve(.follow))
        #expect(autonomy.reserve(.follow) == day)
        #expect(autonomy.reserve(.follow) == nil)
        #expect(autonomy.used(.follow) == 2)
        autonomy.release(.follow, day: day)
        #expect(autonomy.remaining(.follow) == 1)
        clock.date = clock.date.addingTimeInterval(86400)
        #expect(autonomy.used(.follow) == 0)
        autonomy.isEnabled = false
        #expect(autonomy.reserve(.like) == nil)
        autonomy.setQuota(999, for: .like)
        #expect(autonomy.quota(.like) == DiggerAutonomy.quotaRange.upperBound)
        autonomy.setQuota(-3, for: .like)
        #expect(autonomy.quota(.like) == 0)
    }

    @Test("Quotas and the switch survive a relaunch")
    func persistence() {
        let defaults = self.scratch.defaults
        let clock = Clock()
        let first = DiggerAutonomy(defaults: defaults, calendar: Self.calendar(), now: { clock.date })
        first.isEnabled = true
        first.setQuota(3, for: .wishlist)
        _ = first.reserve(.wishlist)
        first.isEnabled = false
        let second = DiggerAutonomy(defaults: defaults, calendar: Self.calendar(), now: { clock.date })
        #expect(second.quota(.wishlist) == 3)
        #expect(second.used(.wishlist) == 1)
        #expect(!second.isEnabled)
    }

    @Test("like_current likes on its own within the quota, then asks")
    func likeWithinQuota() async throws {
        let state = State()
        let autonomy = self.autonomy()
        autonomy.setQuota(1, for: .like)
        let toolbox = self.toolbox(state, autonomy: autonomy)
        let first = await self.call(toolbox, .likeCurrent)
        let result = try #require(first.result)
        #expect(result["status"] == .string(DiggerLikeStatus.liked))
        #expect(result["message"]?.stringValue?.contains("quota") == true)
        #expect(state.alerts == 0)
        #expect(autonomy.used(.like) == 1)

        state.liked = false
        state.answer = false
        let second = await self.call(toolbox, .likeCurrent)
        #expect(try #require(second.result)["status"] == .string(DiggerLikeStatus.declined))
        #expect(state.alerts == 1)
    }

    @Test("An autonomous like that changes nothing gives the quota back")
    func likeRefund() async {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        toolbox.likeTarget = { _ in
            DiggerLikeTarget(
                key: "music:synthetic", title: "Synthetic Track", artist: nil, source: .music, writesAccount: true,
                isLiked: { false },
                like: { nil }
            )
        }
        let envelope = await self.call(toolbox, .likeCurrent)
        #expect(envelope.error?.code == DiggerToolError.Code.requestFailed)
        #expect(autonomy.used(.like) == 0)
    }

    @Test("bandcamp_wishlist_add adds on its own with an Undo that removes it")
    func wishlistUndo() async throws {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        let envelope = await self.call(toolbox, .bandcampWishlistAdd, ["url": "https://x.bandcamp.com/album/y"])
        #expect(try #require(envelope.result)["status"] == .string(DiggerActionResult.WishlistStatus.added))
        #expect(state.alerts == 0)
        #expect(state.wishlisted)
        #expect(state.undoMessage?.contains("Synthetic Release") == true)
        let undo = try #require(state.undo)
        try await undo()
        #expect(state.removed == 1)
        #expect(!state.wishlisted)
    }

    @Test("With autonomy off, the wishlist asks first and shows no Undo toast")
    func wishlistAsksWhenOff() async throws {
        let state = State()
        let autonomy = self.autonomy(enabled: false)
        let toolbox = self.toolbox(state, autonomy: autonomy)
        let envelope = await self.call(toolbox, .bandcampWishlistAdd, ["url": "https://x.bandcamp.com/album/y"])
        #expect(try #require(envelope.result)["status"] == .string(DiggerActionResult.WishlistStatus.added))
        #expect(state.alerts == 1)
        #expect(state.undo == nil)
        #expect(envelope.result?["message"] == nil)
    }

    @Test("A failed wishlist add gives the quota back")
    func wishlistFailureRefunds() async {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        toolbox.addToBandcampWishlist = { _ in throw URLError(.timedOut) }
        let envelope = await self.call(toolbox, .bandcampWishlistAdd, ["url": "https://x.bandcamp.com/album/y"])
        #expect(!envelope.ok)
        #expect(autonomy.used(.wishlist) == 0)
        #expect(state.undo == nil)
    }

    @Test("bandcamp_follow follows on its own with an Undo, and knows existing follows")
    func follow() async throws {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        let envelope = await self.call(toolbox, .bandcampFollow, ["url": "https://x.bandcamp.com/album/y"])
        let result = try #require(envelope.result)
        #expect(result["status"] == .string(DiggerFollowStatus.followed))
        #expect(result["title"] == "Synthetic Label")
        #expect(state.follows == [true])
        #expect(state.alerts == 0)
        let undo = try #require(state.undo)
        try await undo()
        #expect(state.follows == [true, false])

        state.following = true
        let again = await self.call(toolbox, .bandcampFollow, ["url": "https://x.bandcamp.com"])
        #expect(try #require(again.result)["status"] == .string(DiggerFollowStatus.alreadyFollowing))
        #expect(autonomy.used(.follow) == 1)
    }

    @Test("bandcamp_follow asks past the quota and needs a Bandcamp sign-in")
    func followAsksAndSignIn() async throws {
        let state = State()
        let autonomy = self.autonomy()
        autonomy.setQuota(0, for: .follow)
        let toolbox = self.toolbox(state, autonomy: autonomy)
        state.answer = false
        let declined = await self.call(toolbox, .bandcampFollow, ["url": "https://x.bandcamp.com"])
        #expect(try #require(declined.result)["status"] == .string(DiggerFollowStatus.declined))
        #expect(state.alerts == 1)
        #expect(state.follows.isEmpty)

        toolbox.isBandcampSignedIn = { false }
        let signedOut = await self.call(toolbox, .bandcampFollow, ["url": "https://x.bandcamp.com"])
        #expect(try #require(signedOut.result)["status"] == .string(DiggerFollowStatus.notSignedIn))
    }

    @Test("Autonomy is on for a fresh install, a stored Ask first is kept, and quota days follow Europe/Madrid")
    func defaultsOnFreshInstall() throws {
        let fresh = try ScratchDefaults(prefix: "digger-autonomy")
        let autonomy = DiggerAutonomy(defaults: fresh.defaults)
        #expect(autonomy.isEnabled)
        #expect(autonomy.reserve(.like) != nil)
        let optedOut = try ScratchDefaults(prefix: "digger-autonomy")
        optedOut.defaults.set(false, forKey: DiggerAutonomy.Keys.enabled)
        #expect(!DiggerAutonomy(defaults: optedOut.defaults).isEnabled)
        #expect(DiggerAutonomy.quotaCalendar.timeZone.identifier == "Europe/Madrid")
    }

    @Test("A refund after midnight does not touch the new day's quota")
    func refundAcrossMidnight() throws {
        let clock = Clock()
        let autonomy = self.autonomy(clock: clock)
        let day = try #require(autonomy.reserve(.wishlist))
        clock.date = clock.date.addingTimeInterval(86400)
        let next = try #require(autonomy.reserve(.wishlist))
        #expect(next != day)
        autonomy.release(.wishlist, day: day)
        #expect(autonomy.used(.wishlist) == 1)
        autonomy.release(.wishlist, day: next)
        #expect(autonomy.used(.wishlist) == 0)
    }

    @Test("kasetctl and AppleScript callers still get the alert while autonomy is on", arguments: ["kasetctl", "script"])
    func nonEngineOriginsAsk(client: String) async throws {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        let origin = DiggerOrigin.external(client: client)
        #expect(origin.engineName == nil)
        state.answer = false

        let wishlist = await self.call(toolbox, .bandcampWishlistAdd, ["url": "https://x.bandcamp.com/album/y"], origin: origin)
        #expect(try #require(wishlist.result)["status"] == .string(DiggerActionResult.WishlistStatus.declined))
        let like = await self.call(toolbox, .likeCurrent, origin: origin)
        #expect(try #require(like.result)["status"] == .string(DiggerLikeStatus.declined))
        let follow = await self.call(toolbox, .bandcampFollow, ["url": "https://x.bandcamp.com"], origin: origin)
        #expect(try #require(follow.result)["status"] == .string(DiggerFollowStatus.declined))

        #expect(state.alerts == 3)
        #expect(!state.wishlisted && !state.liked && state.follows.isEmpty)
        #expect(state.undo == nil)
        for action in DiggerAutonomy.Action.allCases {
            #expect(autonomy.used(action) == 0)
            #expect(autonomy.remaining(action) > 0)
        }
    }

    @Test("Panel engines and the plain external origin follow the engine rule")
    func originRule() async throws {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        let panel = await self.call(toolbox, .likeCurrent, origin: .panel(.grok))
        #expect(try #require(panel.result)["status"] == .string(DiggerLikeStatus.liked))
        #expect(state.alerts == 0)
        #expect(autonomy.used(.like) == 1)

        state.liked = false
        state.answer = true
        let unnamed = await self.call(toolbox, .likeCurrent, origin: .external)
        #expect(try #require(unnamed.result)["status"] == .string(DiggerLikeStatus.liked))
        #expect(state.alerts == 1)
        #expect(autonomy.used(.like) == 1)
    }

    @Test("version_check without a Discogs token sends nothing and says so")
    func versionNeedsToken() async throws {
        let state = State()
        let toolbox = self.toolbox(state, autonomy: self.autonomy())
        toolbox.makeVersionCheck = { request in
            VersionCheckModel(request: request, tokenProvider: { nil }, cache: nil)
        }
        let envelope = await self.call(toolbox, .versionCheck, ["artist": "Ricardo Villalobos", "title": "Heike (Nelson Machado Mix)"])
        let result = try #require(envelope.result).decode(DiggerVersionCheck.self)
        #expect(result.status == DiggerVersionStatus.needsToken)
        #expect(result.candidates.isEmpty)
        #expect(result.message?.contains("Discogs token") == true)
    }

    @Test("version_check without a track or arguments fails clearly")
    func versionNothingPlaying() async {
        let state = State()
        let toolbox = self.toolbox(state, autonomy: self.autonomy())
        toolbox.versionCandidate = { _ in nil }
        let envelope = await self.call(toolbox, .versionCheck)
        #expect(envelope.error?.code == DiggerToolError.Code.nothingPlaying)
    }

    @Test("version_check reports the exact pressings from the recorded Discogs answers")
    func versionFromFixtures() async throws {
        let state = State()
        let toolbox = self.toolbox(state, autonomy: self.autonomy())
        let session = MockURLProtocol.makeMockSession { request in
            let path = request.url?.path() ?? ""
            let response = HTTPURLResponse(url: request.url ?? URL(fileURLWithPath: "/"), statusCode: 200, httpVersion: nil, headerFields: nil)
                ?? HTTPURLResponse()
            let missing = HTTPURLResponse(url: request.url ?? URL(fileURLWithPath: "/"), statusCode: 404, httpVersion: nil, headerFields: nil)
                ?? HTTPURLResponse()
            switch path {
            case "/database/search":
                return try (response, DiscogsFixtures.data("discogs_search_heike_credit"))
            case "/masters/194211":
                return try (response, DiscogsFixtures.data("discogs_master_194211"))
            case "/masters/194211/versions":
                return try (response, DiscogsFixtures.data("discogs_master_194211_versions"))
            default:
                if path.hasPrefix("/releases/") {
                    let name = "discogs_release_\(path.dropFirst("/releases/".count))"
                    if Bundle.module.url(forResource: name, withExtension: "json") != nil {
                        return try (response, DiscogsFixtures.data(name))
                    }
                }
                return (missing, Data())
            }
        }
        toolbox.makeVersionCheck = { request in
            VersionCheckModel(request: request, client: DiscogsClient(session: session), tokenProvider: { "mock-token" }, cache: nil)
        }
        let envelope = await self.call(toolbox, .versionCheck, ["artist": "Ricardo Villalobos", "title": "Heike (Nelson Machado Mix)", "limit": 25])
        let result = try #require(envelope.result).decode(DiggerVersionCheck.self)
        #expect(result.status == DiggerVersionStatus.ready)
        let exact = Set(result.candidates.filter { $0.verdict == "exact" }.map(\.releaseId))
        #expect(exact == [105_494, 2_771_028])
        #expect(result.candidates.first?.verdict == "exact")
        #expect(result.candidates.allSatisfy { $0.url?.hasPrefix("https://www.discogs.com/") == true })
        #expect(result.pinnedReleaseId == nil)
    }

    @Test("Scene events map to dates, places, lineups and sources (synthetic data)")
    func sceneEventMapping() {
        var event = SceneEvent(id: "synthetic-event-1", title: "Synthetic Night", datePrecision: .exact)
        event.day = SceneDay(year: 2026, month: 12, day: 31)
        event.venue = SceneVenue(name: "Synthetic Club", city: "Synthetic City")
        event.lineup = (0 ..< 15).map { SceneSlot(unlinkedName: "Synthetic DJ \($0)", order: $0) }
        event.sources = [SceneSourceRecord(source: .musicBrainz, url: URL(string: "https://example.com/synthetic-event-1"), fetchedAt: .distantPast)]
        let mapped = DiggerToolbox.sceneEvent(event, reason: "Synthetic reason")
        #expect(mapped.date == "2026-12-31")
        #expect(mapped.venue == "Synthetic Club")
        #expect(mapped.place == "Synthetic Club · Synthetic City")
        #expect(mapped.lineup.count == 12)
        #expect(mapped.sources == ["musicBrainz"])
        #expect(mapped.url == "https://example.com/synthetic-event-1")
        #expect(mapped.reason == "Synthetic reason")
    }

    @Test("Scene search keeps the ids an agent needs for the next call (synthetic data)")
    func sceneSearchMapping() {
        var results = SceneSearchResults()
        results.artists = [
            SceneArtistCandidate(source: .residentAdvisor, externalID: "synthetic-slug", name: "Synthetic A", detail: nil, url: nil),
            SceneArtistCandidate(source: .discogs, externalID: "77", name: "Synthetic B", detail: "Synthetic detail", url: nil),
        ]
        results.labels = [SceneLabelRef(name: "Synthetic Label", discogsID: 5)]
        let mapped = DiggerToolbox.sceneSearchResult(results, query: "synthetic", limit: 10)
        #expect(mapped.artists.map(\.raSlug) == ["synthetic-slug", nil])
        #expect(mapped.artists.map(\.discogsId) == [nil, 77])
        #expect(mapped.labels.first?.discogsId == 5)
        #expect(mapped.labels.first?.url == "https://www.discogs.com/label/5")
    }

    @Test("Next nights without a plan answers empty and explains missing places")
    func nightsEmpty() {
        let result = DiggerToolbox.sceneNightsResult(DiggerNightsSnapshot(), places: [], limit: 20, note: nil)
        #expect(result.status == DiggerListStatus.empty)
        #expect(result.note?.contains("home place") == true)
        let loading = DiggerToolbox.sceneNightsResult(DiggerNightsSnapshot(isLoading: true, seedCount: 3), places: ["Synthetic City"], limit: 20, note: nil)
        #expect(loading.status == DiggerListStatus.loading)
        #expect(loading.note == nil)
    }

    @Test("Autonomy is on by default with the decided quotas: 30 likes, 15 wishlist adds, 10 follows, 3 playlists")
    func defaultsOn() {
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults, calendar: Self.calendar())
        #expect(autonomy.isEnabled)
        #expect(autonomy.mode == .withinLimits)
        #expect(autonomy.quota(.like) == 30)
        #expect(autonomy.quota(.wishlist) == 15)
        #expect(autonomy.quota(.follow) == 10)
        #expect(autonomy.quota(.playlist) == 3)
        #expect(DiggerAutonomy.Action.allCases.count == 4)
    }

    @Test("Ask first turns autonomy off, persists, and makes every write confirm")
    func askFirstMode() async {
        let clock = Clock()
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults, calendar: Self.calendar(), now: { clock.date })
        autonomy.mode = .askFirst
        #expect(!autonomy.isEnabled)
        #expect(autonomy.reserve(.playlist) == nil)
        let reloaded = DiggerAutonomy(defaults: self.scratch.defaults, calendar: Self.calendar(), now: { clock.date })
        #expect(reloaded.mode == .askFirst)
        let state = State()
        let toolbox = self.toolbox(state, autonomy: reloaded)
        _ = await self.call(toolbox, .likeCurrent)
        #expect(state.alerts == 1)
        reloaded.mode = .withinLimits
        #expect(reloaded.isEnabled)
    }

    @Test("A lowered quota stops autonomous writes after the limit, then Kaset asks")
    func loweredQuota() async {
        let state = State()
        let autonomy = self.autonomy()
        autonomy.setQuota(0, for: .follow)
        let toolbox = self.toolbox(state, autonomy: autonomy)
        _ = await self.call(toolbox, .bandcampFollow, ["url": "https://x.bandcamp.com"])
        #expect(state.alerts == 1)
        #expect(state.undo == nil)
        #expect(autonomy.used(.follow) == 0)
    }

    @Test("An autonomous like is logged with an Undo in the activity log that unlikes it once")
    func likeUndoInActivityLog() async throws {
        let state = State()
        let autonomy = self.autonomy()
        let toolbox = self.toolbox(state, autonomy: autonomy)
        toolbox.likeTarget = { _ in
            DiggerLikeTarget(
                key: "music:synthetic", title: "Synthetic Track", artist: nil, source: .music, writesAccount: true,
                isLiked: { state.liked },
                like: {
                    state.liked.toggle()
                    return nil
                }
            )
        }
        let envelope = await self.call(toolbox, .likeCurrent)
        #expect(try #require(envelope.result)["status"] == .string(DiggerLikeStatus.liked))
        #expect(state.liked)
        #expect(state.undoMessage?.contains("Synthetic Track") == true)
        let entry = try #require(toolbox.log.entries.last)
        #expect(toolbox.log.canUndo(entry.id))
        try await toolbox.log.undo(entry.id)
        #expect(!state.liked)
        #expect(toolbox.log.isUndone(entry.id))
        #expect(!toolbox.log.canUndo(entry.id))
        let toastUndo = try #require(state.undo)
        try await toastUndo()
        #expect(!state.liked)
    }

    @Test("The toast Undo marks the activity entry as undone")
    func toastUndoMarksLog() async throws {
        let state = State()
        let toolbox = self.toolbox(state, autonomy: self.autonomy())
        _ = await self.call(toolbox, .bandcampWishlistAdd, ["url": "https://x.bandcamp.com/album/y"])
        let entry = try #require(toolbox.log.entries.last)
        #expect(toolbox.log.canUndo(entry.id))
        let undo = try #require(state.undo)
        try await undo()
        #expect(state.removed == 1)
        #expect(toolbox.log.isUndone(entry.id))
        try await toolbox.log.undo(entry.id)
        #expect(state.removed == 1)
    }

    @Test("Confirmed writes and failed undos leave the log consistent")
    func confirmedWriteHasNoUndo() async throws {
        let state = State()
        let toolbox = self.toolbox(state, autonomy: self.autonomy(enabled: false))
        _ = await self.call(toolbox, .bandcampWishlistAdd, ["url": "https://x.bandcamp.com/album/y"])
        let entry = try #require(toolbox.log.entries.last)
        #expect(!toolbox.log.canUndo(entry.id))

        let log = DiggerActivityLog()
        let id = log.begin(tool: "like_current", arguments: [:], origin: .external(client: "codex"))
        var attempts = 0
        log.attachUndo(DiggerUndoAction(message: "synthetic") {
            attempts += 1
            if attempts == 1 {
                throw DiggerUndoError.trackChanged
            }
        }, to: id)
        await #expect(throws: DiggerUndoError.trackChanged) {
            try await log.undo(id)
        }
        #expect(log.canUndo(id))
        try await log.undo(id)
        #expect(log.isUndone(id))
        #expect(attempts == 2)
    }

    @Test("Undo of a like that stays liked fails and can be retried")
    func likeUndoFailureIsRetryable() async throws {
        let state = State()
        let toolbox = self.toolbox(state, autonomy: self.autonomy())
        var unlikeWorks = false
        toolbox.likeTarget = { _ in
            DiggerLikeTarget(
                key: "music:synthetic", title: "Synthetic Track", artist: nil, source: .music, writesAccount: true,
                isLiked: { state.liked },
                like: {
                    if !state.liked || unlikeWorks {
                        state.liked.toggle()
                    }
                    return nil
                }
            )
        }
        _ = await self.call(toolbox, .likeCurrent)
        let entry = try #require(toolbox.log.entries.last)
        await #expect(throws: DiggerUndoError.unlikeFailed) {
            try await toolbox.log.undo(entry.id)
        }
        #expect(state.liked)
        #expect(toolbox.log.canUndo(entry.id))
        unlikeWorks = true
        try await toolbox.log.undo(entry.id)
        #expect(!state.liked)
        #expect(toolbox.log.isUndone(entry.id))
    }

    @Test("Two Undo clicks share one run and a failure undoes neither")
    func concurrentUndoSharesResult() async {
        var runs = 0
        let action = DiggerUndoAction(message: "synthetic") {
            runs += 1
            await Task.yield()
            throw DiggerUndoError.unlikeFailed
        }
        async let first: Void = action.run()
        async let second: Void = action.run()
        var failures = 0
        do { try await first } catch { failures += 1 }
        do { try await second } catch { failures += 1 }
        #expect(runs == 1)
        #expect(failures == 2)
        #expect(!action.isDone)
    }
}
