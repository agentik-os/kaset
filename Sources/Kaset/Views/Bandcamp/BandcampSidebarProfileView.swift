import SwiftUI

struct BandcampSidebarProfileView: View {
    private let account = BandcampAccount.shared
    @State private var showsSignIn = false
    @State private var showsMenu = false

    var body: some View {
        Group {
            switch self.account.state {
            case .unknown:
                self.loadingContent
            case .signedOut:
                self.signedOutContent
            case let .signedIn(fan):
                self.signedInContent(fan)
            case let .unreachable(reason):
                self.unreachableContent(reason)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .sheet(isPresented: self.$showsSignIn) {
            BandcampSignInSheet()
        }
        .task {
            self.account.restore()
        }
    }

    private func signedInContent(_ fan: BandcampFan) -> some View {
        Button {
            self.showsMenu = true
        } label: {
            HStack(spacing: 10) {
                CachedAsyncImage(url: BandcampImage.image(fan.imageID, size: 42), targetSize: CGSize(width: 64, height: 64)) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    self.avatarPlaceholder
                }
                .frame(width: 32, height: 32)
                .clipShape(.circle)

                VStack(alignment: .leading, spacing: 2) {
                    Text(fan.username ?? "Bandcamp")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Text(String(localized: "Bandcamp account"))
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Bandcamp account \(fan.username ?? "")"))
        .popover(isPresented: self.$showsMenu, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 2) {
                if let profile = fan.profileURL {
                    self.menuButton(String(localized: "Open on Bandcamp"), systemImage: "safari") {
                        NSWorkspace.shared.open(profile)
                    }
                }
                self.menuButton(String(localized: "Refresh"), systemImage: "arrow.clockwise") {
                    Task { await self.account.refresh() }
                }
                Divider()
                    .padding(.vertical, 4)
                self.menuButton(String(localized: "Sign Out of Bandcamp"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    Task { await self.account.signOut() }
                }
            }
            .padding(8)
            .frame(width: 220)
        }
    }

    private func menuButton(
        _ title: String,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role) {
            self.showsMenu = false
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(role == .destructive ? .red : .primary)
    }

    private var signedOutContent: some View {
        Button {
            self.showsSignIn = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 24))
                    .foregroundStyle(.tertiary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Sign in to Bandcamp"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(String(localized: "Purchases, wishlist and follows"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Sign in to Bandcamp"))
    }

    private func unreachableContent(_ reason: String) -> some View {
        Button {
            Task { await self.account.refresh() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Bandcamp unreachable"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(String(localized: "Click to retry"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(reason)
        .accessibilityLabel(String(localized: "Bandcamp unreachable"))
        .accessibilityHint(reason)
    }

    private var loadingContent: some View {
        HStack(spacing: 10) {
            SkeletonView.circle
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 4) {
                SkeletonView.rectangle(cornerRadius: 2)
                    .frame(width: 80, height: 12)
                SkeletonView.rectangle(cornerRadius: 2)
                    .frame(width: 60, height: 10)
            }
            Spacer()
        }
    }

    private var avatarPlaceholder: some View {
        Circle()
            .fill(.quaternary)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.tertiary)
            }
    }
}
