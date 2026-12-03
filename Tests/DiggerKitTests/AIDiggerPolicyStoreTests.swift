import DiggerKit
import Foundation
import Testing

@Suite("AI Digger policy store", .serialized)
struct AIDiggerPolicyStoreTests {
    private static let like = AIDiggerActionRequest(kind: .ytmLike, target: "UfjeNYKL95o", subject: AIDiggerSubject(artists: ["DJ F.E.X"], title: "Amor"))

    @Test("State survives a reload through the file")
    func roundTrip() async throws {
        let directory = try AIDiggerTestFiles.directory()
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        let store = AIDiggerPolicyStore.inDirectory(directory, accountKey: "ytm:abc", saveDelay: .seconds(3600))
        let decision = await store.update { state in
            let decision = state.evaluate(Self.like, origin: "ollama", at: date)
            state.recordExecuted(Self.like, origin: "ollama", at: date)
            state.configuration.quotas.likesPerDay = 12
            return decision
        }
        #expect(decision == .allow)
        try await store.flush()
        let saved = await store.load()

        let reloaded = AIDiggerPolicyStore.inDirectory(directory, accountKey: "ytm:abc")
        let state = await reloaded.load()
        #expect(state == saved)
        #expect(state.configuration.quotas.likesPerDay == 12)
        #expect(state.ledger.count(.likes, on: "2026-12-03") == 1)
        #expect(state.audit.count == 2)
        #expect(state.undo.pending(at: date).count == 1)
        #expect(await reloaded.isReadOnly == false)
    }

    @Test("Old configuration JSON without isPaused still decodes")
    func oldConfigurationJSON() throws {
        let json = """
        {"autonomy":"confirm","quotas":{"likesPerDay":30,"wishlistAddsPerDay":15,"followsPerDay":10,"playlistsPerDay":3,"playlistTracksPerImport":60},\
        "blocklist":{"artists":["David Guetta"],"tags":["edm"]},"timeZoneIdentifier":"Europe/Madrid"}
        """
        let configuration = try JSONDecoder().decode(AIDiggerPolicyConfiguration.self, from: Data(json.utf8))
        #expect(configuration.isPaused == false)
        #expect(configuration.autonomy == .confirm)
        #expect(configuration.blocklist.tags == ["edm"])
    }

    @Test("Every state field decodes with a default")
    func emptyStateJSON() throws {
        let state = try JSONDecoder().decode(AIDiggerPolicyState.self, from: Data("{}".utf8))
        #expect(state == AIDiggerPolicyState())
        #expect(state.schemaVersion == 1)
    }

    @Test("A newer schema loads read-only and is never written back")
    func newerSchemaIsReadOnly() async throws {
        let directory = try AIDiggerTestFiles.directory()
        let fileURL = directory.appendingPathComponent(AIDiggerPolicyStore.fileName(for: "bandcamp:1"))
        let original = Data(#"{"schemaVersion":2,"configuration":{"autonomy":"confirm"},"futureField":[1,2,3]}"#.utf8)
        try original.write(to: fileURL)

        let store = AIDiggerPolicyStore.inDirectory(directory, accountKey: "bandcamp:1", saveDelay: .milliseconds(1))
        let state = await store.load()
        #expect(await store.isReadOnly)
        #expect(state.configuration.autonomy == .confirm)
        await store.update { $0.configuration.isPaused = true }
        try await store.flush()
        try await Task.sleep(for: .milliseconds(50))
        #expect(try Data(contentsOf: fileURL) == original)
    }

    @Test("A corrupt file is quarantined, never deleted, and defaults load")
    func corruptFileQuarantined() async throws {
        let directory = try AIDiggerTestFiles.directory()
        let fileURL = directory.appendingPathComponent(AIDiggerPolicyStore.fileName(for: "ytm:abc"))
        let garbage = Data("not json {".utf8)
        try garbage.write(to: fileURL)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 11, minute: 22, second: 33)))

        let store = AIDiggerPolicyStore.inDirectory(directory, accountKey: "ytm:abc", saveDelay: .seconds(3600), now: { now })
        let state = await store.load()
        #expect(state == AIDiggerPolicyState())
        let quarantined = try #require(await store.quarantinedURL)
        let base = fileURL.deletingPathExtension().lastPathComponent
        #expect(quarantined.lastPathComponent == "\(base).corrupt-20261203-112233.json")
        #expect(try Data(contentsOf: quarantined) == garbage)

        try await store.flush()
        let rewritten = try JSONDecoder().decode(AIDiggerPolicyState.self, from: Data(contentsOf: fileURL))
        #expect(rewritten == AIDiggerPolicyState())
        #expect(try Data(contentsOf: quarantined) == garbage)
    }

    @Test("A second corruption in the same second keeps both backups")
    func corruptBackupsNeverOverwritten() async throws {
        let directory = try AIDiggerTestFiles.directory()
        let fileURL = directory.appendingPathComponent(AIDiggerPolicyStore.fileName(for: "k"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try Data("first".utf8).write(to: fileURL)
        let first = AIDiggerPolicyStore(accountKey: "k", fileURL: fileURL, saveDelay: .seconds(3600), now: { now })
        await first.load()
        try Data("second".utf8).write(to: fileURL)
        let second = AIDiggerPolicyStore(accountKey: "k", fileURL: fileURL, saveDelay: .seconds(3600), now: { now })
        await second.load()
        let firstBackup = try #require(await first.quarantinedURL)
        let secondBackup = try #require(await second.quarantinedURL)
        #expect(firstBackup != secondBackup)
        #expect(try Data(contentsOf: firstBackup) == Data("first".utf8))
        #expect(try Data(contentsOf: secondBackup) == Data("second".utf8))
    }

    @Test("Saves are debounced and flush writes immediately")
    func debouncedSaveAndFlush() async throws {
        let directory = try AIDiggerTestFiles.directory()
        let slow = AIDiggerPolicyStore.inDirectory(directory, accountKey: "slow", saveDelay: .seconds(3600))
        let slowURL = try #require(await slow.fileURL)
        await slow.update { $0.configuration.quotas.likesPerDay = 7 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(!FileManager.default.fileExists(atPath: slowURL.path))
        try await slow.flush()
        #expect(FileManager.default.fileExists(atPath: slowURL.path))

        let fast = AIDiggerPolicyStore.inDirectory(directory, accountKey: "fast", saveDelay: .milliseconds(20))
        let fastURL = try #require(await fast.fileURL)
        await fast.update { $0.configuration.quotas.likesPerDay = 8 }
        var waited = 0
        while !FileManager.default.fileExists(atPath: fastURL.path), waited < 250 {
            try await Task.sleep(for: .milliseconds(20))
            waited += 1
        }
        let saved = try JSONDecoder().decode(AIDiggerPolicyState.self, from: Data(contentsOf: fastURL))
        #expect(saved.configuration.quotas.likesPerDay == 8)
    }

    @Test("A store without a file never writes")
    func memoryOnlyStore() async throws {
        let store = AIDiggerPolicyStore(accountKey: "memory", fileURL: nil, saveDelay: .milliseconds(1))
        await store.update { $0.configuration.isPaused = true }
        try await store.flush()
        #expect(await store.load().configuration.isPaused)
    }

    @Test("One file per account key, with a safe slug")
    func oneFilePerAccount() async throws {
        let directory = try AIDiggerTestFiles.directory()
        let bandcamp = AIDiggerPolicyStore.inDirectory(directory, accountKey: "bandcamp:123", saveDelay: .seconds(3600))
        let ytm = AIDiggerPolicyStore.inDirectory(directory, accountKey: "ytm:abc", saveDelay: .seconds(3600))
        await bandcamp.update { $0.configuration.quotas.likesPerDay = 1 }
        await ytm.update { $0.configuration.quotas.likesPerDay = 2 }
        try await bandcamp.flush()
        try await ytm.flush()

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(names.count == 2)
        #expect(names.contains(AIDiggerPolicyStore.fileName(for: "bandcamp:123")))
        #expect(names.contains(AIDiggerPolicyStore.fileName(for: "ytm:abc")))
        #expect(await AIDiggerPolicyStore.inDirectory(directory, accountKey: "bandcamp:123").load().configuration.quotas.likesPerDay == 1)
        #expect(await AIDiggerPolicyStore.inDirectory(directory, accountKey: "ytm:abc").load().configuration.quotas.likesPerDay == 2)

        #expect(AIDiggerPolicyStore.fileName(for: "bandcamp:123").hasPrefix("bandcamp-123-"))
        #expect(AIDiggerPolicyStore.fileName(for: "bandcamp:123") != AIDiggerPolicyStore.fileName(for: "bandcamp/123"))
        let hostile = AIDiggerPolicyStore.slug(for: "../../Library/Préférences")
        #expect(!hostile.contains("/"))
        #expect(!hostile.contains("."))
        #expect(hostile.hasPrefix("library-preferences-"))
        #expect(AIDiggerPolicyStore.slug(for: "").hasPrefix("account-"))
    }

    @Test("Paused denies every write in auto and confirm, and leaves reads alone")
    func pausedDeniesWrites() throws {
        let date = try AIDiggerTestFiles.madrid(2026, 12, 3, 12, 0)
        for autonomy in AIDiggerAutonomy.allCases {
            var state = AIDiggerPolicyState(configuration: AIDiggerPolicyConfiguration(autonomy: autonomy, isPaused: true))
            let writes = AIDiggerActionKind.allCases.filter { !$0.isAlwaysForbidden }
            for kind in writes {
                let request = AIDiggerActionRequest(kind: kind, target: "x", playlistID: "PL1")
                #expect(state.evaluate(request, origin: "test", at: date, confirmedByUser: true) == .deny(.paused))
            }
            let policy = state.policy(at: date)
            #expect(policy.evaluateSuggestion(AIDiggerSubject(artists: ["Okain"])) == .allow)
            #expect(state.audit.entries(outcome: .denied).count == writes.count)
            #expect(state.ledger.keys.isEmpty)

            state.configuration.isPaused = false
            let resumed = state.evaluate(Self.like, origin: "test", at: date, confirmedByUser: true)
            #expect(resumed == .allow)
        }
    }
}
