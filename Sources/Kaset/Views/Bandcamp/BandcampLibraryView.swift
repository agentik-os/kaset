import SwiftUI

struct BandcampLibraryView: View {
    let kind: BandcampLibraryKind
    private let account = BandcampAccount.shared
    @State private var items: [BandcampItem] = []
    @State private var downloadRequest: BandcampDownloadRequest?
    @State private var nextToken: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var filter = ""
    @State private var showsSignIn = false
    @State private var showsFans = false
    @State private var queueBuilder = BandcampReleaseQueueBuilder()

    private var effectiveKind: BandcampLibraryKind {
        self.kind == .following && self.showsFans ? .followingFans : self.kind
    }

    private static let columns = BandcampLayout.gridColumns

    var body: some View {
        Group {
            if let fan = self.account.fan {
                self.content(fan: fan)
            } else if self.account.state == .unknown {
                ScrollView {
                    BandcampGridSkeleton()
                        .padding(BandcampLayout.pagePadding)
                }
                .scrollDisabled(true)
            } else if let reason = self.account.unreachableReason {
                BandcampUnreachableView(reason: reason)
            } else {
                ContentUnavailableView {
                    Label(String(localized: "Sign in to Bandcamp"), systemImage: "person.crop.circle")
                } description: {
                    Text(String(localized: "Sign in to see your purchases, your wishlist and the artists and labels you follow."))
                } actions: {
                    Button(String(localized: "Sign in to Bandcamp")) {
                        self.showsSignIn = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(self.title)
        .sheet(isPresented: self.$showsSignIn) {
            BandcampSignInSheet()
        }
        .sheet(item: self.$downloadRequest) { request in
            BandcampDownloadSheet(request: request)
        }
    }

    private var title: String {
        switch self.kind {
        case .collection: String(localized: "Purchases")
        case .wishlist: String(localized: "Wishlist")
        case .following, .followingFans: String(localized: "Following")
        }
    }

    private var visibleItems: [BandcampItem] {
        let query = self.filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return self.items }
        return self.items.filter {
            $0.title.lowercased().contains(query) || ($0.artist?.lowercased().contains(query) ?? false)
        }
    }

    private func content(fan: BandcampFan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    if self.kind == .following {
                        Picker(String(localized: "Following"), selection: self.$showsFans) {
                            Text(String(localized: "Artists & labels")).tag(false)
                            Text(String(localized: "Fans")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    TextField(String(localized: "Filter"), text: self.$filter)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                    Spacer()
                    if let profile = fan.profileURL {
                        Link(destination: profile) {
                            Label(String(localized: "Open on Bandcamp"), systemImage: "safari")
                        }
                    }
                }
                if !self.kind.isFollowList {
                    BandcampPlayAllBar(releases: self.visibleItems, builder: self.queueBuilder)
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if !self.isLoading, self.items.isEmpty, self.errorMessage == nil {
                    Text(String(localized: "Nothing here yet."))
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                    ForEach(self.visibleItems) { item in
                        NavigationLink(value: item.route) {
                            BandcampItemCard(item: item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if self.kind == .collection, let key = item.tralbumKey {
                                Button {
                                    self.downloadRequest = BandcampDownloadRequest(
                                        key: key,
                                        artist: item.artist ?? "",
                                        title: item.title,
                                        artURL: item.artURL
                                    )
                                } label: {
                                    Label(String(localized: "Download…"), systemImage: "arrow.down.circle")
                                }
                            }
                        }
                    }
                }
                if self.isLoading, self.items.isEmpty {
                    BandcampGridSkeleton(isRound: self.kind.isFollowList)
                } else if self.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if self.nextToken != nil {
                    Button(String(localized: "Load more")) {
                        Task {
                            await self.load(fan: fan, reset: false)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(24)
        }
        .task(id: "\(fan.id)-\(self.effectiveKind.rawValue)-\(self.account.libraryRevision)") {
            await self.load(fan: fan, reset: true)
        }
    }

    private func load(fan: BandcampFan, reset: Bool) async {
        guard !self.isLoading || reset else { return }
        self.isLoading = true
        self.errorMessage = nil
        defer { self.isLoading = false }
        do {
            let page = try await BandcampClient.shared.library(
                self.effectiveKind,
                fanID: fan.id,
                token: reset ? nil : self.nextToken,
                count: 500
            )
            if reset {
                self.items = page.items
            } else {
                let known = Set(self.items.map(\.id))
                self.items += page.items.filter { !known.contains($0.id) }
            }
            self.nextToken = page.nextToken
        } catch is CancellationError {
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }
}
