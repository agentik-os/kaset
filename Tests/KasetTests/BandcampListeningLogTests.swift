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

    private static func play(
        _ log: BandcampListeningLog,
        track: String = "t1",
        from start: Double,
        to end: Double,
        duration: Double = 300,
        isPlaying: Bool = true
    ) {
        var position = start
        while position <= end {
            log.noteProgress(trackID: track, albumURL: Self.albumURL, progress: position, duration: duration, isPlaying: isPlaying)
            position += 0.5
        }
    }

    @Test("Thirty seconds of play marks the registered release")
    func autoHeard() {
        let log = BandcampListeningLog(fileURL: nil)
        log.register([BandcampReleaseRef(key: "a1", url: Self.albumURL)])
        Self.play(log, from: 0, to: 29.5)
        #expect(!log.isHeard(key: "a1", url: nil))
        Self.play(log, from: 30, to: 30.5)
        #expect(log.isHeard(key: "a1", url: nil))
    }

    @Test("Seeking past thirty seconds does not count as listening")
    func seekIsNotListening() {
        let log = BandcampListeningLog(fileURL: nil)
        log.noteProgress(trackID: "t1", albumURL: Self.albumURL, progress: 0, duration: 300)
        log.noteProgress(trackID: "t1", albumURL: Self.albumURL, progress: 120, duration: 300)
        Self.play(log, from: 120.5, to: 140)
        #expect(!log.isHeard(key: nil, url: Self.albumURL))
        Self.play(log, from: 140.5, to: 151)
        #expect(log.isHeard(key: nil, url: Self.albumURL))
    }

    @Test("Paused progress and a new track reset nothing they should not")
    func pausedAndTrackChange() {
        let log = BandcampListeningLog(fileURL: nil)
        Self.play(log, from: 0, to: 40, isPlaying: false)
        #expect(!log.isHeard(key: nil, url: Self.albumURL))
        Self.play(log, from: 0, to: 20)
        Self.play(log, track: "t2", from: 0, to: 20)
        #expect(!log.isHeard(key: nil, url: Self.albumURL))
    }

    @Test("A short track counts once it plays to its end")
    func shortTrack() {
        let log = BandcampListeningLog(fileURL: nil)
        Self.play(log, from: 0, to: 19.5, duration: 20)
        #expect(log.isHeard(key: nil, url: Self.albumURL))
    }

    @Test("A log written before a field was added still loads")
    func tolerantDecoding() throws {
        let file = Self.temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"entries":{"a1":0}}"#.utf8).write(to: file)
        let log = BandcampListeningLog(fileURL: file)
        #expect(log.isHeard(key: "a1", url: nil))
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
