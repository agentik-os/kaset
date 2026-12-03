import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp listening log", .serialized)
@MainActor
struct BandcampListeningLogTests {
    private static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kaset-log-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("listening-log.json")
    }

    private static let albumURL = URL(string: "https://deepjungle.bandcamp.com/album/dat132") ?? URL(fileURLWithPath: "/")

    @Test("A release is heard by key or by URL")
    func heardByKeyOrURL() {
        let log = BandcampListeningLog(fileURL: nil)
        log.setHeard(true, key: "a1", url: Self.albumURL)
        #expect(log.isHeard(key: "a1", url: nil))
        #expect(log.isHeard(key: nil, url: URL(string: "https://DeepJungle.bandcamp.com/album/dat132/")))
        log.setHeard(false, key: "a1", url: Self.albumURL)
        #expect(!log.isHeard(key: "a1", url: Self.albumURL))
    }

    @Test("Thirty seconds of play marks the registered release")
    func autoHeard() {
        let log = BandcampListeningLog(fileURL: nil)
        log.register([BandcampReleaseRef(key: "a1", url: Self.albumURL)])
        log.noteProgress(trackID: "t1", albumURL: Self.albumURL, progress: 29, duration: 300)
        #expect(!log.isHeard(key: "a1", url: nil))
        log.noteProgress(trackID: "t1", albumURL: Self.albumURL, progress: 30, duration: 300)
        #expect(log.isHeard(key: "a1", url: nil))
    }

    @Test("A short track counts once it plays to its end")
    func shortTrack() {
        let log = BandcampListeningLog(fileURL: nil)
        log.noteProgress(trackID: "t1", albumURL: Self.albumURL, progress: 19.5, duration: 20)
        #expect(log.isHeard(key: nil, url: Self.albumURL))
    }

    @Test("Marking returns only the releases that changed")
    func changedRefs() {
        let log = BandcampListeningLog(fileURL: nil)
        log.setHeard(true, key: "a1", url: nil)
        let changed = log.setHeard(true, refs: [
            BandcampReleaseRef(key: "a1", url: nil),
            BandcampReleaseRef(key: "a2", url: nil),
        ])
        #expect(changed.map(\.key) == ["a2"])
        #expect(log.setHeard(false, refs: changed).map(\.key) == ["a2"])
        #expect(!log.isHeard(key: "a2", url: nil))
    }

    @Test("The log keeps at most twenty thousand entries, dropping the oldest")
    func capacity() {
        let log = BandcampListeningLog(fileURL: nil)
        let start = Date(timeIntervalSince1970: 1_000_000)
        let refs = (0 ... BandcampListeningLog.capacity).map { BandcampReleaseRef(key: "a\($0)", url: nil) }
        log.setHeard(true, refs: Array(refs.prefix(1)), at: start)
        log.setHeard(true, refs: Array(refs.dropFirst()), at: start.addingTimeInterval(10))
        #expect(log.entries.count == BandcampListeningLog.capacity)
        #expect(!log.isHeard(key: "a0", url: nil))
        #expect(log.isHeard(key: "a1", url: nil))
    }

    @Test("The log is saved and read back")
    func persistence() throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let log = BandcampListeningLog(fileURL: file, debounce: .seconds(30))
        log.setHeard(true, key: "a1", url: Self.albumURL)
        log.flush()
        let reopened = BandcampListeningLog(fileURL: file)
        #expect(reopened.isHeard(key: "a1", url: nil))
        #expect(reopened.isHeard(key: nil, url: Self.albumURL))
    }
}
