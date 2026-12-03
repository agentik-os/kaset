import SwiftUI

struct BandcampFollowFeedView: View {
    private let account = BandcampAccount.shared
    private let feed = BandcampFollowFeed.shared
    @State private var showsSignIn = false
    @State private var queueBuilder = BandcampReleaseQueueBuilder()

    private static let columns = [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 18, alignment: .top)]

    var body: some View {
        Group {
            if let fan = self.account.fan {
                self.content(fan: fan)
            } else if self.account.state == .unknown {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label(String(localized: "New from who you follow"), systemImage: "bell.badge")
                } description: {
                    Text(String(localized: "Sign in to Bandcamp to see the latest releases from the artists and labels you follow."))
                } actions: {
                    Button(String(localized: "Sign in to Bandcamp")) {
                        self.showsSignIn = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(String(localized: "New from who you follow"))
        .sheet(isPresented: self.$showsSignIn) {
            BandcampSignInSheet()
        }
    }

    private func content(fan: BandcampFan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "The latest releases from the artists and labels you follow, newest first."))
                        .foregroundStyle(.secondary)
                    if self.feed.hasMoreFollowed {
                        Text(String(localized: "Showing the \(BandcampFollowFeed.maxPages) pages you followed most recently."))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                self.status(fan: fan)
                if !self.feed.releases.isEmpty {
                    BandcampPlayAllBar(releases: self.feed.releases.map(\.item), builder: self.queueBuilder)
                    LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 22) {
                        ForEach(self.feed.releases) { release in
                            NavigationLink(value: release.item.route) {
                                BandcampItemCard(item: release.item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if self.feed.phase == .loaded {
                    Text(self.feed.pageCount == 0
                        ? String(localized: "You don't follow any artist or label yet.")
                        : String(localized: "No recent release from the pages you follow."))
                        .foregroundStyle(.secondary)
                } else if !self.isFailed {
                    ProgressView(String(localized: "Digging through your records…"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }
            }
            .padding(24)
        }
        .task(id: fan.id) {
            await self.feed.load(fan: fan)
        }
    }

    private var isFailed: Bool {
        if case .failed = self.feed.phase {
            return true
        }
        return false
    }

    private func status(fan: BandcampFan) -> some View {
        HStack(spacing: 10) {
            switch self.feed.phase {
            case let .loading(done, total) where total > 0:
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .frame(width: 120)
                Text(String(localized: "Checking \(done) of \(total) followed pages…"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            case .idle, .loading, .loaded:
                EmptyView()
            }
            Spacer()
            Button(String(localized: "Refresh")) {
                Task {
                    await self.feed.refresh(fan: fan)
                }
            }
            .buttonStyle(.bordered)
            .disabled(self.feed.isLoading)
        }
    }
}
