import DiggerKit
import Foundation

@available(macOS 26.0, *)
extension CommandBarParseResult {
    init(json: AICommandJSON) throws {
        guard let action = CommandBarAction(rawValue: json.action.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AIProviderError.invalidResponse
        }
        self.init(
            action: action,
            subject: json.subject,
            shuffleScope: json.shuffleScope,
            artist: json.artist,
            genre: json.genre,
            mood: json.mood,
            era: json.era,
            version: json.version,
            activity: json.activity
        )
    }
}

@available(macOS 26.0, *)
extension QueueAnalysisSummary {
    init(json: AIQueueJSON) {
        self.init(opening: json.opening, vibe: json.vibe, highlights: json.highlights, summary: json.summary)
    }
}

@available(macOS 26.0, *)
extension LyricsSummary {
    init(json: AILyricsJSON) {
        self.init(themes: json.themes, mood: json.mood, explanation: json.explanation)
    }
}

@available(macOS 26.0, *)
extension PlaylistChanges {
    init(json: AIPlaylistJSON, shownTrackIDs: [String], trackIDs: [String]) {
        let restricted = json.restricted(shown: shownTrackIDs, all: trackIDs)
        self.init(removals: restricted.removals, reorderedIds: restricted.reorderedIds, reasoning: restricted.reasoning)
    }
}

@available(macOS 26.0, *)
extension CommandBarViewModel.AIClient {
    @MainActor
    static func provider() -> Self {
        self.provider(service: .shared)
    }

    @MainActor
    static func provider(service: AIProviderService) -> Self {
        Self(
            refreshAvailability: {
                Task { @MainActor in
                    await service.refreshIfStale()
                }
            },
            isAvailable: {
                service.isAvailable
            },
            supportsCurrentLocale: {
                true
            },
            prewarm: { _ in },
            resolveCommand: { query, instructions in
                let json = try await service.generate(
                    AICommandJSON.self,
                    feature: .commandBar,
                    instructions: instructions,
                    prompt: query
                )
                return try CommandBarParseResult(json: json)
            },
            describeQueue: { prompt, instructions, _ in
                let json = try await service.generate(
                    AIQueueJSON.self,
                    feature: .queueAnalysis,
                    instructions: instructions,
                    prompt: prompt
                )
                return QueueAnalysisSummary(json: json)
            },
            fittedQueueLineCount: { lines, _, _, _ in
                lines.count
            }
        )
    }
}

enum AIFeatureLimits {
    static let lyricsCharacters = 12000
    static let playlistTracks = 100
    static let refineRequestCharacters = 1000
}
