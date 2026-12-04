import Foundation
import Testing
@testable import Kaset

@Suite("Scene routes", .tags(.model))
struct SceneRouteTests {
    @Test("A similar label opens the label page with its Discogs id (synthetic data)")
    func similarLabel() {
        let item = SceneSimilarItem(kind: .label, name: "Synthetic Label", discogsID: 5, reasons: [])
        #expect(SceneRoute(similar: item) == .label(SceneLabelRef(name: "Synthetic Label", discogsID: 5)))
    }

    @Test("A similar artist opens the artist page and keeps the label id out (synthetic data)")
    func similarArtist() {
        let item = SceneSimilarItem(kind: .artist, name: "Synthetic Artist", discogsID: 7, raSlug: "synthetic-artist", reasons: [])
        guard case let .artist(ref) = SceneRoute(similar: item) else {
            Issue.record("Expected an artist route")
            return
        }
        #expect(ref.name == "Synthetic Artist")
        #expect(ref.discogsID == 7)
        #expect(ref.raSlug == "synthetic-artist")
    }

    @Test("Routes to different labels stay distinct in a navigation path")
    func labelIdentity() {
        let first = SceneRoute.label(SceneLabelRef(name: "Synthetic Label", discogsID: 1))
        let second = SceneRoute.label(SceneLabelRef(name: "Synthetic Label", discogsID: 2))
        #expect(first != second)
        #expect(Set([first, second, first]).count == 2)
    }
}
