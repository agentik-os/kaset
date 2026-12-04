import Foundation
import Testing
@testable import Kaset

@Suite("Settings toggles persist", .serialized, .tags(.service))
@MainActor
struct SettingsControlPersistenceTests {
    private func roundTrip(_ keyPath: ReferenceWritableKeyPath<SettingsManager, Bool>, key: String) throws {
        let suiteName = "SettingsControlPersistenceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = SettingsManager(defaults: defaults)
        let flipped = !manager[keyPath: keyPath]
        manager[keyPath: keyPath] = flipped

        #expect(defaults.object(forKey: key) as? Bool == flipped)
        #expect(SettingsManager(defaults: defaults)[keyPath: keyPath] == flipped)

        manager[keyPath: keyPath] = !flipped
        #expect(defaults.object(forKey: key) as? Bool == !flipped)
        #expect(SettingsManager(defaults: defaults)[keyPath: keyPath] == !flipped)
    }

    @Test("Now Playing notifications toggle persists and reloads")
    func nowPlayingNotificationsToggle() throws {
        try self.roundTrip(\.showNowPlayingNotifications, key: SettingsManager.Keys.showNowPlayingNotifications)
    }

    @Test("Haptic Feedback toggle persists and reloads")
    func hapticFeedbackToggle() throws {
        try self.roundTrip(\.hapticFeedbackEnabled, key: SettingsManager.Keys.hapticFeedbackEnabled)
    }

    @Test("Icons-only source switcher toggle persists and reloads")
    func iconsOnlyToggle() throws {
        try self.roundTrip(\.sourceToggleIconsOnly, key: SettingsManager.Keys.sourceToggleIconsOnly)
    }

    @Test("Synced Lyrics toggle persists and reloads")
    func syncedLyricsToggle() throws {
        try self.roundTrip(\.syncedLyricsEnabled, key: SettingsManager.Keys.syncedLyricsEnabled)
    }

    @Test("Romanize Lyrics toggle persists and reloads")
    func romanizationToggle() throws {
        try self.roundTrip(\.romanizationEnabled, key: SettingsManager.Keys.romanizationEnabled)
    }

    @Test("Smart Shuffle toggle persists and reloads")
    func smartShuffleToggle() throws {
        try self.roundTrip(\.smartShuffleEnabled, key: SettingsManager.Keys.smartShuffleEnabled)
    }

    @Test("Ambient backdrop toggle persists and reloads")
    func ambientBackdropToggle() throws {
        try self.roundTrip(\.ambientBackdropEnabled, key: SettingsManager.Keys.ambientBackdropEnabled)
    }

    @Test("Swipe to Go Back toggle persists and reloads")
    func swipeToGoBackToggle() throws {
        try self.roundTrip(\.swipeToGoBackEnabled, key: SettingsManager.Keys.swipeToGoBackEnabled)
    }
}
