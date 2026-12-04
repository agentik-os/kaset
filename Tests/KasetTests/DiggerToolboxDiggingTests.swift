import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("DIGGER digging tools", .serialized, .tags(.service))
@MainActor
struct DiggerToolboxDiggingTests {
    private let scratch: ScratchDefaults

    init() throws {
        self.scratch = try ScratchDefaults(prefix: "digger-autonomy")
    }

    private final class LikeState {
        var liked = false
        var asked = 0
        var likes = 0
        var answer = true
        var key = "music:abc"
        var playing = true
    }

    private static let allowAll = DiggingMemorySettings.AgentAccess(canRead: true, canReadNotes: false, canSuggest: true)

    private func makeToolbox(access: DiggingMemorySettings.AgentAccess = Self.allowAll) -> (DiggerToolbox, DiggingMemoryStore) {
        let store = DiggingMemoryStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("digger-digging-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("digging-memory.json"),
            persists: false
        )
        let toolbox = DiggerToolbox(log: DiggerActivityLog())
        toolbox.memoryStore = store
        toolbox.memoryAccess = { access }
        let autonomy = DiggerAutonomy(defaults: self.scratch.defaults)
        autonomy.isEnabled = false
        toolbox.autonomy = autonomy
        toolbox.fetchBandcampAlbum = { _ in
            Issue.record("No Bandcamp request expected")
            throw CancellationError()
        }
        toolbox.confirmLike = { _, _ in
            Issue.record("The like alert must not be shown")
            return false
        }
        toolbox.likeTarget = { _ in nil }
        toolbox.choresOnOllama = { false }
        toolbox.choreModel = {
            Issue.record("Ollama must not be asked")
            return nil
        }
        toolbox.runChore = { _ in
            Issue.record("Ollama must not run")
            return ""
        }
        return (toolbox, store)
    }

    private func call(_ toolbox: DiggerToolbox, _ tool: DiggerTool, _ arguments: DiggerJSON) async -> DiggerToolEnvelope {
        await toolbox.execute(tool: tool.rawValue, arguments: arguments, origin: .external(client: "codex"))
    }

    private func seed(_ store: DiggingMemoryStore, why: String = "") -> UUID? {
        let candidate = DigCaptureCandidate(
            subject: DigSubject(kind: .track, title: "Mango Drive", artist: "Rhythm & Sound", ids: DigIdentifiers(ytmVideoId: "abc123")),
            source: .youtubeMusic,
            pageURL: URL(string: "https://music.youtube.com/watch?v=abc123")
        )
        guard case let .created(id) = store.capture(candidate, via: .manual) else { return nil }
        store.update(id) { find in
            find.why = why
            find.tags = ["dub"]
        }
        return id
    }

    @Test("memory_search returns finds and crates without the private notes")
    func memorySearchHidesNotes() async throws {
        let (toolbox, store) = self.makeToolbox()
        _ = try #require(self.seed(store, why: "secret warm-up weapon"))
        store.createCrate(name: "Sunday dub")
        let envelope = await self.call(toolbox, .memorySearch, ["query": "dub"])
        #expect(envelope.ok)
        let results = try #require(envelope.result).decode(DiggerMemoryResults.self)
        #expect(results.notesIncluded == false)
        #expect(results.finds.map(\.title) == ["Mango Drive"])
        #expect(results.finds.first?.why == nil)
        #expect(results.finds.first?.ytmVideoId == "abc123")
        #expect(results.crates.map(\.name) == ["Sunday dub"])
        #expect(!envelope.jsonString.contains("secret"))
    }

    @Test("memory_search includes notes only when the user allows it, and fails when reading is off")
    func memoryAccessSwitches() async throws {
        let (shared, sharedStore) = self.makeToolbox(access: .init(canRead: true, canReadNotes: true, canSuggest: true))
        _ = try #require(self.seed(sharedStore, why: "secret warm-up weapon"))
        let open = await self.call(shared, .memorySearch, ["query": "weapon"])
        #expect(try #require(open.result).decode(DiggerMemoryResults.self).finds.first?.why == "secret warm-up weapon")

        let (closed, closedStore) = self.makeToolbox(access: .init(canRead: false, canReadNotes: true, canSuggest: true))
        _ = self.seed(closedStore)
        let denied = await self.call(closed, .memorySearch, [:])
        #expect(denied.error?.code == DiggerToolError.Code.memoryDisabled)
        let chores = await self.call(closed, .dataChores, ["chore": "summary"])
        #expect(chores.error?.code == DiggerToolError.Code.memoryDisabled)
    }

    @Test("memory_save adds a DIGGER find once, then notes it")
    func memorySave() async throws {
        let (toolbox, store) = self.makeToolbox()
        let arguments: DiggerJSON = ["video_id": "xyz_9", "title": "Bass Drop", "artist": "Shed", "reason": "Peak-time weapon", "source": "music_search dub techno"]
        let first = await self.call(toolbox, .memorySave, arguments)
        #expect(first.ok)
        let write = try #require(first.result).decode(DiggerMemoryWrite.self)
        #expect(write.status == DiggerMemoryWrite.Status.added)
        let id = try #require(write.findID.flatMap(UUID.init(uuidString:)))
        let find = try #require(store.find(id: id))
        #expect(find.origin.kind == .digger)
        #expect(find.origin.engine == "codex")
        #expect(find.liked == false)
        #expect(find.why.isEmpty)

        let again = await self.call(toolbox, .memorySave, arguments)
        #expect(try #require(again.result).decode(DiggerMemoryWrite.self).status == DiggerMemoryWrite.Status.alreadyInMemory)

        let note = await self.call(toolbox, .memorySave, ["find_id": .string(id.uuidString), "reason": "Works after Basic Channel", "source": "memory"])
        #expect(try #require(note.result).decode(DiggerMemoryWrite.self).status == DiggerMemoryWrite.Status.noteAdded)
        #expect(store.find(id: id)?.diggerNotes.map(\.text).contains("Works after Basic Channel") == true)
        #expect(store.finds.count == 1)
    }

    @Test("memory_save needs a title for video ids and respects the suggestion switch")
    func memorySaveRules() async {
        let (toolbox, _) = self.makeToolbox()
        let untitled = await self.call(toolbox, .memorySave, ["video_id": "xyz", "reason": "r", "source": "s"])
        #expect(untitled.error?.code == DiggerToolError.Code.missingArgument)

        let (blocked, store) = self.makeToolbox(access: .init(canRead: true, canReadNotes: false, canSuggest: false))
        let denied = await self.call(blocked, .memorySave, ["video_id": "xyz", "title": "T", "reason": "r", "source": "s"])
        #expect(denied.error?.code == DiggerToolError.Code.suggestionsDisabled)
        #expect(store.finds.isEmpty)
    }

    @Test("crate_suggest adds pending suggestions to a new crate")
    func crateSuggest() async throws {
        let (toolbox, store) = self.makeToolbox()
        let id = try #require(self.seed(store))
        let envelope = await self.call(toolbox, .crateSuggest, [
            "new_crate_name": "Sunday dub",
            "find_ids": [.string(id.uuidString)],
            "reason": "Slow and deep",
            "source": "memory_search dub",
        ])
        #expect(envelope.ok)
        let write = try #require(envelope.result).decode(DiggerMemoryWrite.self)
        #expect(write.status == DiggerMemoryWrite.Status.suggested)
        let crate = try #require(write.crateID.flatMap(UUID.init(uuidString:)).flatMap(store.crate(id:)))
        #expect(crate.pendingSuggestions.count == 1)
        #expect(crate.acceptedEntries.isEmpty)

        let missing = await self.call(toolbox, .crateSuggest, [
            "crate_id": .string(UUID().uuidString),
            "find_ids": [.string(id.uuidString)],
            "reason": "r",
            "source": "s",
        ])
        #expect(missing.error?.code == DiggerToolError.Code.notFound)
    }

    private func likeTarget(_ state: LikeState, writesAccount: Bool = true) -> DiggerLikeTarget? {
        guard state.playing else { return nil }
        return DiggerLikeTarget(
            key: state.key,
            title: "Mango Drive",
            artist: "Rhythm & Sound",
            source: .music,
            writesAccount: writesAccount,
            isLiked: { state.liked },
            like: {
                state.likes += 1
                state.liked = true
                return nil
            }
        )
    }

    @Test("like_current asks first and likes once")
    func likeConfirmed() async throws {
        let (toolbox, _) = self.makeToolbox()
        let state = LikeState()
        toolbox.likeTarget = { _ in self.likeTarget(state) }
        toolbox.confirmLike = { target, origin in
            state.asked += 1
            #expect(target.title == "Mango Drive")
            #expect(origin == .external(client: "codex"))
            return state.answer
        }
        let envelope = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(envelope.result)["status"] == .string(DiggerLikeStatus.liked))
        #expect(state.asked == 1)
        #expect(state.likes == 1)

        let again = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(again.result)["status"] == .string(DiggerLikeStatus.alreadyLiked))
        #expect(state.asked == 1)
        #expect(state.likes == 1)
    }

    @Test("like_current does nothing when declined, when the track changes or when nothing plays")
    func likeRefused() async throws {
        let (toolbox, _) = self.makeToolbox()
        let state = LikeState()
        state.answer = false
        toolbox.likeTarget = { _ in self.likeTarget(state) }
        toolbox.confirmLike = { _, _ in
            state.asked += 1
            return state.answer
        }
        let declined = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(declined.result)["status"] == .string(DiggerLikeStatus.declined))
        #expect(state.likes == 0)

        state.answer = true
        toolbox.confirmLike = { _, _ in
            state.key = "music:other"
            return true
        }
        let changed = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(changed.result)["status"] == .string(DiggerLikeStatus.declined))
        #expect(state.likes == 0)

        state.playing = false
        let nothing = await self.call(toolbox, .likeCurrent, [:])
        #expect(nothing.error?.code == DiggerToolError.Code.nothingPlaying)
    }

    @Test("like_current reports a memory-only like when no account is signed in")
    func likeMemoryOnly() async throws {
        let (toolbox, _) = self.makeToolbox()
        let state = LikeState()
        toolbox.likeTarget = { _ in self.likeTarget(state, writesAccount: false) }
        toolbox.confirmLike = { _, _ in true }
        let envelope = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(envelope.result)["status"] == .string(DiggerLikeStatus.savedToMemory))
    }

    @Test("data_chores runs built-in rules when Ollama is off")
    func choresBuiltin() async throws {
        let (toolbox, store) = self.makeToolbox()
        _ = self.seed(store)
        let envelope = await self.call(toolbox, .dataChores, ["chore": "tags"])
        let result = try #require(envelope.result).decode(DiggerChoreResult.self)
        #expect(result.engine == DiggerChores.builtinEngine)
        #expect(result.tags?.first?.tag == "dub")
    }

    @Test("data_chores uses the local model and falls back when it is missing or wrong")
    func choresOllama() async throws {
        let (toolbox, store) = self.makeToolbox()
        let id = try #require(self.seed(store))
        toolbox.choresOnOllama = { true }
        toolbox.choreModel = { "qwen3.8:27b" }
        var requests: [OllamaChatRequest] = []
        toolbox.runChore = { request in
            requests.append(request)
            return #"{"ranked":[{"ref":"\#(id.uuidString)","reason":"Deep and slow."}]}"#
        }
        let rankedEnvelope = await self.call(toolbox, .dataChores, ["chore": "rank", "goal": "sunday"])
        let ranked = try #require(rankedEnvelope.result).decode(DiggerChoreResult.self)
        #expect(ranked.engine == "ollama:qwen3.8:27b")
        #expect(ranked.ranked?.first?.reason == "Deep and slow.")
        #expect(requests.first?.format == "json")
        #expect(requests.first?.tools.isEmpty == true)

        toolbox.runChore = { _ in "nonsense" }
        let fallbackEnvelope = await self.call(toolbox, .dataChores, ["chore": "rank"])
        let fallback = try #require(fallbackEnvelope.result).decode(DiggerChoreResult.self)
        #expect(fallback.engine == DiggerChores.builtinEngine)
        #expect(fallback.note?.isEmpty == false)

        toolbox.choreModel = { nil }
        let offlineEnvelope = await self.call(toolbox, .dataChores, ["chore": "summary"])
        let offline = try #require(offlineEnvelope.result).decode(DiggerChoreResult.self)
        #expect(offline.engine == DiggerChores.builtinEngine)
        let forced = await self.call(toolbox, .dataChores, ["chore": "summary", "engine": "ollama"])
        #expect(forced.error?.code == DiggerToolError.Code.notConfigured)
    }

    @Test("The like alert names what the like does")
    func likeMessages() {
        let state = LikeState()
        let music = DiggerLikeTarget(key: "k", title: "T", artist: "A", source: .music, writesAccount: true, isLiked: { state.liked }, like: { nil })
        #expect(DiggerConfirmation.likeMessage(music).contains("YouTube Music"))
        let bandcamp = DiggerLikeTarget(key: "k", title: "T", artist: nil, source: .bandcamp, writesAccount: true, isLiked: { false }, like: { nil })
        #expect(DiggerConfirmation.likeMessage(bandcamp).contains("Bandcamp wishlist"))
        #expect(DiggerConfirmation.likeMessage(bandcamp).contains("never buys"))
        let local = DiggerLikeTarget(key: "k", title: "T", artist: "A", source: .video, writesAccount: false, isLiked: { false }, like: { nil })
        #expect(DiggerConfirmation.likeMessage(local).contains("Finds"))
    }

    @Test("Origins name the engine for DIGGER finds")
    func originEngineNames() {
        #expect(DiggerOrigin.panel(.codex).engineName == "codex")
        #expect(DiggerOrigin.panel(.ollama).engineName == "ollama")
        #expect(DiggerOrigin.external(client: "codex").engineName == "codex")
        #expect(DiggerOrigin.external(client: "codex").badgeText == "DIGGER via OpenAI")
        #expect(DiggerOrigin.external(client: "script").engineName == nil)
        #expect(DiggerEngineKind.allCases == [.grok, .claude, .codex, .ollama])
    }

    private static func trackPage() throws -> BandcampAlbum {
        let tralbum: [String: Any] = [
            "artist": "Rhythm & Sound", "id": 77, "item_type": "track",
            "current": ["title": "Mango Drive (Dub)", "id": 77, "type": "track", "band_id": 5],
            "trackinfo": [["title": "Mango Drive (Dub)", "track_id": 77, "duration": 412.5]],
        ]
        let json = try (String(bytes: JSONSerialization.data(withJSONObject: tralbum), encoding: .utf8) ?? "")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let html = #"<span class="fromAlbum">Showcase</span><div data-tralbum=""# + json + #""></div>"#
        let url = try #require(URL(string: "https://rhythmandsound.bandcamp.com/track/mango-drive-dub"))
        return try #require(BandcampParser.album(fromHTML: html, url: url))
    }

    @Test("A Bandcamp track page becomes a track find, not the release")
    func bandcampTrackPageCandidate() throws {
        let album = try Self.trackPage()
        #expect(album.title == "Showcase")
        let candidate = DiggerToolbox.bandcampPageCandidate(album)
        #expect(candidate.subject.kind == .track)
        #expect(candidate.subject.title == "Mango Drive")
        #expect(candidate.subject.version == "Dub")
        #expect(candidate.subject.release == "Showcase")
        #expect(candidate.subject.ids.bandcampTrackURL == album.url)
        #expect(candidate.subject.ids.bandcampTralbumKey == "t77")
        #expect(candidate.pageURL == album.url)
        let player = try DigCaptureCandidateFactory.bandcampTrack(#require(album.tracks.first))
        #expect(DigIdentity.keys(for: candidate.subject) == DigIdentity.keys(for: player.subject))

        let releaseURL = try #require(URL(string: "https://rhythmandsound.bandcamp.com/album/showcase"))
        let release = BandcampAlbum(
            title: "Showcase", artist: "Rhythm & Sound", url: releaseURL, artURL: nil, releaseDate: nil, about: nil,
            tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        #expect(DiggerToolbox.bandcampPageCandidate(release).subject.kind == .release)
    }

    @Test("memory_save with a Bandcamp track URL saves the track")
    func memorySaveBandcampTrack() async throws {
        let (toolbox, store) = self.makeToolbox()
        let album = try Self.trackPage()
        toolbox.fetchBandcampAlbum = { _ in album }
        let envelope = await self.call(toolbox, .memorySave, [
            "url": .string(album.url.absoluteString),
            "reason": "Deep roller",
            "source": "influence_list",
        ])
        let write = try #require(envelope.result).decode(DiggerMemoryWrite.self)
        #expect(write.status == DiggerMemoryWrite.Status.added)
        #expect(write.title == "Mango Drive")
        let find = try #require(write.findID.flatMap(UUID.init(uuidString:)).flatMap(store.find(id:)))
        #expect(find.subject.kind == .track)
        #expect(find.subject.ids.bandcampTrackURL == album.url)
    }

    @Test("The list wait has one deadline, even when the load keeps going after the model looks done")
    func waitBrieflyDeadline() async {
        let start = ContinuousClock.now
        await DiggerToolbox.waitBriefly(for: .milliseconds(400)) {
            try? await Task.sleep(for: .seconds(30))
        } until: {
            true
        }
        #expect(ContinuousClock.now - start < .seconds(5))

        let quick = ContinuousClock.now
        await DiggerToolbox.waitBriefly(for: .seconds(30)) {} until: {
            true
        }
        #expect(ContinuousClock.now - quick < .seconds(5))
    }

    @Test("Agent refreshes are skipped while loading or when the list is fresh")
    func refreshCooldown() {
        let now = Date()
        #expect(DiggerToolbox.refreshSkipNote(loading: true, updatedAt: nil, now: now) != nil)
        #expect(DiggerToolbox.refreshSkipNote(loading: false, updatedAt: now.addingTimeInterval(-60), now: now) != nil)
        #expect(DiggerToolbox.refreshSkipNote(loading: false, updatedAt: now.addingTimeInterval(-3600), now: now) == nil)
        #expect(DiggerToolbox.refreshSkipNote(loading: false, updatedAt: nil, now: now) == nil)
    }

    @Test("like_current reports owned releases as Finds only, and a like in flight as pending")
    func likeOwnedAndPending() async throws {
        let (toolbox, _) = self.makeToolbox()
        let state = LikeState()
        toolbox.confirmLike = { _, _ in true }
        toolbox.likeTarget = { _ in
            DiggerLikeTarget(
                key: state.key, title: "Mango Drive", artist: nil, source: .bandcamp, writesAccount: true,
                isLiked: { state.liked },
                like: {
                    state.liked = true
                    return nil
                },
                wroteAccount: { false }
            )
        }
        let owned = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(owned.result)["status"] == .string(DiggerLikeStatus.savedToMemory))

        state.liked = false
        toolbox.likeTarget = { _ in
            DiggerLikeTarget(
                key: state.key, title: "Mango Drive", artist: nil, source: .bandcamp, writesAccount: true,
                isLiked: { false },
                like: { nil },
                isPending: { true }
            )
        }
        let pending = await self.call(toolbox, .likeCurrent, [:])
        #expect(try #require(pending.result)["status"] == .string(DiggerLikeStatus.pending))
    }

    @Test("Influence candidates map to plain reasons without repeats")
    func influenceCandidateMapping() throws {
        let seedURL = try #require(URL(string: "https://a.bandcamp.com/album/seed"))
        let labelURL = try #require(URL(string: "https://label.bandcamp.com"))
        let seed = BandcampInfluenceSeed(key: "a1", title: "Seed LP", url: seedURL, kind: .purchase)
        let candidate = BandcampInfluenceCandidate(
            bandID: 9,
            name: "Deep Label",
            url: labelURL,
            isLabel: true,
            location: "Berlin",
            evidence: [
                .recommendedOn(seed: seed, supporterCount: 12),
                .recommendedOn(seed: seed, supporterCount: 12),
                .onRoster(labelName: "Deep Label", labelURL: labelURL),
                .releasesFollowedArtists(artistNames: ["Shed", "Pole"]),
            ],
            score: 1.23456
        )
        let mapped = DiggerToolbox.influenceCandidate(candidate)
        #expect(mapped.kind == .label)
        #expect(mapped.url == labelURL.absoluteString)
        #expect(mapped.reasons == [
            "Recommended on Seed LP, supported by 12 fans",
            "On the roster of Deep Label",
            "Releases artists you follow: Shed, Pole",
        ])
        #expect(mapped.score == 1.23)
    }

    @Test("Tool cards turn status codes into words")
    func cardStatusText() {
        #expect(DiggerDiggingCardContent.memoryWriteText(DiggerMemoryWrite.Status.noteAdded) != DiggerMemoryWrite.Status.noteAdded)
        #expect(DiggerDiggingCardContent.actionStatusText(DiggerLikeStatus.savedToMemory) != nil)
        #expect(DiggerDiggingCardContent.actionStatusText(DiggerLikeStatus.pending) != nil)
        #expect(DiggerDiggingCardContent.actionStatusText("playing") == nil)
        for status in [DiggerListStatus.loading, DiggerListStatus.notSignedIn, DiggerListStatus.empty] {
            #expect(DiggerDiggingCardContent.listStatusText(status) != nil)
        }
        #expect(DiggerDiggingCardContent.listStatusText(DiggerListStatus.ready) == nil)
    }
}

@Suite("Codex DIGGER engine sessions", .serialized, .tags(.service))
@MainActor
struct CodexDiggerEngineTests {
    private final class Recorder {
        var chats: [DiggerHelperChat] = []
        var replies: [[DiggerHelperEvent]] = []
    }

    private func makeEngine(_ recorder: Recorder, model: String = "") -> CodexDiggerEngine {
        CodexDiggerEngine(
            startChat: { chat in
                recorder.chats.append(chat)
                let events = recorder.replies.isEmpty ? [] : recorder.replies.removeFirst()
                return AsyncThrowingStream { continuation in
                    for event in events {
                        continuation.yield(event)
                    }
                    continuation.finish()
                }
            },
            cancelChat: { _ in },
            model: { model }
        )
    }

    private func drain(_ engine: CodexDiggerEngine, _ text: String) async throws -> [DiggerEngineEvent] {
        var events: [DiggerEngineEvent] = []
        for try await event in engine.send(text, context: "ctx") {
            events.append(event)
        }
        return events
    }

    @Test("The first turn starts a Codex chat and later turns resume its thread")
    func resumesThread() async throws {
        let recorder = Recorder()
        let thread = "01a23d97-cc13-7072-b2c1-dbf961f825a0"
        recorder.replies = [
            [.session(thread), .started, .text("Hi"), .done(isError: false, result: nil)],
            [.text("More"), .done(isError: false, result: nil)],
        ]
        let engine = self.makeEngine(recorder, model: " gpt-6 ")
        #expect(try await self.drain(engine, "dig") == [.text("Hi")])
        #expect(try await self.drain(engine, "more") == [.text("More")])
        #expect(recorder.chats.map(\.engine) == [.codex, .codex])
        #expect(recorder.chats.map(\.resume) == [false, true])
        #expect(recorder.chats.last?.sessionID == thread)
        #expect(recorder.chats.first?.codexModel == "gpt-6")
        #expect(recorder.chats.first?.context == "ctx")
    }

    @Test("New chat forgets the thread, and errors and blocked commands are shown")
    func resetAndErrors() async throws {
        let recorder = Recorder()
        recorder.replies = [
            [.session("01a23d97-cc13-7072-b2c1-dbf961f825a0"), .permissionDenied(toolUseID: "i", command: "ls /"), .error(code: "codex_failed", message: "Stopped it")],
            [.error(code: DiggerHelperErrorCode.codexNotSubscription, message: "x")],
        ]
        let engine = self.makeEngine(recorder)
        let first = try await self.drain(engine, "dig")
        #expect(first.count == 2)
        #expect(first.last == .error("Stopped it"))
        engine.reset()
        #expect(engine.threadID == nil)
        _ = try await self.drain(engine, "again")
        #expect(recorder.chats.last?.resume == false)
        #expect(recorder.chats.last?.codexModel == nil)
    }
}
