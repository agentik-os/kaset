import AppKit
import SwiftUI

struct BandcampForYouCard: View {
    let pick: BandcampForYouPick
    let siblings: [BandcampForYouPick]
    @Bindable var model: BandcampForYouModel

    @State private var isHovering = false
    private let account = BandcampAccount.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink(value: self.pick.item.route) {
                BandcampItemCard(item: self.pick.displayItem)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .topLeading) {
                self.topLeadingOverlay
                    .padding(6)
            }
            if let reason = self.pick.primaryReason {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: reason.symbol)
                        .font(.system(size: 10))
                        .foregroundStyle(BandcampStyle.accent)
                        .padding(.top, 1)
                    Text(reason.short)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 2)
            }
        }
        .onHover { hovering in
            self.isHovering = hovering
        }
        .animation(AppAnimation.quick, value: self.isHovering)
        .help(self.helpText)
        .contextMenu {
            BandcampForYouPickMenu(pick: self.pick, siblings: self.siblings, model: self.model)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(self.accessibilityText)
        .accessibilityAction(named: String(localized: "Play preview")) {
            self.model.playPreviews(self.siblings, startingAt: self.pick)
        }
        .accessibilityAction(named: String(localized: "Dig from here")) {
            self.model.dig(from: self.pick)
        }
        .accessibilityAction(named: String(localized: "Not for me")) {
            self.model.hide(self.pick, scope: .release)
        }
    }

    @ViewBuilder
    private var topLeadingOverlay: some View {
        if self.isHovering, self.pick.playablePreview() != nil {
            let isPlaying = self.model.isPlayingPreview(of: self.pick)
            Button {
                self.model.togglePreview(self.pick, in: self.siblings)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "waveform")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 30, height: 30)
                    .compatGlass(interactive: true, in: .circle)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Play previews from here"))
            .accessibilityLabel(String(localized: "Play preview"))
            .transition(.opacity)
        } else if self.account.collectionKeys.contains(self.pick.id) {
            Self.statusBadge("checkmark.seal.fill")
        } else if self.account.wishlistKeys.contains(self.pick.id) {
            Self.statusBadge("heart.fill")
        }
    }

    private static func statusBadge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(5)
            .background(BandcampStyle.accent, in: .circle)
    }

    private var helpText: String {
        let reason = self.pick.primaryReason?.full ?? self.pick.item.title
        return "\(reason)\n\(String(localized: "Source: \(self.pick.source.text)"))"
    }

    private var accessibilityText: String {
        let reason = self.pick.primaryReason?.short ?? ""
        return "\(self.pick.item.title), \(self.pick.item.artist ?? ""). \(reason)"
    }
}

struct BandcampForYouPickMenu: View {
    let pick: BandcampForYouPick
    let siblings: [BandcampForYouPick]
    let model: BandcampForYouModel

    var body: some View {
        Button(String(localized: "Play preview"), systemImage: "waveform") {
            self.model.playPreviews(self.siblings, startingAt: self.pick)
        }
        .disabled(self.pick.playablePreview() == nil)
        Button(String(localized: "Play release"), systemImage: "play.fill") {
            Task {
                await self.model.playRelease(self.pick)
            }
        }
        Divider()
        Button(String(localized: "Open"), systemImage: "arrow.up.right.square") {
            BandcampNavigator.shared.open(self.pick.item.url)
        }
        Button(String(localized: "Open artist or label"), systemImage: "person.crop.square") {
            BandcampNavigator.shared.open(self.pick.bandRoot)
        }
        Button(String(localized: "Dig from here"), systemImage: "wand.and.stars") {
            self.model.dig(from: self.pick)
        }
        Button(String(localized: "Where to buy"), systemImage: "cart") {
            VinylFinderPresenter.shared.present(VinylQuery(
                artist: self.pick.item.artist ?? "",
                title: self.pick.item.title,
                label: self.pick.label,
                sourceURL: self.pick.item.url
            ))
        }
        Button(String(localized: "Copy Link"), systemImage: "link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(self.pick.item.url.absoluteString, forType: .string)
        }
        Divider()
        Button(String(localized: "Not for me"), systemImage: "hand.thumbsdown") {
            self.model.hide(self.pick, scope: .release)
        }
        Button(String(localized: "Hide this artist or label"), systemImage: "person.crop.circle.badge.xmark") {
            self.model.hide(self.pick, scope: .artist)
        }
        .disabled(self.pick.artistID == nil)
    }
}
