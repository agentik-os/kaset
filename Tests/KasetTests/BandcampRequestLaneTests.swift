import Foundation
import Testing

@Suite("Bandcamp request lanes in the sources")
struct BandcampRequestLaneTests {
    private struct PlayPath {
        let file: String
        let marker: String
        let lines: Int
    }

    private static let background = "BandcampRequestLimiter.$isBackground.withValue(true)"
    private static let interactive = "BandcampRequestLimiter.$isInteractive.withValue(true"

    private static var sourcesRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Kaset")
    }

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: self.sourcesRoot.appendingPathComponent(path), encoding: .utf8)
    }

    private static func body(of marker: String, in source: String, lines: Int = 12) -> String {
        guard let range = source.range(of: marker) else { return "" }
        return source[range.lowerBound...].split(separator: "\n", omittingEmptySubsequences: false)
            .prefix(lines).joined(separator: "\n")
    }

    @Test("For you scans run in the background lane")
    func forYouScansAreBackground() throws {
        let source = try Self.source("ViewModels/Bandcamp/BandcampForYouModel.swift")
        for marker in ["self.loadTask = Task {", "self.enrichTask = Task {", "self.lazyTasks[id] = Task {", "self.collectionTask = Task {"] {
            #expect(Self.body(of: marker, in: source, lines: 3).contains(Self.background), "\(marker) is not in the background lane")
        }
    }

    @Test("The follow scan (Influence) and Community run in the background lane")
    func influenceAndCommunityAreBackground() throws {
        let influence = try Self.source("ViewModels/Digging/BandcampInfluenceModel.swift")
        #expect(Self.body(of: "private func start(fan: BandcampFan", in: influence, lines: 30).contains(Self.background))
        let community = try Self.source("Services/Bandcamp/BandcampCommunityService.swift")
        #expect(Self.body(of: "func load(_ kind: BandcampCommunityKind", in: community, lines: 4).contains(Self.background))
    }

    @Test("Every play path that fetches an album page uses the interactive lane")
    func playPathsAreInteractive() throws {
        let paths: [PlayPath] = [
            PlayPath(file: "Views/Bandcamp/BandcampContentView.swift", marker: "private func playRelease() async {", lines: 12),
            PlayPath(file: "ViewModels/Bandcamp/BandcampForYouModel.swift", marker: "func playRelease(_ pick: BandcampForYouPick) async {", lines: 8),
            PlayPath(file: "ViewModels/Digging/DiggingPlayback.swift", marker: "case let .bandcamp(albumURL, trackTitle, position):", lines: 4),
            PlayPath(file: "ViewModels/Digging/BandcampInfluenceModel.swift", marker: "func preview(_ candidate: BandcampInfluenceCandidate) async {", lines: 16),
            PlayPath(file: "Services/Digger/DiggerToolbox+Bandcamp.swift", marker: "func playBandcamp(_ url: URL, track: Int?)", lines: 4),
            PlayPath(file: "ViewModels/Bandcamp/BandcampReleaseQueueBuilder.swift", marker: "static func fetchFromBandcamp(", lines: 6),
            PlayPath(file: "Services/Bandcamp/BandcampPlayerService.swift", marker: "static func refetchFromBandcamp(", lines: 4),
        ]
        for path in paths {
            let source = try Self.source(path.file)
            let body = Self.body(of: path.marker, in: source, lines: path.lines)
            #expect(!body.isEmpty, "\(path.marker) not found in \(path.file)")
            #expect(body.contains(Self.interactive) || body.contains("$isInteractive.withValue(interactive)"), "\(path.file) play path is not interactive")
        }
        let find = try Self.source("ViewModels/Digging/DiggingPlayback.swift")
        #expect(find.contains("DigBandcampAlbumCache.shared.album(at: albumURL, bypassingCooldown: true)"))
    }
}
