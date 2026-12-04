import Foundation
import Observation

@MainActor
@Observable
final class VinylFinderPresenter {
    static let shared = VinylFinderPresenter()

    var query: VinylQuery?

    func present(_ query: VinylQuery) {
        self.query = query
    }
}

@MainActor
@Observable
final class VinylFinderModel {
    enum ShopState: Equatable {
        case loading
        case offers([VinylShopOffer])
        case noMatch
        case linkOnly
    }

    var artist: String
    var title: String
    private(set) var pressings: [DiscogsPressing] = []
    private(set) var discogsError: String?
    private(set) var isLoadingDiscogs = false
    private(set) var shopStates: [VinylShop: ShopState] = [:]
    private(set) var searchedQuery: VinylQuery?

    @ObservationIgnored private var runID = 0
    @ObservationIgnored let origin: VinylQuery

    init(query: VinylQuery) {
        self.artist = query.artist
        self.title = query.title
        self.origin = query
    }

    func versionCheckRequest(pinnedCandidateID: Int? = nil) -> VersionCheckRequest {
        VersionCheckRequest(vinylQuery: self.origin, editedArtist: self.artist, editedTitle: self.title, pinnedCandidateID: pinnedCandidateID)
    }

    var query: VinylQuery {
        VinylQuery(artist: self.artist, title: self.title)
    }

    var currency: String {
        UserDefaults.standard.string(forKey: VinylSettings.currencyKey) ?? VinylSettings.defaultCurrency
    }

    func search() async {
        let query = self.query
        guard !query.isEmpty else { return }
        self.runID += 1
        let runID = self.runID
        self.searchedQuery = query
        self.pressings = []
        self.discogsError = nil
        self.isLoadingDiscogs = true
        self.shopStates = Dictionary(uniqueKeysWithValues: VinylShop.allCases.map { shop in
            (shop, VinylShopClient.supports(shop) ? .loading : .linkOnly)
        })

        async let discogs: Void = self.loadDiscogs(query, runID: runID)
        async let shops: Void = self.loadShops(query, runID: runID)
        _ = await (discogs, shops)
    }

    private func loadDiscogs(_ query: VinylQuery, runID: Int) async {
        do {
            let pressings = try await DiscogsClient.shared.vinylPressings(
                for: query,
                token: DiscogsTokenStore.shared.token,
                currency: self.currency
            )
            guard runID == self.runID else { return }
            self.pressings = pressings
        } catch {
            guard runID == self.runID else { return }
            self.discogsError = error.localizedDescription
        }
        self.isLoadingDiscogs = false
    }

    private func loadShops(_ query: VinylQuery, runID: Int) async {
        await withTaskGroup(of: (VinylShop, [VinylShopOffer]?).self) { group in
            for shop in VinylShop.allCases where VinylShopClient.supports(shop) {
                group.addTask {
                    await (shop, VinylShopClient.shared.offers(from: shop, for: query))
                }
            }
            for await (shop, offers) in group {
                guard runID == self.runID else { continue }
                self.shopStates[shop] = offers.map { $0.isEmpty ? .noMatch : .offers($0) } ?? .linkOnly
            }
        }
    }
}

enum VinylSettings {
    static let currencyKey = "vinylFinderCurrency"
    static let defaultCurrency = "EUR"
    static let currencies = ["EUR", "GBP", "USD", "CAD", "AUD", "JPY", "CHF"]
}
