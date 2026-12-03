import SwiftUI

struct VinylFinderView: View {
    @State private var model: VinylFinderModel
    @State private var tokenStore = DiscogsTokenStore.shared
    @State private var versionCheck: VersionCheckSession?
    @State private var pendingWant: PendingWant?
    @AppStorage(DiscogsWantlistSettings.enabledKey) private var wantlistEnabled = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private struct PendingWant: Identifiable {
        let pressing: DiscogsPressing
        let old: DigPinnedRelease

        var id: Int {
            self.pressing.id
        }
    }

    init(query: VinylQuery) {
        self._model = State(initialValue: VinylFinderModel(query: query))
    }

    var body: some View {
        VStack(spacing: 0) {
            self.header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    self.discogsSection
                    self.shopsSection
                    self.digitalSection
                    Text(String(localized: "Kaset never buys anything. Every button opens the seller's page in your browser."))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    DiscogsAttribution()
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 560, idealHeight: 720)
        .sheet(item: self.$versionCheck) { session in
            VersionCheckView(model: session.model)
        }
        .confirmationDialog(
            self.pendingWantTitle,
            isPresented: Binding(get: { self.pendingWant != nil }, set: {
                if !$0 {
                    self.pendingWant = nil
                }
            }),
            titleVisibility: .visible,
            presenting: self.pendingWant
        ) { pending in
            Button(String(localized: "Pin and add to wantlist")) {
                DiscogsWantlistController.shared.want(pressing: pending.pressing, request: self.model.versionCheckRequest())
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .task {
            self.tokenStore.loadIfNeeded()
            await self.model.search()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(BandcampStyle.accent)
            TextField(String(localized: "Artist"), text: self.$model.artist)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 220)
                .onSubmit(self.runSearch)
            TextField(String(localized: "Title"), text: self.$model.title)
                .textFieldStyle(.roundedBorder)
                .onSubmit(self.runSearch)
            Button(String(localized: "Search"), action: self.runSearch)
                .keyboardShortcut(.defaultAction)
                .disabled(self.model.query.isEmpty)
            Button(String(localized: "Done")) {
                self.dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(16)
    }

    private func runSearch() {
        Task {
            await self.model.search()
        }
    }

    private var discogsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                self.sectionTitle(String(localized: "Vinyl pressings on Discogs"), systemImage: "opticaldisc")
                Spacer()
                Button {
                    self.openVersionCheck(pinnedCandidateID: nil)
                } label: {
                    Label(String(localized: "Which record?"), systemImage: "square.stack.3d.down.right")
                }
                .buttonStyle(.borderless)
                .disabled(!self.tokenStore.hasToken)
                .help(String(localized: "Check which records carry the exact version you heard"))
            }

            if !self.tokenStore.hasToken {
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "Connect Discogs to see every pressing, the lowest price and how many copies are for sale."))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        SettingsLink {
                            Text(String(localized: "Open Settings → Digging"))
                        }
                        Button(String(localized: "Search on Discogs")) {
                            self.open(self.discogsWebSearchURL)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 10))
            } else if self.model.isLoadingDiscogs {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let error = self.model.discogsError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else if self.model.pressings.isEmpty {
                Text(String(localized: "No vinyl pressing found on Discogs for this search."))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(self.model.pressings) { pressing in
                        self.pressingRow(pressing)
                        Divider()
                    }
                }
            }
        }
    }

    private func pressingRow(_ pressing: DiscogsPressing) -> some View {
        HStack(spacing: 12) {
            BandcampArtwork(url: pressing.thumbURL, cornerRadius: 4, targetSize: CGSize(width: 120, height: 120))
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(pressing.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(pressing.detailLine)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(pressing.formats.joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let price = pressing.lowestPriceText {
                    Text(String(localized: "from \(price)"))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                }
                if let count = pressing.forSaleCount {
                    Text(count == 0 ? String(localized: "None for sale") : String(localized: "\(count) for sale"))
                        .font(.system(size: 11))
                        .foregroundStyle(count == 0 ? .tertiary : .secondary)
                }
                if let want = pressing.want, let have = pressing.have {
                    Text(String(localized: "\(have) have · \(want) want"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            Menu {
                Button(String(localized: "Open release on Discogs")) {
                    self.open(pressing.pageURL)
                }
                if let marketplaceURL = pressing.marketplaceURL {
                    Button(String(localized: "See copies for sale")) {
                        self.open(marketplaceURL)
                    }
                }
                Divider()
                Button(String(localized: "Which record is it?")) {
                    self.openVersionCheck(pinnedCandidateID: pressing.id)
                }
                if self.wantlistEnabled {
                    Button(String(localized: "Add to Discogs wantlist")) {
                        self.want(pressing)
                    }
                }
                if let label = pressing.labels.first {
                    Divider()
                    Button(String(localized: "Watch label \(label)")) {
                        Task {
                            _ = await VinylWatchService.shared.addByName(label, kind: .label)
                        }
                    }
                }
            } label: {
                Label(String(localized: "Buy"), systemImage: "cart")
            } primaryAction: {
                self.open((pressing.forSaleCount ?? 0) > 0 ? pressing.marketplaceURL : pressing.pageURL)
            }
            .menuStyle(.button)
            .fixedSize()
        }
        .padding(.vertical, 8)
    }

    private var shopsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            self.sectionTitle(String(localized: "Record shops"), systemImage: "storefront")
            VStack(spacing: 0) {
                ForEach(VinylShop.allCases) { shop in
                    self.shopRow(shop)
                    Divider()
                }
            }
        }
    }

    @ViewBuilder
    private func shopRow(_ shop: VinylShop) -> some View {
        let state = self.model.shopStates[shop] ?? .linkOnly
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(shop.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    Text(shop.city)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .frame(width: 130, alignment: .leading)
                switch state {
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                case .noMatch:
                    Text(String(localized: "Nothing matching in stock"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                case .linkOnly:
                    Text(String(localized: "Open the shop's search"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                case let .offers(offers):
                    Text(String(localized: "\(offers.count) matching records"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    self.open(shop.searchURL(for: self.model.searchedQuery?.searchText ?? self.model.query.searchText))
                } label: {
                    Label(String(localized: "Search"), systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.borderless)
            }
            if case let .offers(offers) = state {
                ForEach(offers.prefix(4)) { offer in
                    self.offerRow(offer)
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func offerRow(_ offer: VinylShopOffer) -> some View {
        Button {
            self.open(offer.url)
        } label: {
            HStack(spacing: 10) {
                BandcampArtwork(url: offer.artURL, cornerRadius: 3, targetSize: CGSize(width: 96, height: 96))
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text([offer.artist, offer.title].compactMap(\.self).joined(separator: " – "))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Text([offer.label, offer.catalogNumber, offer.format].compactMap(\.self).joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let inStock = offer.isInStock {
                    Text(inStock ? String(localized: "In stock") : String(localized: "Sold out"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(inStock ? .green : .secondary)
                }
                if let price = offer.priceText {
                    Text(price)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                }
            }
            .padding(.leading, 140)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var digitalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            self.sectionTitle(String(localized: "Digital"), systemImage: "arrow.down.circle")
            HStack(spacing: 8) {
                ForEach(DigitalStore.allCases) { store in
                    Button(store.displayName) {
                        self.open(store.searchURL(for: self.model.query.searchText))
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
    }

    private var discogsWebSearchURL: URL? {
        var components = URLComponents(string: "https://www.discogs.com/search/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: self.model.query.searchText),
            URLQueryItem(name: "type", value: "release"),
            URLQueryItem(name: "format", value: "Vinyl"),
        ]
        return components?.url
    }

    private var pendingWantTitle: String {
        guard let pending = self.pendingWant else { return "" }
        let line = [pending.pressing.catalogNumber, pending.pressing.year].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        let new = line.isEmpty ? "#\(pending.pressing.id)" : line
        return String(localized: "Replace \(pending.old.shortLine) with \(new)?")
    }

    private func want(_ pressing: DiscogsPressing) {
        let controller = DiscogsWantlistController.shared
        let request = self.model.versionCheckRequest()
        if let old = controller.conflictingPin(for: pressing, request: request) {
            self.pendingWant = PendingWant(pressing: pressing, old: old)
        } else {
            controller.want(pressing: pressing, request: request)
        }
    }

    private func openVersionCheck(pinnedCandidateID: Int?) {
        self.versionCheck = VersionCheckSession(model: VersionCheckModel(request: self.model.versionCheckRequest(pinnedCandidateID: pinnedCandidateID)))
    }

    private func open(_ url: URL?) {
        guard let url else { return }
        self.openURL(url)
    }
}
