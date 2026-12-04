import SwiftUI

struct BandcampCommunityView: View {
    let kind: BandcampCommunityKind

    @State private var service = BandcampCommunityService.shared
    @State private var queueBuilder = BandcampReleaseQueueBuilder()
    @State private var showsSignIn = false
    private let account = BandcampAccount.shared

    private var title: String {
        self.kind == .purchases ? String(localized: "Community purchases") : String(localized: "Community wishlist")
    }

    private var cards: [BandcampItem] {
        (self.service.entries[self.kind] ?? []).map { $0.card(kind: self.kind) }
    }

    var body: some View {
        Group {
            if let fan = self.account.fan {
                self.content(fanID: fan.id)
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
                    Text(String(localized: "Sign in to see what the fans you follow buy and wishlist."))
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
    }

    private func content(fanID: Int64) -> some View {
        let isLoading = self.service.loading.contains(self.kind)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Text(self.kind == .purchases
                        ? String(localized: "What the fans you follow bought lately. Releases bought by several fans come first.")
                        : String(localized: "What the fans you follow wishlisted lately. Releases wanted by several fans come first."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task {
                            await self.service.load(self.kind, fanID: fanID, ownKeys: self.ownKeys)
                        }
                    } label: {
                        Label(String(localized: "Refresh"), systemImage: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
                BandcampPlayAllBar(releases: self.cards, builder: self.queueBuilder)
                if let error = self.service.errors[self.kind] {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if self.cards.isEmpty, isLoading {
                    BandcampGridSkeleton()
                } else if self.cards.isEmpty {
                    Text(self.service.fanCount == 0
                        ? String(localized: "Follow some fans on Bandcamp to see their finds here.")
                        : String(localized: "Nothing yet. Their collections may be private."))
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: BandcampLayout.gridColumns, alignment: .leading, spacing: BandcampLayout.gridSpacing) {
                        ForEach(self.cards) { item in
                            NavigationLink(value: item.route) {
                                BandcampItemCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(BandcampLayout.pagePadding)
        }
        .task(id: fanID) {
            await self.service.loadIfNeeded(self.kind, fanID: fanID, ownKeys: self.ownKeys)
        }
    }

    private var ownKeys: Set<String> {
        self.kind == .purchases ? self.account.collectionKeys : self.account.wishlistKeys
    }
}
