import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("AI Digger policy service", .serialized, .tags(.service))
@MainActor
struct AIDiggerPolicyServiceTests {
    private static let like = AIDiggerActionRequest(kind: .ytmLike, target: "UfjeNYKL95o", subject: AIDiggerSubject(artists: ["DJ F.E.X"]))

    private func makeSettings() throws -> DiggerSettings {
        let suiteName = "AIDiggerPolicyServiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return DiggerSettings(defaults: defaults)
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIDiggerPolicyServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeService(directory: URL?, settings: DiggerSettings) -> AIDiggerPolicyService {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return AIDiggerPolicyService(directory: directory, settings: settings, saveDelay: .seconds(3600), now: { now })
    }

    @Test("DiggerSettings defaults to auto and not paused, and persists changes")
    func settingsDefaults() throws {
        let suiteName = "AIDiggerPolicyServiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = DiggerSettings(defaults: defaults)
        #expect(settings.aiDiggerAutonomy == .auto)
        #expect(settings.aiDiggerPaused == false)
        settings.aiDiggerAutonomy = .confirm
        settings.aiDiggerPaused = true
        let reloaded = DiggerSettings(defaults: defaults)
        #expect(reloaded.aiDiggerAutonomy == .confirm)
        #expect(reloaded.aiDiggerPaused)
    }

    @Test("Persistence is off under unit tests by default")
    func noDefaultPersistenceInTests() {
        #expect(AIDiggerPolicyService.defaultDirectory == nil)
    }

    @Test("Loads, evaluates, records and persists through a temporary file")
    func persistsThroughTemporaryFile() async throws {
        let directory = try self.makeDirectory()
        let settings = try self.makeSettings()
        let service = self.makeService(directory: directory, settings: settings)

        let state = await service.load(accountKey: "ytm:abc")
        #expect(state.configuration.autonomy == .auto)
        #expect(await service.evaluate(Self.like, accountKey: "ytm:abc", origin: "ollama") == .allow)
        let undo = try #require(await service.record(Self.like, accountKey: "ytm:abc", origin: "ollama"))
        #expect(undo.inverse == .unlikeTrack)
        #expect(await service.evaluate(Self.like, accountKey: "ytm:abc", origin: "ollama") == .deny(.alreadyDoneToday))
        #expect(await service.pendingUndo(accountKey: "ytm:abc").map(\.id) == [undo.id])
        #expect(service.states["ytm:abc"]?.audit.count == 3)
        await service.flush()

        let restarted = self.makeService(directory: directory, settings: settings)
        let reloaded = await restarted.load(accountKey: "ytm:abc")
        #expect(reloaded.audit.count == 3)
        #expect(await restarted.evaluate(Self.like, accountKey: "ytm:abc", origin: "ollama") == .deny(.alreadyDoneToday))

        await restarted.markUndone(undo.id, accountKey: "ytm:abc")
        #expect(await restarted.pendingUndo(accountKey: "ytm:abc").isEmpty)
        #expect(restarted.states["ytm:abc"]?.vetoes.isVetoed(target: "UfjeNYKL95o") == true)
    }

    @Test("Two account keys keep separate state and files")
    func separateAccounts() async throws {
        let directory = try self.makeDirectory()
        let service = try self.makeService(directory: directory, settings: self.makeSettings())
        await service.record(Self.like, accountKey: "ytm:one", origin: "ollama")
        #expect(await service.evaluate(Self.like, accountKey: "ytm:two", origin: "ollama") == .allow)
        #expect(await service.evaluate(Self.like, accountKey: "ytm:one", origin: "ollama") == .deny(.alreadyDoneToday))
        await service.flush()
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(Set(names) == [AIDiggerPolicyStore.fileName(for: "ytm:one"), AIDiggerPolicyStore.fileName(for: "ytm:two")])
    }

    @Test("Pause denies every write until resume, and follows the settings")
    func pauseAndResume() async throws {
        let settings = try self.makeSettings()
        let service = self.makeService(directory: nil, settings: settings)
        await service.load(accountKey: "bandcamp:1")
        await service.pause()
        #expect(service.isPaused)
        #expect(settings.aiDiggerPaused)
        #expect(service.states["bandcamp:1"]?.configuration.isPaused == true)
        #expect(service.configuration(for: "bandcamp:1").isPaused)
        let wishlist = AIDiggerActionRequest(kind: .bandcampWishlistAdd, target: "https://dj-fex.bandcamp.com/track/amor")
        #expect(await service.evaluate(wishlist, accountKey: "bandcamp:1", origin: "watch") == .deny(.paused))
        await service.resume()
        #expect(!settings.aiDiggerPaused)
        #expect(await service.evaluate(wishlist, accountKey: "bandcamp:1", origin: "watch") == .allow)

        settings.aiDiggerAutonomy = .confirm
        #expect(await service.evaluate(wishlist, accountKey: "bandcamp:1", origin: "watch") == .deny(.confirmationRequired))
        #expect(await service.evaluate(wishlist, accountKey: "bandcamp:1", origin: "user", confirmedByUser: true) == .allow)
    }
}
