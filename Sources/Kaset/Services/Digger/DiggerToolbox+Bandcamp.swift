import DiggerKit
import Foundation

extension DiggerToolbox {
    func bandcampSearch(query: String, kind: DiggerSearchKind, limit: Int) async throws -> DiggerReleaseList {
        let items = try await BandcampClient.shared.search(query)
        let filtered = items.filter { item in
            switch kind {
            case .any: item.kind != .fan
            case .album: item.kind == .album
            case .track: item.kind == .track
            case .artist: item.kind == .band
            case .label: item.kind == .label
            }
        }
        return DiggerReleaseList(query: query, releases: filtered.prefix(limit).map(Self.release(from:)))
    }

    func bandcampRelease(_ url: URL) async throws -> DiggerReleaseDetail {
        let album = try await BandcampClient.shared.album(at: url)
        return Self.detail(from: album)
    }

    func bandcampArtist(_ url: URL, limit: Int) async throws -> DiggerArtist {
        let band = try await BandcampClient.shared.band(at: url)
        return DiggerArtist(
            name: band.name,
            url: band.url.absoluteString,
            imageURL: band.imageURL?.absoluteString,
            location: band.location,
            releases: band.releases.prefix(limit).map(Self.release(from:))
        )
    }

    func bandcampSimilar(_ url: URL?) async throws -> DiggerSimilar {
        let seed: URL
        if let url {
            seed = url
        } else if let current = self.context.currentBandcampRelease() {
            seed = try DiggerBandcampURL.validate(current.absoluteString)
        } else {
            throw DiggerToolError(
                code: DiggerToolError.Code.nothingPlaying,
                message: "Give a Bandcamp release URL, or play or open a Bandcamp release first."
            )
        }
        guard DiggerBandcampURL.isRelease(seed) else {
            throw DiggerToolError.invalidArgument("url", "similar needs an album or track URL.")
        }
        let album = try await BandcampClient.shared.album(at: seed)
        let recommendations = album.recommendations
        let excluded = Set([seed.host()?.lowercased(), album.bandURL?.host()?.lowercased()].compactMap(\.self))
        let sellers = BandcampRecommendationsParser.similarSellers(
            from: recommendations,
            excludingHosts: excluded,
            limit: DiggerTool.maxResults
        )
        return DiggerSimilar(
            seed: album.url.absoluteString,
            releases: recommendations.prefix(DiggerTool.maxResults).map { recommendation in
                var release = Self.release(from: recommendation.item)
                release.supportersText = recommendation.supportersText
                release.comment = recommendation.comment
                return release
            },
            artistsAndLabels: sellers.map { seller in
                var release = Self.release(from: seller.item)
                release.occurrences = seller.occurrences
                return release
            }
        )
    }

    func bandcampDiscover(
        tag: String?,
        format: DiggerDiscoverFormat,
        slice: DiggerDiscoverSlice,
        limit: Int
    ) async throws -> DiggerReleaseList {
        let bandcampFormat: BandcampFormat = switch format {
        case .all: .all
        case .vinyl: .vinyl
        case .cd: .cd
        case .cassette: .cassette
        }
        let bandcampSlice: BandcampDiscoverSlice = slice == .new ? .new : .top
        let page = try await BandcampClient.shared.discover(tag: tag, format: bandcampFormat, slice: bandcampSlice)
        return DiggerReleaseList(query: tag, releases: page.items.prefix(limit).map(Self.release(from:)))
    }

    func playBandcamp(_ url: URL, track: Int?) async throws -> DiggerActionResult {
        let album = try await BandcampRequestLimiter.$isInteractive.withValue(true) {
            try await DigBandcampAlbumCache.shared.album(at: url, bypassingCooldown: true)
        }
        guard album.tracks.contains(where: \.isStreamable) else {
            throw DiggerToolError(code: DiggerToolError.Code.notFound, message: "Nothing on this release can be streamed.")
        }
        let isTrackPage = url.path.contains("/track/")
        let index = isTrackPage ? 0 : min(max((track ?? 1) - 1, 0), album.tracks.count - 1)
        BandcampPlayerService.shared.play(album.tracks, startingAt: index)
        let playing = BandcampPlayerService.shared.currentTrack
        return DiggerActionResult(
            status: "playing",
            title: playing?.title ?? album.title,
            artist: album.artist,
            url: album.url.absoluteString
        )
    }

    func findVinyl(artist: String?, title: String?) async throws -> DiggerVinyl {
        let query = try self.vinylQuery(artist: artist, title: title)
        let currency = UserDefaults.standard.string(forKey: VinylSettings.currencyKey) ?? VinylSettings.defaultCurrency
        let token = DiscogsTokenStore.shared.token

        async let discogs = Self.discogs(query, token: token, currency: currency)
        async let shops = Self.shops(query)
        let (discogsResult, shopResults) = await (discogs, shops)

        return DiggerVinyl(
            query: DiggerVinyl.Query(artist: query.artist, title: query.title),
            discogs: discogsResult,
            shops: shopResults,
            digital: DigitalStore.allCases.compactMap { store in
                store.searchURL(for: query.searchText).map {
                    DiggerVinyl.DigitalStore(store: store.displayName, searchURL: $0.absoluteString)
                }
            }
        )
    }

    nonisolated static func discogs(_ query: VinylQuery, token: String?, currency: String) async -> DiggerVinyl.Discogs {
        do {
            let pressings = try await DiscogsClient.shared.vinylPressings(for: query, token: token, currency: currency)
            return DiggerVinyl.Discogs(available: true, error: nil, pressings: pressings.prefix(10).map { pressing in
                DiggerVinyl.Pressing(
                    id: pressing.id,
                    title: pressing.title,
                    year: pressing.year,
                    country: pressing.country,
                    labels: pressing.labels,
                    catalogNumber: pressing.catalogNumber,
                    formats: pressing.formats,
                    lowestPrice: pressing.lowestPrice,
                    currency: pressing.currency,
                    forSale: pressing.forSaleCount,
                    url: pressing.pageURL.absoluteString,
                    marketplaceURL: pressing.marketplaceURL?.absoluteString
                )
            })
        } catch {
            return DiggerVinyl.Discogs(available: false, error: error.localizedDescription, pressings: [])
        }
    }

    nonisolated static func shops(_ query: VinylQuery) async -> [DiggerVinyl.Shop] {
        let offers = await withTaskGroup(of: (VinylShop, [VinylShopOffer]?).self) { group in
            for shop in VinylShop.allCases where VinylShopClient.supports(shop) {
                group.addTask {
                    await (shop, VinylShopClient.shared.offers(from: shop, for: query))
                }
            }
            var results: [VinylShop: [VinylShopOffer]?] = [:]
            for await (shop, offers) in group {
                results[shop] = offers
            }
            return results
        }
        return VinylShop.allCases.map { shop in
            let searchURL = shop.searchURL(for: query.searchText)?.absoluteString
            guard VinylShopClient.supports(shop), let found = offers[shop].flatMap(\.self) else {
                return DiggerVinyl.Shop(shop: shop.displayName, city: shop.city, status: .linkOnly, offers: [], searchURL: searchURL)
            }
            return DiggerVinyl.Shop(
                shop: shop.displayName,
                city: shop.city,
                status: found.isEmpty ? .noMatch : .offers,
                offers: found.prefix(DiggerTool.maxResults).map { offer in
                    DiggerVinyl.Offer(
                        title: offer.title,
                        artist: offer.artist,
                        label: offer.label,
                        catalogNumber: offer.catalogNumber,
                        format: offer.format,
                        price: offer.priceText,
                        inStock: offer.isInStock,
                        url: offer.url.absoluteString
                    )
                },
                searchURL: searchURL
            )
        }
    }

    static func release(from item: BandcampItem) -> DiggerRelease {
        let kind: DiggerReleaseKind = switch item.kind {
        case .album: .album
        case .track: .track
        case .band: .artist
        case .label: .label
        case .fan: .fan
        }
        return DiggerRelease(
            kind: kind,
            title: item.title,
            artist: item.artist,
            url: item.url.absoluteString,
            artURL: item.artURL?.absoluteString,
            subtitle: item.subtitle,
            format: item.physicalFormat
        )
    }

    static func detail(from album: BandcampAlbum) -> DiggerReleaseDetail {
        DiggerReleaseDetail(
            title: album.title,
            artist: album.artist,
            url: album.url.absoluteString,
            artURL: album.artURL?.absoluteString,
            releaseDate: album.releaseDate.map { $0.formatted(.iso8601.year().month().day()) },
            tags: album.tags,
            tracks: album.tracks.map { track in
                DiggerReleaseDetail.Track(
                    number: track.trackNumber,
                    title: track.title,
                    duration: track.duration,
                    streamable: track.isStreamable
                )
            },
            formats: album.packages.map { package in
                DiggerReleaseDetail.Format(
                    name: package.title.map { "\(package.typeName): \($0)" } ?? package.typeName,
                    price: package.priceText,
                    soldOut: package.isSoldOut
                )
            },
            digitalPrice: album.digitalPriceText,
            artistURL: album.bandURL?.absoluteString
        )
    }
}
