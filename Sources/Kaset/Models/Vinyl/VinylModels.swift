import Foundation

struct VinylQuery: Identifiable, Hashable, Sendable {
    var artist: String
    var title: String
    var label: String?
    var sourceURL: URL?
    var trackTitle: String?
    var rawTitle: String?
    var duration: TimeInterval?
    var versionSource: VersionCheckSource?
    var candidate: DigCaptureCandidate?
    var findID: UUID?

    var id: String {
        "\(self.artist)|\(self.title)|\(self.label ?? "")"
    }

    var searchText: String {
        [self.artist, self.title]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var isEmpty: Bool {
        self.searchText.isEmpty
    }
}

struct DiscogsPressing: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let year: String?
    let country: String?
    let labels: [String]
    let catalogNumber: String?
    let formats: [String]
    let thumbURL: URL?
    let pageURL: URL
    let have: Int?
    let want: Int?
    var lowestPrice: Double?
    var currency: String?
    var forSaleCount: Int?

    var marketplaceURL: URL? {
        URL(string: "https://www.discogs.com/sell/release/\(self.id)")
    }

    var lowestPriceText: String? {
        guard let lowestPrice, let currency else { return nil }
        return lowestPrice.formatted(.currency(code: currency))
    }

    var detailLine: String {
        [self.labels.first, self.catalogNumber, self.year, self.country]
            .compactMap { value in
                guard let value, !value.isEmpty, value != "none" else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}

enum VinylShop: String, CaseIterable, Identifiable, Hashable, Sendable {
    case juno
    case deejay
    case hhv
    case decks
    case hardwax
    case phonica
    case rushhour
    case clone

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .juno: "Juno Records"
        case .deejay: "Deejay.de"
        case .hhv: "HHV"
        case .decks: "Decks"
        case .hardwax: "Hard Wax"
        case .phonica: "Phonica"
        case .rushhour: "Rush Hour"
        case .clone: "Clone"
        }
    }

    var city: String {
        switch self {
        case .juno: "London"
        case .deejay: "Munich"
        case .hhv: "Berlin"
        case .decks: "Karlsruhe"
        case .hardwax: "Berlin"
        case .phonica: "London"
        case .rushhour: "Amsterdam"
        case .clone: "Rotterdam"
        }
    }

    func searchURL(for text: String) -> URL? {
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        let pathEncoded = text.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? text
        return switch self {
        case .juno: URL(string: "https://www.juno.co.uk/search/?q%5Ball%5D%5B%5D=\(encoded)&hide_digital=1")
        case .deejay: URL(string: "https://www.deejay.de/\(pathEncoded)")
        case .hhv: URL(string: "https://www.hhv.de/en/catalog/filter/search-S11?af=true&term=\(encoded)")
        case .decks: URL(string: "https://www.decks.de/decks/workfloor/search_db.php?such=\(encoded)&wosuch=all")
        case .hardwax: URL(string: "https://hardwax.com/?find=\(encoded)")
        case .phonica: URL(string: "https://www.phonicarecords.com/search/\(pathEncoded)")
        case .rushhour: URL(string: "https://www.rushhour.nl/search/\(pathEncoded)")
        case .clone: URL(string: "https://clone.nl/all/search?query=\(encoded)")
        }
    }
}

struct VinylShopOffer: Identifiable, Hashable, Sendable {
    let shop: VinylShop
    let title: String
    let artist: String?
    let label: String?
    let catalogNumber: String?
    let format: String?
    let priceText: String?
    let isInStock: Bool?
    let url: URL
    let artURL: URL?

    var id: String {
        "\(self.shop.rawValue)|\(self.url.absoluteString)"
    }
}

enum DigitalStore: String, CaseIterable, Identifiable, Sendable {
    case bandcamp
    case beatport
    case junoDownload
    case traxsource

    var id: String {
        self.rawValue
    }

    var displayName: String {
        switch self {
        case .bandcamp: "Bandcamp"
        case .beatport: "Beatport"
        case .junoDownload: "Juno Download"
        case .traxsource: "Traxsource"
        }
    }

    func searchURL(for text: String) -> URL? {
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        return switch self {
        case .bandcamp: URL(string: "https://bandcamp.com/search?q=\(encoded)")
        case .beatport: URL(string: "https://www.beatport.com/search?q=\(encoded)")
        case .junoDownload: URL(string: "https://www.junodownload.com/search/?q%5Ball%5D%5B%5D=\(encoded)")
        case .traxsource: URL(string: "https://www.traxsource.com/search?term=\(encoded)")
        }
    }
}
