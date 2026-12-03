import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp purchase downloads")
struct BandcampDownloadTests {
    @Test("Collection pages map each purchase to its download page")
    func redownloadURLs() {
        let json: [String: Any] = [
            "items": [
                ["tralbum_id": 111, "tralbum_type": "a", "sale_item_type": "p", "sale_item_id": 9001],
                ["tralbum_id": 222, "tralbum_type": "t", "sale_item_type": "r", "sale_item_id": 9002],
            ],
            "redownload_urls": [
                "p9001": "https://bandcamp.com/download?from=collection&payment_id=9001&sig=REDACTED&sitem_id=1",
                "r9002": "https://bandcamp.com/download?from=collection&payment_id=9002&sig=REDACTED&sitem_id=2",
            ],
        ]
        let urls = BandcampDownloadParser.redownloadURLs(json)
        #expect(urls["a111"]?.absoluteString.contains("payment_id=9001") == true)
        #expect(urls["t222"]?.absoluteString.contains("payment_id=9002") == true)
    }

    @Test("The download page lists formats, lossless first")
    func formats() {
        let blob = #"{"download_items":[{"title":"Heike","downloads":{"mp3-320":{"url":"https://p4.bcbits.com/download/album/abc/mp3-320/1?id=1&sig=REDACTED","size_mb":"80.1MB"},"flac":{"url":"https://p4.bcbits.com/download/album/abc/flac/1?id=1&sig=REDACTED","size_mb":"240MB"},"vorbis":{"url":"https://p4.bcbits.com/download/album/abc/vorbis/1","size_mb":"60MB"}}}]}"#
        let escaped = blob.replacingOccurrences(of: "\"", with: "&quot;")
        let html = "<div id=\"pagedata\" data-blob=\"\(escaped)\"></div>"
        let formats = BandcampDownloadParser.formats(fromDownloadPageHTML: html)
        #expect(formats.map(\.id) == ["flac", "mp3-320", "vorbis"])
        #expect(formats.first?.displayName == "FLAC")
        #expect(formats.first?.isLossless == true)
        #expect(formats.first?.sizeText == "240MB")
    }

    @Test("Download links become status links, and a ready status gives the file")
    func status() throws {
        let link = try #require(URL(string: "https://p4.bcbits.com/download/album/abc/flac/1?id=1&sig=REDACTED"))
        let status = try #require(BandcampDownloadParser.statusURL(for: link))
        #expect(status.path.contains("/statdownload/"))
        #expect(status.query?.contains(".vrs=1") == true)
        let ready = BandcampDownloadParser.readyURL(fromStatus: Data(#"{"result":"ok","download_url":"//p4.bcbits.com/download/album/abc/flac/1?ready=1"}"#.utf8))
        #expect(ready?.absoluteString == "https://p4.bcbits.com/download/album/abc/flac/1?ready=1")
        #expect(BandcampDownloadParser.readyURL(fromStatus: Data(#"{"result":"err"}"#.utf8)) == nil)
        #expect(BandcampDownloadParser.safeFileName("A/B: C?") == "A-B- C-")
    }
}
