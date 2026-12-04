import SwiftUI

struct BandcampPlayerBar: View {
    private static let fullDetailsWidth: CGFloat = 294
    private static let compactDetailsWidth: CGFloat = 141
    private static let hiddenDetailsBreakpoint: CGFloat = 560
    private static let hiddenDetailsLeadingInset: CGFloat = 16
    private static let optionCount = 5

    let onOpenAlbum: (URL) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @Namespace private var playerNamespace

    @State private var volumeValue: Double = 1.0
    @State private var isAdjustingVolume = false
    @State private var showsVolumeOverlay = false

    private let player = BandcampPlayerService.shared

    var body: some View {
        CompatGlassContainer(spacing: 0) {
            GeometryReader { proxy in
                let usesCompactDetails = proxy.size.width <= PlayerBarLayout.compactDetailsBreakpoint
                let hidesDetails = proxy.size.width <= Self.hiddenDetailsBreakpoint

                HStack(spacing: 10) {
                    if !hidesDetails {
                        self.detailsSection(usesCompactDetails: usesCompactDetails)
                            .frame(
                                width: usesCompactDetails ? Self.compactDetailsWidth : Self.fullDetailsWidth,
                                height: 52
                            )
                    }

                    self.progressSection
                        .padding(.leading, hidesDetails ? Self.hiddenDetailsLeadingInset : 0)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)

                    self.optionsSection
                        .frame(width: PlayerBarLayout.playbackOptionsWidth(visibleCount: Self.optionCount), height: 52)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .compatGlass(in: .capsule)
            .background {
                Capsule()
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.94))
            }
            .compatGlassID("bandcampPlayerBar", in: self.playerNamespace)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .background(alignment: .bottom) {
            self.playerAreaFade
        }
        .onChange(of: self.player.volume) { _, newValue in
            if !self.isAdjustingVolume {
                self.volumeValue = newValue
            }
        }
        .onAppear {
            self.volumeValue = self.player.volume
        }
    }

    private var track: BandcampTrack? {
        self.player.currentTrack
    }

    private var playerAreaFade: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor).opacity(0),
                Color(nsColor: .windowBackgroundColor).opacity(0.22),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .padding(.bottom, -8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func detailsSection(usesCompactDetails: Bool) -> some View {
        HStack(spacing: 10) {
            PlayerBarArtworkView(
                width: 36,
                height: 36,
                cornerRadius: 6,
                glowSources: self.track?.artURL.map { [$0] } ?? [],
                glowIdentity: self.track?.albumURL?.absoluteString,
                glowTargetSize: CGSize(width: 64, height: 64),
                showsHoverOverlay: false
            ) {
                BandcampArtwork(url: self.track?.artURL, cornerRadius: 6, targetSize: CGSize(width: 96, height: 96))
                    .frame(width: 36, height: 36)
            }
            .accessibilityHidden(self.track == nil)

            if !usesCompactDetails {
                VStack(alignment: .leading, spacing: 4) {
                    PlayerBarMarqueeText(
                        text: self.titleText,
                        font: .systemFont(ofSize: 13),
                        color: .labelColor,
                        height: 13,
                        reduceMotion: self.reduceMotion
                    )
                    .id(self.track?.id ?? "none")

                    PlayerBarMetadataButton(
                        text: self.subtitleText,
                        isEnabled: self.track?.albumURL != nil,
                        accessibilityIdentifier: AccessibilityID.BandcampPlayerBar.details,
                        action: self.openCurrentAlbum
                    )
                }
                .frame(maxWidth: .infinity, minHeight: 29, maxHeight: 29, alignment: .leading)
            }
        }
        .padding(.leading, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var titleText: String {
        if let error = self.player.playbackError, self.track != nil {
            return error
        }
        return self.track?.title ?? String(localized: "Not Playing")
    }

    private var subtitleText: String {
        guard let track else { return String(localized: "Pick a release to start digging") }
        return [track.artist, track.albumTitle].compactMap(\.self).joined(separator: " — ")
    }

    private var progressSection: some View {
        ZStack(alignment: .top) {
            BandcampTimelineLane()
                .padding(.top, 18)
                .zIndex(1)

            self.transportControls
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transportControls: some View {
        HStack(spacing: 6) {
            PlayerBarIconButton(
                action: {
                    HapticService.playback()
                    self.player.previous()
                },
                accessibilityID: AccessibilityID.BandcampPlayerBar.previous,
                accessibilityLabel: String(localized: "Previous"),
                icon: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 18, height: 15)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Previous"))
            .disabled(self.track == nil)

            PlayerBarIconButton(
                action: {
                    HapticService.playback()
                    self.player.playPause()
                },
                accessibilityID: AccessibilityID.BandcampPlayerBar.playPause,
                accessibilityLabel: self.player.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                icon: {
                    Image(systemName: self.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .regular))
                        .frame(width: 12, height: 20)
                        .foregroundStyle(.primary)
                        .contentTransition(.symbolEffect(.replace))
                }
            )
            .compatGlassID("bandcampPlayPause", in: self.playerNamespace)
            .disabled(self.track == nil)

            PlayerBarIconButton(
                action: {
                    HapticService.playback()
                    self.player.next()
                },
                accessibilityID: AccessibilityID.BandcampPlayerBar.next,
                accessibilityLabel: String(localized: "Next"),
                icon: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 18, height: 15)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Next"))
            .disabled(!self.player.hasNext)

            self.volumeButton
        }
    }

    private var optionsSection: some View {
        HStack(spacing: 6) {
            self.likeButton

            PlayerBarIconButton(
                action: {
                    NowPlayingLink.copy(self.track?.albumURL)
                },
                accessibilityID: AccessibilityID.BandcampPlayerBar.copyLink,
                accessibilityLabel: String(localized: "Copy link"),
                icon: {
                    Image(systemName: "link")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Copy the link of what's playing"))
            .disabled(self.track?.albumURL == nil)

            PlayerBarIconButton(
                action: {
                    guard let track = self.track else { return }
                    HapticService.toggle()
                    VinylFinderPresenter.shared.present(VinylQuery(
                        artist: track.artist,
                        title: track.albumTitle ?? track.title,
                        sourceURL: track.albumURL,
                        trackTitle: track.title,
                        duration: track.duration > 0 ? track.duration : nil,
                        versionSource: .bandcamp,
                        candidate: DiggingNowPlaying.bandcampCandidate(player: self.player)
                    ))
                },
                accessibilityID: AccessibilityID.BandcampPlayerBar.whereToBuy,
                accessibilityLabel: String(localized: "Where to buy"),
                icon: {
                    Image(systemName: "record.circle")
                        .font(.system(size: 16, weight: .regular))
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Where to buy: vinyl and digital"))
            .disabled(self.track == nil)

            PlayerBarIconButton(
                action: self.openCurrentAlbum,
                accessibilityID: AccessibilityID.BandcampPlayerBar.openRelease,
                accessibilityLabel: String(localized: "Open release"),
                icon: {
                    Image(systemName: "square.stack")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Open release"))
            .disabled(self.track?.albumURL == nil)

            PlayerBarIconButton(
                action: self.buyCurrentAlbum,
                accessibilityID: AccessibilityID.BandcampPlayerBar.buy,
                accessibilityLabel: String(localized: "Buy on Bandcamp"),
                icon: {
                    Image(systemName: "cart")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Buy on Bandcamp"))
            .disabled(self.track?.albumURL == nil)

            PlayerBarIconButton(
                action: {
                    HapticService.toggle()
                    ImmersivePlayerPresenter.shared.toggle(source: .bandcamp)
                },
                accessibilityID: AccessibilityID.Digging.immersiveButton,
                accessibilityLabel: String(localized: "Full Screen Player"),
                icon: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 15, weight: .regular))
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.primary)
                }
            )
            .help(String(localized: "Full Screen Player"))
            .disabled(self.track == nil)
        }
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    private var isCurrentTrackLiked: Bool {
        DiggingLikeController.shared.isBandcampLiked(self.track)
    }

    private var likeButton: some View {
        PlayerBarIconButton(
            action: self.likeCurrentTrack,
            isSelected: self.isCurrentTrackLiked,
            accessibilityID: AccessibilityID.Digging.likeButton,
            accessibilityLabel: String(localized: "Like"),
            accessibilityValue: self.isCurrentTrackLiked ? String(localized: "Liked") : String(localized: "Not liked"),
            icon: {
                Image(systemName: self.isCurrentTrackLiked ? "heart.fill" : "heart")
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(self.isCurrentTrackLiked ? BandcampStyle.accent : .primary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .symbolEffect(.bounce, value: self.isCurrentTrackLiked)
        .help(DiggingLikeController.shared.isBandcampPending(self.track)
            ? (self.isCurrentTrackLiked ? String(localized: "Removing…") : String(localized: "Adding…"))
            : String(localized: "Like: adds the release to your Bandcamp wishlist and saves it to Finds"))
        .disabled(self.track == nil || DiggingLikeController.shared.isBandcampPending(self.track))
        .contextMenu {
            DiggingPlayerBarMenuItems(candidate: DiggingNowPlaying.bandcampCandidate(player: self.player))
        }
    }

    private func likeCurrentTrack() {
        guard let track = self.track else { return }
        if NSEvent.modifierFlags.contains(.option), let candidate = DiggingNowPlaying.bandcampCandidate(player: self.player) {
            DiggingCaptureController.shared.save(candidate, via: .playerBar, openEditor: true)
            return
        }
        DiggingLikeController.shared.toggleBandcamp(track, position: self.player.progress)
    }

    private var volumeButton: some View {
        PlayerBarIconButton(
            action: self.toggleVolumeOverlay,
            accessibilityID: AccessibilityID.BandcampPlayerBar.volume,
            accessibilityLabel: String(localized: "Volume"),
            accessibilityValue: "\(Int(self.displayedVolume * 100))%",
            icon: {
                Image(systemName: self.volumeIcon)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 10, height: 15)
                    .foregroundStyle(.primary)
                    .contentTransition(.symbolEffect(.replace))
            }
        )
        .playerBarVolumeOverlay(isPresented: self.$showsVolumeOverlay) {
            self.volumeOverlay
        }
    }

    private var volumeOverlay: some View {
        CompatGlassContainer(spacing: 0) {
            VStack(spacing: 10) {
                Image(systemName: self.volumeIcon)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.primary)

                PlayerBarVerticalSlider(
                    value: self.$volumeValue,
                    accent: BandcampStyle.accent,
                    accessibilityIdentifier: AccessibilityID.BandcampPlayerBar.volumeSlider,
                    accessibilityLabel: String(localized: "Volume"),
                    onEditingChanged: { editing in
                        self.isAdjustingVolume = editing
                        if !editing {
                            self.player.volume = self.volumeValue
                        }
                    },
                    onValueChanged: { oldValue, newValue in
                        if self.isAdjustingVolume {
                            if (oldValue > 0 && newValue == 0) || (oldValue < 1 && newValue == 1) {
                                HapticService.sliderBoundary()
                            }
                            self.player.volume = newValue
                        }
                    }
                )
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
            .frame(width: 46, height: 168)
            .background {
                Capsule()
                    .fill(self.colorScheme == .dark ? Color.black.opacity(0.22) : Color.white.opacity(0.72))
            }
            .compatGlass(
                interactive: true,
                tint: self.colorScheme == .dark ? .white.opacity(0.10) : .black.opacity(0.06),
                in: .capsule
            )
            .shadow(color: self.colorScheme == .dark ? .black.opacity(0.36) : .black.opacity(0.18), radius: 14, y: 5)
        }
    }

    private var volumeIcon: String {
        if self.displayedVolume == 0 {
            "speaker.slash.fill"
        } else if self.displayedVolume < 0.5 {
            "speaker.wave.1.fill"
        } else {
            "speaker.wave.2.fill"
        }
    }

    private var displayedVolume: Double {
        self.isAdjustingVolume ? self.volumeValue : self.player.volume
    }

    private func toggleVolumeOverlay() {
        HapticService.toggle()
        let isPresented = !self.showsVolumeOverlay
        withAnimation(AppAnimation.quick) {
            self.showsVolumeOverlay = isPresented
        }
    }

    private func openCurrentAlbum() {
        guard let albumURL = self.track?.albumURL else { return }
        HapticService.navigation()
        self.onOpenAlbum(albumURL)
    }

    private func buyCurrentAlbum() {
        guard let albumURL = self.track?.albumURL else { return }
        NSWorkspace.shared.open(albumURL)
    }
}

struct BandcampTimelineLane: View {
    @State private var seekValue: Double = 0
    @State private var isSeeking = false
    @State private var seekHold = PlayerBarSeekHold()

    private let player = BandcampPlayerService.shared

    var body: some View {
        PlayerBarProgressLane(
            fraction: self.displayFraction,
            accent: BandcampStyle.accent,
            elapsedText: PlayerBarSeekController.formatTime(self.progressTextValue),
            remainingText: "-\(PlayerBarSeekController.formatTime(max(0, self.player.duration - self.progressTextValue)))",
            isLive: false,
            canSeek: self.player.canSeek,
            isLoading: self.player.isBuffering,
            onScrub: { fraction in
                self.isSeeking = true
                self.seekValue = fraction
            },
            onCommit: self.performSeek,
            onMarkerPreviewChange: { _ in }
        )
        .onChange(of: self.player.progress) { _, newValue in
            var hold = self.seekHold
            hold.reconcile(observedProgress: newValue)
            if hold != self.seekHold {
                self.seekHold = hold
            }
        }
        .onChange(of: self.player.currentTrack?.id) { _, _ in
            self.seekHold.clear()
            self.isSeeking = false
        }
    }

    private var displayedProgress: TimeInterval {
        self.seekHold.displayProgress(observedProgress: self.player.progress)
    }

    private var displayFraction: Double {
        if self.isSeeking {
            return min(max(0, self.seekValue), 1)
        }
        guard self.player.duration > 0 else { return 0 }
        return min(max(0, self.displayedProgress / self.player.duration), 1)
    }

    private var progressTextValue: TimeInterval {
        self.isSeeking ? self.seekValue * self.player.duration : self.displayedProgress
    }

    private func performSeek() {
        guard self.isSeeking, self.player.canSeek else { return }
        let target = self.seekValue * self.player.duration
        let holdID = self.seekHold.begin(target: target)
        self.isSeeking = false
        self.player.seek(to: target)
        Task { @MainActor in
            try? await Task.sleep(for: PlayerBarSeekHold.timeout)
            _ = self.seekHold.clearIfCurrent(holdID)
        }
    }
}

extension AccessibilityID {
    enum BandcampPlayerBar {
        static let details = "bandcampPlayerBar.details"
        static let previous = "bandcampPlayerBar.previous"
        static let playPause = "bandcampPlayerBar.playPause"
        static let next = "bandcampPlayerBar.next"
        static let volume = "bandcampPlayerBar.volume"
        static let volumeSlider = "bandcampPlayerBar.volumeSlider"
        static let copyLink = "bandcampPlayerBar.copyLink"
        static let whereToBuy = "bandcampPlayerBar.whereToBuy"
        static let openRelease = "bandcampPlayerBar.openRelease"
        static let buy = "bandcampPlayerBar.buy"
    }
}
