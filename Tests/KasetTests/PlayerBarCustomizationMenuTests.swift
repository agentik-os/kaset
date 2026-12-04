import Foundation
import SwiftUI
import Testing
@testable import Kaset

@Suite("Player bar customization menu", .serialized)
@MainActor
struct PlayerBarCustomizationMenuTests {
    private struct Isolated {
        let defaults: UserDefaults
        let suiteName: String
        let manager: SettingsManager

        @MainActor
        func reloaded() -> SettingsManager {
            SettingsManager(defaults: self.defaults, applyLocalization: { _ in })
        }
    }

    private func makeIsolated() throws -> Isolated {
        let suiteName = "PlayerBarCustomizationMenuTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return Isolated(defaults: defaults, suiteName: suiteName, manager: SettingsManager(defaults: defaults, applyLocalization: { _ in }))
    }

    @Test("Each Music player bar toggle hides and shows its control, and the choice persists", arguments: PlayerBarControl.allCases)
    func musicToggle(_ control: PlayerBarControl) throws {
        let isolated = try self.makeIsolated()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.suiteName) }
        let manager = isolated.manager
        var hidden: [PlayerBarControl] = []
        let menu = PlayerBarCustomizationMenu(
            hiddenControls: Binding(get: { manager.hiddenPlayerBarControls }, set: { manager.hiddenPlayerBarControls = $0 }),
            onHide: { hidden.append($0) }
        )
        let toggle = menu.visibilityBinding(for: control)
        #expect(toggle.wrappedValue)

        toggle.wrappedValue = false

        #expect(!toggle.wrappedValue)
        #expect(hidden == [control])
        #expect(isolated.reloaded().hiddenPlayerBarControls == [control])

        toggle.wrappedValue = true

        #expect(toggle.wrappedValue)
        #expect(isolated.reloaded().hiddenPlayerBarControls.isEmpty)
    }

    @Test("Each YouTube player bar toggle hides and shows its control, and the choice persists", arguments: YouTubePlayerBarControl.allCases)
    func youtubeToggle(_ control: YouTubePlayerBarControl) throws {
        let isolated = try self.makeIsolated()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.suiteName) }
        let manager = isolated.manager
        var hidden: [YouTubePlayerBarControl] = []
        let menu = PlayerBarCustomizationMenu(
            hiddenControls: Binding(get: { manager.hiddenYouTubePlayerBarControls }, set: { manager.hiddenYouTubePlayerBarControls = $0 }),
            onHide: { hidden.append($0) }
        )
        let toggle = menu.visibilityBinding(for: control)
        #expect(toggle.wrappedValue)

        toggle.wrappedValue = false

        #expect(hidden == [control])
        #expect(isolated.reloaded().hiddenYouTubePlayerBarControls == [control])

        toggle.wrappedValue = true

        #expect(isolated.reloaded().hiddenYouTubePlayerBarControls.isEmpty)
    }

    @Test("Show All Controls brings back every hidden control in both bars")
    func showAll() throws {
        let isolated = try self.makeIsolated()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.suiteName) }
        let manager = isolated.manager
        manager.hiddenPlayerBarControls = Set(PlayerBarControl.allCases)
        manager.hiddenYouTubePlayerBarControls = Set(YouTubePlayerBarControl.allCases)

        PlayerBarCustomizationMenu(
            hiddenControls: Binding(get: { manager.hiddenPlayerBarControls }, set: { manager.hiddenPlayerBarControls = $0 })
        ).showAll()
        PlayerBarCustomizationMenu(
            hiddenControls: Binding(get: { manager.hiddenYouTubePlayerBarControls }, set: { manager.hiddenYouTubePlayerBarControls = $0 })
        ).showAll()

        let reloaded = isolated.reloaded()
        #expect(reloaded.hiddenPlayerBarControls.isEmpty)
        #expect(reloaded.hiddenYouTubePlayerBarControls.isEmpty)
    }
}
