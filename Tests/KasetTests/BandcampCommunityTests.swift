import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp community feeds")
struct BandcampCommunityTests {
    private static func row(_ id: Int, _ title: String, date: String) -> [String: Any] {
        [
            "item_title": title, "item_url": "https://label.bandcamp.com/album/\(id)", "tralbum_type": "a",
            "tralbum_id": id, "band_name": "Artist", "purchased": date, "added": date,
        ]
    }

    @Test("Activities merge per release, count fans and drop what you already own")
    func merge() {
        let alice = BandcampCommunityAggregator.activities(
            from: ["items": [Self.row(1, "One", date: "01 Dec 2026 10:00:00 GMT"), Self.row(2, "Two", date: "02 Dec 2026 10:00:00 GMT")]],
            kind: .purchases,
            fan: "alice"
        )
        let bob = BandcampCommunityAggregator.activities(
            from: ["items": [Self.row(1, "One", date: "03 Dec 2026 10:00:00 GMT"), Self.row(3, "Three", date: "01 Nov 2026 10:00:00 GMT")]],
            kind: .purchases,
            fan: "bob"
        )
        #expect(alice.count == 2)
        let entries = BandcampCommunityAggregator.merge(alice + bob, excluding: ["a3"])
        #expect(entries.map(\.item.title) == ["One", "Two"])
        #expect(entries.first?.fans == ["alice", "bob"])
        #expect(entries.first?.card(kind: .purchases).subtitle?.contains("alice +1") == true)
    }
}
