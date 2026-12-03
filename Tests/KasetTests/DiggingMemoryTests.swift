import Foundation
import Synchronization
import Testing
@testable import Kaset

private func tempFileURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("digging-tests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("digging-memory.json")
}

private let base = Date(timeIntervalSince1970: 1_780_000_000)

private func trackCandidate(
    videoId: String = "abc123",
    title: String = "Mango Drive",
    artist: String = "Rhythm & Sound",
    source: DigSource = .youtubeMusic
) -> DigCaptureCandidate {
    DigCaptureCandidate(
        subject: DigSubject(kind: .track, title: title, artist: artist, ids: DigIdentifiers(ytmVideoId: videoId)),
        source: source,
        pageURL: URL(string: "https://music.youtube.com/watch?v=\(videoId)")
    )
}

@Suite("Digging memory models")
struct DiggingMemoryModelsTests {
    @Test("A file round-trips through JSON")
    func roundTrip() throws {
        var find = DigFind(createdAt: base, subject: DigSubject(kind: .track, title: "Track", artist: "Artist", version: "Dub"))
        find.uses = [.peak, .closing]
        find.purchase.maxPrice = DigMoney(amount: Decimal(string: "12.50") ?? 0, currency: "eur")
        find.sightings = [DigSighting(at: base, source: .bandcamp, positionSeconds: 61, via: .like)]
        let crate = DigCrate(name: "Warm-up", entries: [DigCrateEntry(findID: find.id, role: .opening)], createdAt: base)
        let file = DiggingMemoryFile(finds: [find], crates: [crate])
        let data = try DiggingMemoryStore.encoder().encode(file)
        let decoded = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: data)
        #expect(decoded == file)
        #expect(decoded.finds.first?.purchase.maxPrice?.currency == "EUR")
    }

    @Test("Missing fields fall back to defaults")
    func missingFields() throws {
        let id = UUID()
        let json = #"{"finds":[{"id":"\#(id.uuidString)","subject":{"title":"Only a title"}}]}"#
        let file = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: Data(json.utf8))
        let find = try #require(file.finds.first)
        #expect(file.schemaVersion == DiggingMemoryFile.currentSchemaVersion)
        #expect(find.id == id)
        #expect(find.subject.kind == .track)
        #expect(find.verdict == .toRelisten)
        #expect(find.acquisition == .none)
        #expect(!find.liked)
        #expect(find.uses.isEmpty)
        #expect(file.crates.isEmpty)
    }

    @Test("Unknown enum values become the fallback")
    func unknownEnums() throws {
        let json = #"""
        {"finds":[{"id":"\#(UUID().uuidString)","verdict":"loved","acquisition":"borrowed","uses":["peak","afterparty"],
        "subject":{"kind":"podcast","title":"X"},"sightings":[{"source":"soundcloud","via":"telepathy"}]}]}
        """#
        let file = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: Data(json.utf8))
        let find = try #require(file.finds.first)
        #expect(find.verdict == .toRelisten)
        #expect(find.acquisition == .none)
        #expect(find.uses == [.peak])
        #expect(find.subject.kind == .track)
        #expect(find.sightings.first?.source == .other)
        #expect(find.sightings.first?.via == .manual)
    }

    @Test("Only allowed artwork hosts are stored")
    func artworkHosts() {
        #expect(DigSubject.storableArtwork(URL(string: "https://f4.bcbits.com/img/a1_10.jpg")) != nil)
        #expect(DigSubject.storableArtwork(URL(string: "https://i.ytimg.com/vi/x/hq.jpg")) != nil)
        #expect(DigSubject.storableArtwork(URL(string: "https://i.discogs.com/signed.jpg")) == nil)
        #expect(DigSubject.storableArtwork(URL(string: "http://f4.bcbits.com/a.jpg")) == nil)
    }

    @Test("A future schema loads read-only and is never overwritten")
    @MainActor
    func futureSchemaReadOnly() throws {
        let url = tempFileURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let json = #"{"schemaVersion":99,"finds":[],"crates":[]}"#
        try Data(json.utf8).write(to: url)
        let store = DiggingMemoryStore(fileURL: url, persists: true, debounce: .milliseconds(1))
        #expect(store.isReadOnly)
        #expect(store.capture(trackCandidate(), via: .manual) == nil)
        store.flush()
        #expect(try String(contentsOf: url, encoding: .utf8) == json)
    }
}

@Suite("Digging memory store", .serialized)
@MainActor
struct DiggingMemoryStoreTests {
    private func makeStore() -> DiggingMemoryStore {
        DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
    }

    @Test("Capture creates a find with its first sighting")
    func captureCreates() throws {
        let store = self.makeStore()
        let result = try #require(store.capture(trackCandidate(), via: .playerBar, at: base))
        #expect(result.isNew)
        let find = try #require(store.find(id: result.findID))
        #expect(find.sightings.count == 1)
        #expect(find.sightings.first?.via == .playerBar)
        #expect(find.verdict == .toRelisten)
        #expect(store.inboxCount == 1)
    }

    @Test("A second capture of the same video adds a sighting")
    func heardAgain() throws {
        let store = self.makeStore()
        let first = try #require(store.capture(trackCandidate(), via: .playerBar, at: base))
        var other = trackCandidate()
        other.pageURL = URL(string: "https://music.youtube.com/playlist?list=PL1")
        let second = try #require(store.capture(other, via: .contextMenu, at: base.addingTimeInterval(30)))
        #expect(second == .heardAgain(first.findID))
        #expect(store.finds.count == 1)
        #expect(store.find(id: first.findID)?.sightings.count == 2)
    }

    @Test("The same page within ten minutes is ignored")
    func samePageCooldown() throws {
        let store = self.makeStore()
        let first = try #require(store.capture(trackCandidate(), via: .playerBar, at: base))
        let again = store.capture(trackCandidate(), via: .playerBar, at: base.addingTimeInterval(120))
        #expect(again == .unchanged(first.findID))
        let later = store.capture(trackCandidate(), via: .playerBar, at: base.addingTimeInterval(700))
        #expect(later == .heardAgain(first.findID))
    }

    @Test("Text identity matches the same track across sources")
    func crossSourceText() throws {
        let store = self.makeStore()
        let first = try #require(store.capture(trackCandidate(title: "Mango Drive", artist: "Rhythm & Sound"), via: .like, at: base))
        let youtube = DigCaptureCandidate(
            subject: DigSubject(kind: .track, title: "Mango  Drive", artist: "rhythm & sound", ids: DigIdentifiers(youtubeVideoId: "zzz")),
            source: .youtube
        )
        let second = try #require(store.capture(youtube, via: .like, at: base.addingTimeInterval(5)))
        #expect(second.findID == first.findID)
    }

    @Test("Mix moments dedupe within thirty seconds only")
    func mixMoments() throws {
        let store = self.makeStore()
        let video = YouTubeVideo(videoId: "mix1", title: "Boiler Room Berlin", channelName: "Boiler Room")
        let first = DigCaptureCandidateFactory.youtubeVideo(video, position: 1200, duration: 3600)
        let near = DigCaptureCandidateFactory.youtubeVideo(video, position: 1210, duration: 3600)
        let far = DigCaptureCandidateFactory.youtubeVideo(video, position: 1500, duration: 3600)
        let a = try #require(store.capture(first, via: .playerBar, at: base))
        let b = try #require(store.capture(near, via: .playerBar, at: base.addingTimeInterval(10)))
        let c = try #require(store.capture(far, via: .playerBar, at: base.addingTimeInterval(20)))
        #expect(b == .unchanged(a.findID))
        #expect(c.isNew)
        #expect(store.finds.count == 2)
    }

    @Test("Liked and acquisition stay independent")
    func independentAxes() throws {
        let store = self.makeStore()
        let id = try #require(store.capture(trackCandidate(), via: .like)).findID
        store.update(id) { $0.liked = true }
        #expect(store.find(id: id)?.acquisition == DigAcquisition.none)
        store.update(id) { $0.acquisition = .wanted }
        store.update(id) { $0.liked = false }
        #expect(store.find(id: id)?.acquisition == .wanted)
        #expect(store.find(id: id)?.liked == false)
    }

    @Test("Deleting finds removes their crate entries")
    func deleteRemovesEntries() throws {
        let store = self.makeStore()
        let a = try #require(store.capture(trackCandidate(videoId: "a", title: "A"), via: .manual)).findID
        let b = try #require(store.capture(trackCandidate(videoId: "b", title: "B"), via: .manual)).findID
        let crate = try #require(store.createCrate(name: "Peak"))
        store.add(findIDs: [a, b], toCrate: crate)
        store.deleteFinds([a])
        #expect(store.crate(id: crate)?.entries.map(\.findID) == [b])
        #expect(store.find(id: a) == nil)
    }

    @Test("Crate add, move and remove with reinsert")
    func crateOperations() throws {
        let store = self.makeStore()
        let ids = try ["a", "b", "c"].map { try #require(store.capture(trackCandidate(videoId: $0, title: $0), via: .manual)).findID }
        let crate = try #require(store.createCrate(name: "Set"))
        store.add(findIDs: ids, toCrate: crate)
        store.add(findIDs: [ids[0]], toCrate: crate)
        #expect(store.crate(id: crate)?.entries.count == 3)
        store.moveEntries(in: crate, from: IndexSet(integer: 2), to: 0)
        #expect(store.crate(id: crate)?.entries.map(\.findID) == [ids[2], ids[0], ids[1]])
        let entryID = try #require(store.crate(id: crate)?.entries[1].id)
        let removed = try #require(store.removeEntry(entryID, from: crate))
        #expect(store.crate(id: crate)?.entries.count == 2)
        store.reinsertEntry(removed.entry, at: removed.index, in: crate)
        #expect(store.crate(id: crate)?.entries.map(\.findID) == [ids[2], ids[0], ids[1]])
    }

    @Test("Suggestions can be accepted or dismissed")
    func suggestions() throws {
        let store = self.makeStore()
        let a = try #require(store.capture(trackCandidate(videoId: "a", title: "A"), via: .manual)).findID
        let b = try #require(store.capture(trackCandidate(videoId: "b", title: "B"), via: .manual)).findID
        let crate = try #require(store.createCrate(name: "Set"))
        let suggestion = DigSuggestion(reason: "Same label", source: "Bandcamp", at: base)
        store.add(findIDs: [a, b], toCrate: crate, suggestion: suggestion)
        #expect(store.crate(id: crate)?.pendingSuggestions.count == 2)
        let entries = try #require(store.crate(id: crate)?.entries)
        store.acceptSuggestion(entries[0].id, in: crate)
        store.dismissSuggestion(entries[1].id, in: crate)
        #expect(store.crate(id: crate)?.acceptedEntries.map(\.findID) == [a])
        #expect(store.crate(id: crate)?.pendingSuggestions.isEmpty == true)
    }

    @Test("Restore undoes a capture")
    func restoreUndoesCapture() throws {
        let store = self.makeStore()
        let result = try #require(store.capture(trackCandidate(), via: .like))
        store.restore(result.findID, to: nil)
        #expect(store.finds.isEmpty)
        let again = try #require(store.capture(trackCandidate(), via: .like))
        let snapshot = store.find(id: again.findID)
        var other = trackCandidate()
        other.pageURL = URL(string: "https://music.youtube.com/other")
        _ = store.capture(other, via: .like)
        store.restore(again.findID, to: snapshot)
        #expect(store.find(id: again.findID)?.sightings.count == 1)
    }

    @Test("Debounced writes and flush persist the file")
    func persistence() async throws {
        let url = tempFileURL()
        let store = DiggingMemoryStore(fileURL: url, persists: true, debounce: .milliseconds(20))
        store.capture(trackCandidate(), via: .manual, at: base)
        try await Task.sleep(for: .milliseconds(400))
        #expect(FileManager.default.fileExists(atPath: url.path))
        store.capture(trackCandidate(videoId: "x2", title: "Second"), via: .manual, at: base)
        store.flush()
        let reloaded = DiggingMemoryStore(fileURL: url, persists: true)
        #expect(reloaded.finds.count == 2)
        #expect(FileManager.default.fileExists(atPath: reloaded.backupURL.path))
    }

    @Test("A corrupt file is set aside and its bytes kept")
    func corruptFile() throws {
        let url = tempFileURL()
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bytes = Data("{ not json".utf8)
        try bytes.write(to: url)
        let store = DiggingMemoryStore(fileURL: url, persists: true)
        #expect(store.loadError != nil)
        #expect(store.finds.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let corrupt = try #require(contents.first { $0.hasPrefix("digging-memory.corrupt-") })
        #expect(try Data(contentsOf: directory.appendingPathComponent(corrupt)) == bytes)
    }

    @Test("Import merges by newest update and never deletes")
    func importMerge() throws {
        let store = self.makeStore()
        let keep = try #require(store.capture(trackCandidate(videoId: "keep", title: "Keep"), via: .manual, at: base)).findID
        let shared = try #require(store.capture(trackCandidate(videoId: "shared", title: "Shared"), via: .manual, at: base)).findID
        store.update(shared, at: base.addingTimeInterval(100)) { $0.why = "local" }

        var incomingShared = try #require(store.find(id: shared))
        incomingShared.why = "older remote"
        incomingShared.updatedAt = base.addingTimeInterval(50)
        let newFind = DigFind(createdAt: base, subject: DigSubject(kind: .track, title: "New", artist: "Someone"))
        let file = DiggingMemoryFile(finds: [incomingShared, newFind], crates: [])
        let preview = try store.importPreview(try DiggingMemoryStore.encoder().encode(file))
        #expect(preview.newFinds == 1)
        #expect(preview.updatedFinds == 0)
        #expect(preview.unchangedFinds == 1)
        try store.applyImport(preview)
        #expect(store.find(id: shared)?.why == "local")
        #expect(store.find(id: keep) != nil)
        #expect(store.find(id: newFind.id) != nil)

        incomingShared.why = "newer remote"
        incomingShared.updatedAt = base.addingTimeInterval(500)
        let newer = try store.importPreview(try DiggingMemoryStore.encoder().encode(DiggingMemoryFile(finds: [incomingShared])))
        #expect(newer.updatedFinds == 1)
        try store.applyImport(newer)
        #expect(store.find(id: shared)?.why == "newer remote")
        #expect(store.finds.count == 3)
    }

    @Test("Import rejects future schemas and garbage")
    func importRejects() throws {
        let store = self.makeStore()
        #expect(throws: DiggingMemoryStore.StoreError.unsupportedSchema(7)) {
            try store.importPreview(Data(#"{"schemaVersion":7}"#.utf8))
        }
        #expect(throws: DiggingMemoryStore.StoreError.invalidFile) {
            try store.importPreview(Data("[1,2]".utf8))
        }
    }

    @Test("Crate export keeps only its finds")
    func crateExport() throws {
        let store = self.makeStore()
        let a = try #require(store.capture(trackCandidate(videoId: "a", title: "A"), via: .manual)).findID
        _ = store.capture(trackCandidate(videoId: "b", title: "B"), via: .manual)
        let crate = try #require(store.createCrate(name: "Only A"))
        store.add(findIDs: [a], toCrate: crate)
        let data = try store.exportData(scope: .crate(crate), format: .json, at: base)
        let file = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: data)
        #expect(file.finds.map(\.id) == [a])
        #expect(file.crates.map(\.id) == [crate])
        #expect(file.exportedAt == base)
    }
}

@Suite("Digging budget")
struct DigBudgetTests {
    private func find(_ price: String?, currency: String = "EUR", owned: Bool = false) -> DigFind {
        var find = DigFind(createdAt: base, subject: DigSubject(kind: .release, title: UUID().uuidString))
        if let price {
            find.purchase.maxPrice = DigMoney(amount: Decimal(string: price) ?? 0, currency: currency)
        }
        if owned {
            find.acquisition = .owned
        }
        return find
    }

    @Test("Owned finds and suggestions are excluded")
    func exclusions() {
        let a = self.find("10")
        let owned = self.find("50", owned: true)
        let suggested = self.find("30")
        let crate = DigCrate(
            name: "C",
            budget: DigMoney(amount: 100, currency: "EUR"),
            entries: [
                DigCrateEntry(findID: a.id),
                DigCrateEntry(findID: owned.id),
                DigCrateEntry(findID: suggested.id, suggestion: DigSuggestion(reason: "r", source: "s", at: base)),
            ],
            createdAt: base
        )
        let summary = DiggingMemoryStore.budget(for: crate, finds: [a, owned, suggested])
        #expect(summary.totals == [DigBudgetSummary.Total(currency: "EUR", amount: 10)])
        #expect(summary.remaining == DigMoney(amount: 90, currency: "EUR"))
        #expect(!summary.isOver)
    }

    @Test("Mixed currencies are grouped without conversion")
    func mixedCurrencies() {
        let a = self.find("10", currency: "EUR")
        let b = self.find("20", currency: "GBP")
        let crate = DigCrate(name: "C", budget: DigMoney(amount: 5, currency: "EUR"), entries: [a, b].map { DigCrateEntry(findID: $0.id) }, createdAt: base)
        let summary = DiggingMemoryStore.budget(for: crate, finds: [a, b])
        #expect(summary.totals.map(\.currency) == ["EUR", "GBP"])
        #expect(summary.remaining == nil)
        #expect(!summary.isOver)
    }

    @Test("Decimal precision holds and over budget is flagged")
    func precisionAndOver() {
        let a = self.find("0.1")
        let b = self.find("0.2")
        var c = self.find(nil)
        c.purchase.maxPrice = nil
        let entries = [DigCrateEntry(findID: a.id), DigCrateEntry(findID: b.id), DigCrateEntry(findID: c.id, plannedPrice: DigMoney(amount: 1, currency: "EUR"))]
        let crate = DigCrate(name: "C", budget: DigMoney(amount: Decimal(string: "1.2") ?? 0, currency: "EUR"), entries: entries, createdAt: base)
        let summary = DiggingMemoryStore.budget(for: crate, finds: [a, b, c])
        #expect(summary.totals.first?.amount == Decimal(string: "1.3"))
        #expect(summary.isOver)
        #expect(summary.remaining?.amount == Decimal(string: "-0.1"))
    }
}

@Suite("Digging CSV export")
struct DigCSVExporterTests {
    @Test("Quoting, CRLF, formula guard and uses")
    func encoding() throws {
        var find = DigFind(createdAt: base, subject: DigSubject(kind: .track, title: "Hello, \"World\"", artist: "=cmd"))
        find.uses = [.peak, .opening]
        find.why = "line1\nline2"
        let text = try #require(String(data: DigCSVExporter.finds([find], crates: []), encoding: .utf8))
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines.first == DigCSVExporter.findColumns.joined(separator: ","))
        #expect(text.hasSuffix("\r\n"))
        #expect(text.contains("\"Hello, \"\"World\"\"\""))
        #expect(text.contains(",'=cmd,"))
        #expect(text.contains("opening; peak"))
        #expect(text.contains("\"line1\nline2\""))
        #expect(text.contains("2026-"))
    }

    @Test("Escape rules")
    func escape() {
        #expect(DigCSVExporter.escape("plain") == "plain")
        #expect(DigCSVExporter.escape("+1") == "'+1")
        #expect(DigCSVExporter.escape("@x") == "'@x")
        #expect(DigCSVExporter.escape("\tx") == "'\tx")
        #expect(DigCSVExporter.escape("a\rb") == "\"a\rb\"")
        #expect(DigCSVExporter.timestamp(2480) == "00:41:20")
    }

    @Test("Crate CSV lists position, role and price first")
    func crateCSV() throws {
        let find = DigFind(createdAt: base, subject: DigSubject(kind: .track, title: "T", artist: "A"))
        let crate = DigCrate(
            name: "Gig",
            entries: [DigCrateEntry(findID: find.id, role: .peak, plannedPrice: DigMoney(amount: Decimal(string: "9.99") ?? 0, currency: "EUR"))],
            createdAt: base
        )
        let text = try #require(String(data: DigCSVExporter.crate(crate, finds: [find], crates: [crate]), encoding: .utf8))
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines[0].hasPrefix("crate,position,role,planned_price,currency,id"))
        #expect(lines[1].hasPrefix("Gig,1,peak,9.99,EUR,"))
        #expect(lines[1].hasSuffix(",Gig"))
    }
}

@Suite("Digging version parser")
struct DigVersionParserTests {
    @Test("Versions are split from titles", arguments: [
        ("Track (Original Mix)", "Track", "Original Mix"),
        ("Track [Dub]", "Track", "Dub"),
        ("Track - Extended Mix", "Track", "Extended Mix"),
        ("Track (X Remix)", "Track", "X Remix"),
    ])
    func splits(raw: String, title: String, version: String) {
        let split = DigVersionParser.split(raw)
        #expect(split.title == title)
        #expect(split.version == version)
    }

    @Test("Featuring, live and plain titles are not split", arguments: ["Track (feat. Y)", "Track (Live at Z)", "Track", "Artist - Track"])
    func noSplit(raw: String) {
        let split = DigVersionParser.split(raw)
        #expect(split.version == nil)
        #expect(split.title == raw)
    }
}

@Suite("Digging identity")
struct DigIdentityTests {
    @Test("Normalization folds case, diacritics and punctuation")
    func normalization() {
        #expect(DigIdentity.normalize("Café   Del-Mar!") == "cafe del mar")
        #expect(DigIdentity.normalize("ÉLAN") == DigIdentity.normalize("elan"))
    }

    @Test("Bandcamp hosts and paths are canonical")
    func canonicalPath() throws {
        let url = try #require(URL(string: "https://GoatJP.bandcamp.com/album/Rhythm-Sound/"))
        #expect(DigIdentity.canonicalPath(url) == "goatjp.bandcamp.com/album/rhythm-sound")
        let subject = DigSubject(kind: .release, title: "Rhythm & Sound", ids: DigIdentifiers(bandcampAlbumURL: url))
        #expect(DigIdentity.keys(for: subject).contains("bc:goatjp.bandcamp.com/album/rhythm-sound"))
    }

    @Test("Mix keys round to thirty-second buckets")
    func mixKey() {
        #expect(DigIdentity.mixKey(videoId: "v", position: 1214) == "mix:v@1200")
        #expect(DigIdentity.mixKey(videoId: "v", position: 1216) == "mix:v@1230")
        #expect(DigIdentity.mixKey(videoId: nil, position: 10) == nil)
    }
}

@Suite("Digging capture candidates")
struct DigCaptureCandidateFactoryTests {
    @Test("A song with a tracklist entry becomes a track in the mix")
    func songInMix() {
        let song = Song(id: "s", title: "Live Mix", artists: [Artist.inline(name: "DJ")], duration: 3600, videoId: "mixvid")
        let entry = MixTrackEntry(startTime: 600, endTime: 900, title: "Tune (Dub)", artist: "Producer", source: .description)
        let candidate = DigCaptureCandidateFactory.song(song, position: 700, tracklistEntry: entry)
        #expect(candidate.subject.kind == .track)
        #expect(candidate.subject.title == "Tune")
        #expect(candidate.subject.version == "Dub")
        #expect(candidate.subject.artist == "Producer")
        #expect(candidate.container?.videoId == "mixvid")
        #expect(candidate.positionSeconds == 700)
        #expect(candidate.tracklistLine == "Producer - Tune (Dub)")
        #expect(candidate.subject.ids.ytmVideoId == nil)
    }

    @Test("A short song keeps no position")
    func shortSong() {
        let song = Song(id: "s", title: "Song", artists: [Artist.inline(name: "A")], duration: 200, videoId: "v1")
        let candidate = DigCaptureCandidateFactory.song(song, position: 90)
        #expect(candidate.subject.ids.ytmVideoId == "v1")
        #expect(candidate.positionSeconds == nil)
        #expect(candidate.source == .youtubeMusic)
    }

    @Test("A YouTube video takes the chapter at the position")
    func chapter() {
        let video = YouTubeVideo(videoId: "yt1", title: "Set", channelName: "Club")
        let chapters = [
            YouTubeChapter(videoId: "yt1", title: "Intro", startTime: 0, endTime: 300, timeText: nil, thumbnailURL: nil),
            YouTubeChapter(videoId: "yt1", title: "Artist B - Track B (Edit)", startTime: 300, endTime: 600, timeText: nil, thumbnailURL: nil),
        ]
        let candidate = DigCaptureCandidateFactory.youtubeVideo(video, position: 420, duration: 3600, chapters: chapters)
        #expect(candidate.subject.kind == .track)
        #expect(candidate.subject.artist == "Artist B")
        #expect(candidate.subject.title == "Track B")
        #expect(candidate.subject.version == "Edit")
        #expect(candidate.tracklistLine == "Artist B - Track B (Edit)")
        #expect(candidate.container?.videoId == "yt1")
    }

    @Test("A long video without chapters is an unidentified mix moment")
    func mixMoment() {
        let video = YouTubeVideo(videoId: "yt2", title: "Boiler Room", channelName: "Boiler Room")
        let candidate = DigCaptureCandidateFactory.youtubeVideo(video, position: 1234, duration: 3600)
        #expect(candidate.subject.kind == .mixMoment)
        #expect(candidate.subject.isUnidentified)
        #expect(candidate.positionSeconds == 1234)
    }

    @Test("A short video parses artist and title")
    func shortVideo() {
        let video = YouTubeVideo(videoId: "yt3", title: "Artist - Track (Official Video)", channelName: "Artist - Topic")
        let candidate = DigCaptureCandidateFactory.youtubeVideo(video, position: 30, duration: 240)
        #expect(candidate.subject.kind == .video)
        #expect(candidate.subject.artist == "Artist")
        #expect(candidate.subject.title == "Track")
        #expect(candidate.subject.ids.youtubeVideoId == "yt3")
        #expect(candidate.positionSeconds == nil)
    }

    @Test("Bandcamp tracks and cards")
    func bandcamp() throws {
        let albumURL = try #require(URL(string: "https://goatjp.bandcamp.com/album/rhythm-sound"))
        let track = BandcampTrack(id: "1", title: "Rhythm Sound", artist: "GOAT", trackNumber: 1, duration: 439, streamURL: nil, albumTitle: "Rhythm Sound", albumURL: albumURL, artURL: nil)
        let candidate = DigCaptureCandidateFactory.bandcampTrack(track, position: 60)
        #expect(candidate.subject.ids.bandcampAlbumURL == albumURL)
        #expect(candidate.subject.ids.bandcampTrackURL == nil)
        #expect(candidate.positionSeconds == nil)

        let trackURL = try #require(URL(string: "https://x.bandcamp.com/track/y"))
        let single = BandcampTrack(id: "2", title: "Y", artist: "X", trackNumber: nil, duration: 200, streamURL: nil, albumTitle: nil, albumURL: trackURL, artURL: nil)
        #expect(DigCaptureCandidateFactory.bandcampTrack(single).subject.ids.bandcampTrackURL == trackURL)

        let item = BandcampItem(id: "i", kind: .album, title: "LP", artist: "X", url: albumURL, tralbumKey: "a123")
        let card = DigCaptureCandidateFactory.bandcampItem(item, pageContext: "For you")
        #expect(card.subject.kind == .release)
        #expect(card.positionSeconds == nil)
        #expect(card.subject.ids.bandcampTralbumKey == "a123")
        #expect(card.pageContext == "For you")
    }

    @Test("YouTube links carry the timestamp")
    func youtubeLink() {
        #expect(DigCaptureCandidateFactory.youtubeURL(videoId: "abc", position: 90.7)?.absoluteString == "https://www.youtube.com/watch?v=abc&t=90s")
    }
}

@MainActor
private final class FakeBandcampWishlist: BandcampWishlistServicing {
    var isSignedIn = true
    var wishlisted: Set<String> = []
    var owned: Set<String> = []
    var toggles = 0
    var startedToggles = 0
    var albumLoads = 0
    var failsAlbumLoads = false
    var holdsToggles = false
    private var heldToggles: [CheckedContinuation<Void, Never>] = []
    let album: BandcampAlbum

    init(album: BandcampAlbum) {
        self.album = album
    }

    func album(at _: URL) async throws -> BandcampAlbum {
        self.albumLoads += 1
        if self.failsAlbumLoads {
            throw BandcampError.badResponse(500)
        }
        return self.album
    }

    func releaseHeldToggles() {
        self.holdsToggles = false
        let held = self.heldToggles
        self.heldToggles = []
        held.forEach { $0.resume() }
    }

    func isWishlisted(_ album: BandcampAlbum) -> Bool {
        album.tralbumKey.map(self.wishlisted.contains) ?? false
    }

    func owns(_ album: BandcampAlbum) -> Bool {
        album.tralbumKey.map(self.owned.contains) ?? false
    }

    func toggleWishlist(_ album: BandcampAlbum) async throws {
        guard let key = album.tralbumKey else { return }
        self.startedToggles += 1
        if self.holdsToggles {
            await withCheckedContinuation { self.heldToggles.append($0) }
        }
        self.toggles += 1
        if self.wishlisted.contains(key) {
            self.wishlisted.remove(key)
        } else {
            self.wishlisted.insert(key)
        }
    }
}

@Suite("Digging like control", .serialized)
@MainActor
struct DiggingLikeControllerTests {
    private static let albumURL = URL(string: "https://goatjp.bandcamp.com/album/rhythm-sound") ?? URL(fileURLWithPath: "/")

    private static func album() -> BandcampAlbum {
        var album = BandcampAlbum(
            title: "Rhythm Sound", artist: "GOAT", url: Self.albumURL, artURL: nil, releaseDate: nil, about: nil,
            tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        album.itemID = 42
        album.itemType = "a"
        return album
    }

    private static let track = BandcampTrack(
        id: "t1", title: "Rhythm Sound", artist: "GOAT", trackNumber: 1, duration: 439,
        streamURL: nil, albumTitle: "Rhythm Sound", albumURL: albumURL, artURL: nil
    )

    private static let secondTrack = BandcampTrack(
        id: "t2", title: "Run Run Run", artist: "GOAT", trackNumber: 2, duration: 301,
        streamURL: nil, albumTitle: "Rhythm Sound", albumURL: albumURL, artURL: nil
    )

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func make(_ fake: FakeBandcampWishlist? = nil) -> (DiggingLikeController, DiggingMemoryStore, UndoToastCenter, FakeBandcampWishlist) {
        let store = DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
        let toasts = UndoToastCenter()
        let bandcamp = fake ?? FakeBandcampWishlist(album: Self.album())
        return (DiggingLikeController(store: store, toasts: toasts, bandcamp: bandcamp), store, toasts, bandcamp)
    }

    @Test("A like saves a liked find, applies the remote and Undo reverts both")
    func likeAndUndo() async throws {
        let (controller, store, toasts, _) = self.make()
        var applied = 0
        var reverted = 0
        let remote = DigLikeRemote(apply: { applied += 1 }, revert: { reverted += 1 }, failureMessage: "x")
        await controller.toggle(trackCandidate(), isLiked: false, remote: remote)?.value
        #expect(applied == 1)
        #expect(store.finds.count == 1)
        #expect(store.finds.first?.liked == true)
        let toast = try #require(toasts.current)
        #expect(toast.undo != nil)
        toasts.performUndo(toast.id)
        try await Task.sleep(for: .milliseconds(50))
        #expect(reverted == 1)
        #expect(store.finds.isEmpty)
    }

    @Test("Unliking keeps the find and clears liked")
    func unlike() async throws {
        let (controller, store, toasts, _) = self.make()
        await controller.toggle(trackCandidate(), isLiked: false, remote: nil)?.value
        let id = try #require(store.finds.first?.id)
        store.update(id) { $0.why = "keeper" }
        controller.toggle(trackCandidate(), isLiked: true, remote: nil)
        #expect(store.find(id: id)?.liked == false)
        #expect(store.find(id: id)?.why == "keeper")
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        #expect(store.find(id: id)?.liked == true)
    }

    @Test("A failing remote keeps the find and shows an error")
    func remoteFailure() async throws {
        let (controller, store, toasts, _) = self.make()
        let remote = DigLikeRemote(apply: { throw DigLikeRemoteError.notApplied }, revert: {}, failureMessage: "Nope")
        await controller.toggle(trackCandidate(), isLiked: false, remote: remote)?.value
        #expect(store.finds.first?.liked == true)
        #expect(toasts.current?.isError == true)
        #expect(toasts.current?.message == "Nope")
    }

    @Test("Bandcamp like adds to the wishlist once and Undo removes it")
    func bandcampLike() async throws {
        let (controller, store, toasts, fake) = self.make()
        await controller.toggleBandcamp(Self.track, position: 10)?.value
        #expect(fake.toggles == 1)
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
        #expect(store.finds.first?.subject.ids.bandcampTralbumKey == "a42")
        #expect(controller.isBandcampLiked(Self.track))
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        try await Task.sleep(for: .milliseconds(50))
        #expect(fake.toggles == 2)
        #expect(!fake.wishlisted.contains("a42"))
        #expect(store.finds.isEmpty)
    }

    @Test("An already wishlisted release is not removed by a first press")
    func bandcampAlreadyWishlisted() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.wishlisted = ["a42"]
        let (controller, store, _, _) = self.make(fake)
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.toggles == 0)
        #expect(fake.wishlisted.contains("a42"))
        #expect(store.finds.first?.liked == true)
    }

    @Test("A displayed like removes the wishlist entry")
    func bandcampUnlike() async {
        let (controller, store, _, fake) = self.make()
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.toggles == 2)
        #expect(fake.wishlisted.isEmpty)
        #expect(store.finds.first?.liked == false)
        #expect(fake.albumLoads == 1)
    }

    @Test("Owned releases and signed-out users never touch the wishlist")
    func bandcampOwnedAndSignedOut() async {
        let owned = FakeBandcampWishlist(album: Self.album())
        owned.owned = ["a42"]
        let (controller, store, _, _) = self.make(owned)
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(owned.toggles == 0)
        #expect(store.finds.first?.liked == true)

        let signedOut = FakeBandcampWishlist(album: Self.album())
        signedOut.isSignedIn = false
        let (other, otherStore, _, _) = self.make(signedOut)
        await other.toggleBandcamp(Self.track, position: nil)?.value
        #expect(signedOut.toggles == 0)
        #expect(signedOut.albumLoads == 0)
        #expect(otherStore.finds.first?.liked == true)
    }

    @Test("Undo during a running wishlist request waits and then removes the release")
    func bandcampUndoWhileApplying() async throws {
        let (controller, store, toasts, fake) = self.make()
        fake.holdsToggles = true
        let task = controller.toggleBandcamp(Self.track, position: nil)
        await self.waitUntil { fake.startedToggles == 1 && toasts.current != nil }
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        fake.releaseHeldToggles()
        await task?.value
        await controller.revertTask?.value
        #expect(fake.toggles == 2)
        #expect(!fake.wishlisted.contains("a42"))
        #expect(store.finds.isEmpty)
    }

    @Test("Undo of a remote like runs after the apply finishes")
    func remoteUndoOrdering() async throws {
        let (controller, _, toasts, _) = self.make()
        var events: [String] = []
        let remote = DigLikeRemote(
            apply: {
                try? await Task.sleep(for: .milliseconds(50))
                events.append("apply")
            },
            revert: { events.append("revert") },
            failureMessage: "x"
        )
        let task = controller.toggle(trackCandidate(), isLiked: false, remote: remote)
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        await task?.value
        await controller.revertTask?.value
        #expect(events == ["apply", "revert"])
    }

    @Test("The Bandcamp heart follows each track of a wishlisted release")
    func bandcampPerTrack() async {
        let (controller, store, _, fake) = self.make()
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(!controller.isBandcampLiked(Self.secondTrack))

        await controller.toggleBandcamp(Self.secondTrack, position: nil)?.value
        #expect(fake.toggles == 1)
        #expect(controller.isBandcampLiked(Self.secondTrack))

        await controller.toggleBandcamp(Self.secondTrack, position: nil)?.value
        #expect(fake.wishlisted.contains("a42"))
        #expect(!controller.isBandcampLiked(Self.secondTrack))
        #expect(controller.isBandcampLiked(Self.track))
        #expect(store.finds.count(where: \.liked) == 1)

        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(!fake.wishlisted.contains("a42"))
        #expect(store.finds.allSatisfy { !$0.liked })
    }

    @Test("A release wishlisted elsewhere fills every track and one press removes it")
    func bandcampWishlistedElsewhere() async {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.wishlisted = ["a42"]
        let (controller, _, _, _) = self.make(fake)
        _ = try? await controller.albums.album(at: Self.albumURL)
        #expect(controller.isBandcampLiked(Self.track))
        #expect(controller.isBandcampLiked(Self.secondTrack))
        await controller.toggleBandcamp(Self.secondTrack, position: nil)?.value
        #expect(fake.wishlisted.isEmpty)
        #expect(!controller.isBandcampLiked(Self.track))
    }

    @Test("A failed album load unlikes locally with an Undo and the right message")
    func bandcampAlbumFailure() async throws {
        let fake = FakeBandcampWishlist(album: Self.album())
        fake.failsAlbumLoads = true
        let (controller, store, toasts, _) = self.make(fake)
        await controller.toggle(DigCaptureCandidateFactory.bandcampTrack(Self.track), isLiked: false, remote: nil)?.value
        await controller.toggleBandcamp(Self.track, position: nil)?.value
        #expect(store.finds.first?.liked == false)
        let toast = try #require(toasts.current)
        #expect(toast.message == String(localized: "Couldn't reach Bandcamp. The like was removed from Finds only."))
        #expect(!toast.isError)
        toasts.performUndo(toast.id)
        #expect(store.finds.first?.liked == true)
    }

    @Test("Unliking later in a mix clears the like made earlier in it")
    func mixUnlikeElsewhere() async {
        let (controller, store, _, _) = self.make()
        let video = YouTubeVideo(videoId: "mix9", title: "Boiler Room Lisbon", channelName: "Boiler Room")
        let early = DigCaptureCandidateFactory.youtubeVideo(video, position: 100, duration: 3600)
        let later = DigCaptureCandidateFactory.youtubeVideo(video, position: 400, duration: 3600)
        await controller.toggle(early, isLiked: false, remote: nil)?.value
        #expect(controller.isLikedInMemory(later))
        controller.toggle(later, isLiked: controller.isLikedInMemory(later), remote: nil)
        #expect(store.finds.count == 1)
        #expect(store.finds.allSatisfy { !$0.liked })
    }

    @Test("A like right after a plain capture still records a like sighting")
    func likeAfterCapture() async throws {
        let (controller, store, _, _) = self.make()
        let video = YouTubeVideo(videoId: "mix10", title: "Dekmantel", channelName: "Dekmantel")
        let moment = DigCaptureCandidateFactory.youtubeVideo(video, position: 900, duration: 3600)
        store.capture(moment, via: .playerBar)
        await controller.toggle(moment, isLiked: false, remote: nil)?.value
        let find = try #require(store.finds.first)
        #expect(find.sightings.contains { $0.via == .like })
        #expect(store.likedFindIDs(likedOnVideoId: "mix10") == [find.id])
    }
}

@Suite("Digging memory fixes", .serialized)
@MainActor
struct DiggingMemoryFixTests {
    @Test("Mix moments a few seconds apart across a bucket edge are one find")
    func mixBucketEdge() throws {
        let store = DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
        let video = YouTubeVideo(videoId: "mix2", title: "Mix", channelName: "Club")
        let a = try #require(store.capture(DigCaptureCandidateFactory.youtubeVideo(video, position: 14, duration: 3600), via: .playerBar, at: base))
        let b = try #require(store.capture(DigCaptureCandidateFactory.youtubeVideo(video, position: 16, duration: 3600), via: .playerBar, at: base.addingTimeInterval(5)))
        #expect(b.findID == a.findID)
        #expect(store.finds.count == 1)
    }

    @Test("A lookup miss is observed so a later capture refreshes the view")
    func findMatchingIsObserved() {
        let store = DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
        let changed = Mutex(false)
        withObservationTracking {
            _ = store.find(matching: trackCandidate())
        } onChange: {
            changed.withLock { $0 = true }
        }
        store.capture(trackCandidate(), via: .manual)
        #expect(changed.withLock { $0 })
    }

    @Test("A stale write never lands after a newer one")
    func staleWriteSkipped() throws {
        let url = tempFileURL()
        let writer = DigMemoryWriter()
        let newer = DiggingMemoryFile(finds: [DigFind(createdAt: base, subject: DigSubject(kind: .track, title: "New", artist: "A"))])
        let older = DiggingMemoryFile(finds: [])
        #expect(writer.write(newer, generation: 2, to: url))
        #expect(writer.write(older, generation: 1, to: url))
        let saved = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: Data(contentsOf: url))
        #expect(saved.finds.count == 1)
    }

    @Test("After a corrupt file the backup survives the next launch")
    func backupSurvivesQuarantine() throws {
        let url = tempFileURL()
        let first = DiggingMemoryStore(fileURL: url, persists: true)
        first.capture(trackCandidate(videoId: "a1", title: "One"), via: .manual, at: base)
        first.capture(trackCandidate(videoId: "a2", title: "Two"), via: .manual, at: base)
        first.flush()
        let second = DiggingMemoryStore(fileURL: url, persists: true)
        #expect(second.finds.count == 2)
        try Data("{ broken".utf8).write(to: url)

        let quarantined = DiggingMemoryStore(fileURL: url, persists: true)
        #expect(quarantined.loadError != nil)
        quarantined.capture(trackCandidate(videoId: "b1", title: "Fresh"), via: .manual, at: base)
        quarantined.flush()

        let relaunched = DiggingMemoryStore(fileURL: url, persists: true)
        #expect(relaunched.loadError != nil)
        #expect(relaunched.finds.count == 1)
        let backup = try DiggingMemoryStore.decoder().decode(DiggingMemoryFile.self, from: Data(contentsOf: relaunched.backupURL))
        #expect(backup.finds.count == 2)
        try relaunched.restoreBackup()
        #expect(relaunched.finds.count == 2)
        #expect(!FileManager.default.fileExists(atPath: relaunched.quarantineMarkerURL.path))
    }

    @Test("A corrupt file that can't be moved leaves the store read-only")
    func quarantineMoveFailure() throws {
        let url = tempFileURL()
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bytes = Data("{ broken".utf8)
        try bytes.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        let store = DiggingMemoryStore(fileURL: url, persists: true)
        #expect(store.isReadOnly)
        #expect(store.capture(trackCandidate(), via: .manual) == nil)
        store.flush()
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test("Import merges a find saved on another Mac by identity")
    func importMergesByIdentity() throws {
        let store = DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
        let localID = try #require(store.capture(trackCandidate(), via: .like, at: base)).findID
        let remoteSighting = DigSighting(at: base.addingTimeInterval(60), source: .youtubeMusic, via: .playerBar)
        var remote = DigFind(
            createdAt: base.addingTimeInterval(60),
            subject: DigSubject(kind: .track, title: "Mango Drive", artist: "Rhythm & Sound", ids: DigIdentifiers(ytmVideoId: "abc123")),
            sightings: [remoteSighting],
            why: "studio pick",
            tags: ["dub"]
        )
        remote.updatedAt = base.addingTimeInterval(120)
        var crate = DigCrate(name: "Sunday", createdAt: base)
        crate.entries = [DigCrateEntry(findID: remote.id)]
        let preview = try store.importPreview(try DiggingMemoryStore.encoder().encode(DiggingMemoryFile(finds: [remote], crates: [crate])))
        #expect(preview.mergedFinds == 1)
        #expect(preview.newFinds == 0)
        try store.applyImport(preview)
        #expect(store.finds.count == 1)
        let merged = try #require(store.find(id: localID))
        #expect(merged.sightings.count == 2)
        #expect(merged.why == "studio pick")
        #expect(merged.tags == ["dub"])
        #expect(store.crate(id: crate.id)?.entries.first?.findID == localID)
    }

    @Test("The album cache shares loads and backs off after a 429")
    func albumCache() async {
        var loads = 0
        var limited = false
        let album = BandcampAlbum(
            title: "A", artist: "B", url: URL(fileURLWithPath: "/a"), artURL: nil, releaseDate: nil, about: nil,
            tags: [], tracks: [], packages: [], bandURL: nil, digitalPriceText: nil
        )
        let cache = DigBandcampAlbumCache { _ in
            loads += 1
            if limited {
                throw BandcampError.badResponse(429)
            }
            return album
        }
        let first = URL(fileURLWithPath: "/one")
        _ = try? await cache.album(at: first)
        _ = try? await cache.album(at: first)
        #expect(loads == 1)
        limited = true
        let second = URL(fileURLWithPath: "/two")
        _ = try? await cache.album(at: second)
        #expect(loads == 2)
        await #expect(throws: DigBandcampAlbumCache.CacheError.self) {
            try await cache.album(at: second)
        }
        #expect(loads == 2)
    }

    @Test("Removing a find from a crate can be undone")
    func removeFromCrateUndo() throws {
        let store = DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
        let toasts = UndoToastCenter()
        let capture = DiggingCaptureController(store: store, toasts: toasts)
        let findID = try #require(store.capture(trackCandidate(), via: .manual)).findID
        let crateID = try #require(store.createCrate(name: "Gig"))
        store.add(findIDs: [findID], toCrate: crateID, role: .opening)
        let entryID = try #require(store.crate(id: crateID)?.entries.first?.id)
        capture.removeFromCrate(entryID: entryID, crateID: crateID)
        #expect(store.crate(id: crateID)?.entries.isEmpty == true)
        let toast = try #require(toasts.current)
        toasts.performUndo(toast.id)
        #expect(store.crate(id: crateID)?.entries.first?.role == .opening)
    }
}

@Suite("Undo toast center")
@MainActor
struct UndoToastCenterTests {
    @Test("Only the current toast can be undone or dismissed")
    func currentOnly() {
        let center = UndoToastCenter()
        var undone = 0
        let first = center.show("One", undo: { undone += 1 })
        let second = center.show("Two", undo: { undone += 10 })
        center.performUndo(first)
        #expect(undone == 0)
        center.dismiss(first)
        #expect(center.current?.id == second)
        center.performUndo(second)
        #expect(undone == 10)
        #expect(center.current == nil)
    }
}

@Suite("Digging memory agent API", .serialized)
@MainActor
struct DiggingAgentAPITests {
    private func makeStore() -> DiggingMemoryStore {
        DiggingMemoryStore(fileURL: tempFileURL(), persists: false)
    }

    @Test("Search hides private notes unless shared")
    func notesPrivacy() throws {
        let store = self.makeStore()
        let id = try #require(store.capture(trackCandidate(), via: .like)).findID
        store.update(id) { $0.why = "secret warm-up weapon" }
        let hidden = DiggingMemorySettings.AgentAccess(canRead: true, canReadNotes: false, canSuggest: true)
        let shared = DiggingMemorySettings.AgentAccess(canRead: true, canReadNotes: true, canSuggest: true)
        #expect(try store.agentSearch(query: nil, filter: .all, access: hidden).first?.why == nil)
        #expect(try store.agentSearch(query: "weapon", filter: .all, access: hidden).isEmpty)
        #expect(try store.agentSearch(query: "weapon", filter: .all, access: shared).first?.why == "secret warm-up weapon")
        let off = DiggingMemorySettings.AgentAccess(canRead: false, canReadNotes: false, canSuggest: false)
        #expect(throws: DigAgentError.memoryDisabled) {
            try store.agentSearch(query: nil, access: off)
        }
    }

    @Test("Agent capture never sets user-owned fields")
    func agentCapture() throws {
        let store = self.makeStore()
        let access = DiggingMemorySettings.AgentAccess(canRead: true, canReadNotes: false, canSuggest: true)
        let first = try store.agentCapture(trackCandidate(), reason: "Same label as your likes", source: "Bandcamp label page", engine: "ollama", access: access)
        #expect(!first.alreadyInMemory)
        let find = try #require(store.find(id: first.id))
        #expect(find.origin.kind == .digger)
        #expect(!find.liked)
        #expect(find.verdict == .toRelisten)
        #expect(find.acquisition == .none)
        #expect(find.why.isEmpty)
        let again = try store.agentCapture(trackCandidate(), reason: "Heard in a mix", source: "YouTube", engine: nil, access: access)
        #expect(again.alreadyInMemory)
        #expect(store.find(id: first.id)?.diggerNotes.count == 1)
        #expect(throws: DigAgentError.invalidArguments("reason")) {
            try store.agentCapture(trackCandidate(videoId: "z", title: "Z"), reason: " ", source: "s", engine: nil, access: access)
        }
    }

    @Test("Agent suggestions are pending crate entries")
    func agentSuggest() throws {
        let store = self.makeStore()
        let access = DiggingMemorySettings.AgentAccess(canRead: true, canReadNotes: false, canSuggest: true)
        let id = try #require(store.capture(trackCandidate(), via: .like)).findID
        let crateID = try store.agentSuggest(crateID: nil, newCrateName: "DIGGER picks", findIDs: [id], reason: "Peak-time", source: "Memory", access: access)
        let crate = try #require(store.crate(id: crateID))
        #expect(crate.createdBy.kind == .digger)
        #expect(crate.pendingSuggestions.count == 1)
        #expect(crate.acceptedEntries.isEmpty)
        let noSuggest = DiggingMemorySettings.AgentAccess(canRead: true, canReadNotes: false, canSuggest: false)
        #expect(throws: DigAgentError.suggestionsDisabled) {
            try store.agentSuggest(crateID: crateID, newCrateName: nil, findIDs: [id], reason: "r", source: "s", access: noSuggest)
        }
    }
}
