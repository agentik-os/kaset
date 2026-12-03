import SwiftUI

struct BandcampForYouHero: View {
    @Bindable var model: BandcampForYouModel

    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isStartingRelease = false
    private let player = BandcampPlayerService.shared

    var body: some View {
        if let pick = self.model.currentHero {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 26) {
                    self.artwork(pick, size: 300)
                    self.info(pick)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if self.model.hero.count > 1 {
                        self.alternates
                            .frame(width: 250)
                    }
                }
                .frame(minWidth: 860)

                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 20) {
                        self.artwork(pick, size: 200)
                        self.info(pick)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if self.model.hero.count > 1 {
                        self.alternates
                    }
                }
            }
            .padding(24)
            .background {
                AccentBackground(imageURL: pick.item.artURL)
            }
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08))
            }
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        }
    }

    private var swapAnimation: Animation {
        self.reduceMotion ? .easeInOut(duration: 0.2) : AppAnimation.smooth
    }

    private func artwork(_ pick: BandcampForYouPick, size: CGFloat) -> some View {
        NavigationLink(value: pick.item.route) {
            BandcampArtwork(url: Self.largeArt(pick.item.artURL), cornerRadius: 14, targetSize: CGSize(width: 900, height: 900))
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .matchedGeometryEffect(id: self.reduceMotion ? "hero-art" : pick.id, in: self.namespace)
        .overlay(alignment: .bottomTrailing) {
            if pick.playablePreview() != nil {
                self.previewCircle(pick)
                    .padding(12)
            }
        }
        .transition(self.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
        .id(pick.id)
    }

    private func previewCircle(_ pick: BandcampForYouPick) -> some View {
        let isPlaying = self.model.isPlayingPreview(of: pick)
        return Button {
            self.model.togglePreview(pick, in: self.model.hero)
        } label: {
            ZStack {
                Circle()
                    .fill(BandcampStyle.accent)
                Image(systemName: isPlaying ? "pause.fill" : "waveform")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying && !self.reduceMotion)
            }
            .frame(width: 56, height: 56)
            .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .help(isPlaying ? String(localized: "Pause") : String(localized: "Play preview"))
        .accessibilityLabel(isPlaying ? String(localized: "Pause") : String(localized: "Play preview"))
    }

    private func info(_ pick: BandcampForYouPick) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(String(localized: "Top pick").uppercased()) · \(self.model.options.mode.label.uppercased())")
                .font(.caption.weight(.heavy))
                .tracking(1.2)
                .foregroundStyle(BandcampStyle.accent)
            Text(pick.item.title)
                .font(.largeTitle.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let artist = pick.item.artist {
                NavigationLink(value: BandcampRoute.band(pick.bandRoot)) {
                    Text(artist)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(BandcampStyle.accent)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            self.meta(pick)
            self.reasonCard(pick)
            self.actions(pick)
        }
    }

    private func meta(_ pick: BandcampForYouPick) -> some View {
        HStack(spacing: 8) {
            let parts = [pick.label, pick.year].compactMap(\.self)
            if !parts.isEmpty {
                Text(parts.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if pick.isVinyl {
                Self.badge(String(localized: "Vinyl"))
            }
            if pick.isPreorder {
                Self.badge(String(localized: "Pre-order"))
            }
        }
    }

    static func badge(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .heavy))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(BandcampStyle.accent, in: .capsule)
            .foregroundStyle(.white)
    }

    private func reasonCard(_ pick: BandcampForYouPick) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reason = pick.primaryReason {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: reason.symbol)
                        .foregroundStyle(BandcampStyle.accent)
                    Text(reason.full)
                        .font(.callout.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            BandcampForYouSourceLink(source: pick.source)
            if self.model.options.showsFanComments, let quote = pick.quote {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "quote.opening")
                        .foregroundStyle(.secondary)
                    Text(quote.short)
                        .font(.callout)
                        .italic()
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: 560, alignment: .leading)
        .compatGlass(in: .rect(cornerRadius: 14))
    }

    private func actions(_ pick: BandcampForYouPick) -> some View {
        HStack(spacing: 10) {
            Button {
                self.model.togglePreview(pick, in: self.model.hero)
            } label: {
                Label(
                    self.model.isPlayingPreview(of: pick) ? String(localized: "Pause") : String(localized: "Play preview"),
                    systemImage: self.model.isPlayingPreview(of: pick) ? "pause.fill" : "play.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(pick.playablePreview() == nil)

            Button {
                guard !self.isStartingRelease else { return }
                self.isStartingRelease = true
                Task {
                    await self.model.playRelease(pick)
                    self.isStartingRelease = false
                }
            } label: {
                Label(String(localized: "Play release"), systemImage: "play.square.stack")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(self.isStartingRelease)

            Button {
                VinylFinderPresenter.shared.present(VinylQuery(
                    artist: pick.item.artist ?? "",
                    title: pick.item.title,
                    label: pick.label,
                    sourceURL: pick.item.url
                ))
            } label: {
                Label(String(localized: "Where to buy"), systemImage: "cart")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            Button {
                self.model.dig(from: pick)
            } label: {
                Label(String(localized: "Dig from here"), systemImage: "wand.and.stars")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            Button {
                self.model.hide(pick, scope: .release)
            } label: {
                Image(systemName: "hand.thumbsdown")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .help(String(localized: "Not for me"))
            .accessibilityLabel(String(localized: "Not for me"))
        }
        .padding(.top, 4)
    }

    private var alternates: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(self.model.hero.enumerated()), id: \.element.id) { index, pick in
                if index != self.model.heroIndex {
                    BandcampForYouAlternateRow(pick: pick) {
                        withAnimation(self.swapAnimation) {
                            self.model.selectHero(index)
                        }
                    }
                }
            }
        }
    }

    static func largeArt(_ url: URL?) -> URL? {
        guard let url else { return nil }
        let string = url.absoluteString
        guard string.hasSuffix("_5.jpg") else { return url }
        return URL(string: String(string.dropLast("_5.jpg".count)) + "_10.jpg") ?? url
    }
}

struct BandcampForYouAlternateRow: View {
    let pick: BandcampForYouPick
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 10) {
                BandcampArtwork(url: self.pick.item.artURL, cornerRadius: 8, targetSize: CGSize(width: 160, height: 160))
                    .frame(width: 64, height: 64)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(BandcampStyle.accent, lineWidth: self.isHovering ? 2 : 0)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(self.pick.item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if let artist = self.pick.item.artist {
                        Text(artist)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let reason = self.pick.primaryReason {
                        Text(reason.short)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(self.isHovering ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            self.isHovering = hovering
        }
        .animation(AppAnimation.quick, value: self.isHovering)
        .help(self.pick.primaryReason?.full ?? self.pick.item.title)
    }
}

struct BandcampForYouSourceLink: View {
    let source: BandcampForYouSourceKind

    var body: some View {
        if let route = self.source.route {
            NavigationLink(value: route) {
                self.label
                    .underline(true, pattern: .dot)
            }
            .buttonStyle(.plain)
        } else {
            self.label
        }
    }

    private var label: some View {
        Text(String(localized: "Source: \(self.source.text)"))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}
