import AppKit
import SwiftUI

struct BandcampImmersivePlayerView: View {
    private static let idleDelay: Duration = .milliseconds(2500)

    @State private var presenter = ImmersivePlayerPresenter.shared
    @State private var lastActivity = ContinuousClock.now
    @State private var controlsVisible = true
    @State private var isPointerOverControls = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let player = BandcampPlayerService.shared

    var body: some View {
        GeometryReader { proxy in
            let panelWidth: CGFloat = self.presenter.showsUpNext ? min(380, proxy.size.width * 0.34) : 0
            ZStack {
                self.backdrop

                HStack(spacing: 0) {
                    self.stage(size: CGSize(width: proxy.size.width - panelWidth, height: proxy.size.height))
                        .frame(width: proxy.size.width - panelWidth)
                    if self.presenter.showsUpNext {
                        self.upNextPanel
                            .frame(width: panelWidth)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .animation(self.reduceMotion ? nil : .easeInOut(duration: 0.25), value: self.presenter.showsUpNext)
        .animation(self.reduceMotion ? nil : .easeInOut(duration: 0.35), value: self.controlsVisible)
        .onContinuousHover { phase in
            if case .active = phase {
                self.registerActivity()
            }
        }
        .task(id: self.lastActivity) {
            guard await (try? Task.sleep(for: Self.idleDelay)) != nil else { return }
            guard !self.isPointerOverControls else { return }
            self.controlsVisible = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        .onKeyPress(.escape) {
            self.presenter.dismiss()
            return .handled
        }
        .onKeyPress(.space) {
            self.player.playPause()
            self.registerActivity()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            self.player.seek(to: min(self.player.duration, self.player.progress + 10))
            self.registerActivity()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            self.player.seek(to: max(0, self.player.progress - 10))
            self.registerActivity()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "qQ")) { _ in
            self.presenter.showsUpNext.toggle()
            return .handled
        }
        .focusable()
        .focusEffectDisabled()
        .accessibilityAddTraits(.isModal)
    }

    private var track: BandcampTrack? {
        self.player.currentTrack
    }

    private var backdrop: some View {
        ZStack {
            Color.black
            BandcampArtwork(url: self.track?.artURL, cornerRadius: 0, targetSize: CGSize(width: 400, height: 400))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(1.6)
                .blur(radius: 80)
                .opacity(0.75)
                .clipped()
            Color.black.opacity(0.35)
        }
        .ignoresSafeArea()
    }

    private func stage(size: CGSize) -> some View {
        let artworkSide = max(200, min(size.height - 120, size.width - 120, 760))
        return ZStack {
            BandcampArtwork(url: self.track?.artURL, cornerRadius: 12, targetSize: CGSize(width: 1200, height: 1200))
                .frame(width: artworkSide, height: artworkSide)
                .shadow(color: .black.opacity(0.55), radius: 40, y: 18)
                .onTapGesture(count: 2) {
                    self.presenter.dismiss()
                }

            VStack {
                HStack {
                    Spacer()
                    self.chromeButton(systemImage: "xmark", label: String(localized: "Close")) {
                        self.presenter.dismiss()
                    }
                }
                Spacer()
                self.controls
            }
            .padding(28)
            .opacity(self.controlsVisible ? 1 : 0)
            .allowsHitTesting(self.controlsVisible)
            .onHover { hovering in
                self.isPointerOverControls = hovering
                if hovering {
                    self.registerActivity()
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(self.track?.title ?? String(localized: "Not Playing"))
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)
                Text([self.track?.artist, self.track?.albumTitle].compactMap(\.self).joined(separator: " — "))
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            BandcampTimelineLane()
                .frame(maxWidth: 640)

            HStack(spacing: 18) {
                self.chromeButton(systemImage: "list.bullet", label: String(localized: "Up Next"), isOn: self.presenter.showsUpNext) {
                    self.presenter.showsUpNext.toggle()
                }
                Spacer().frame(width: 18)
                self.chromeButton(systemImage: "backward.fill", label: String(localized: "Previous")) {
                    self.player.previous()
                }
                Button {
                    HapticService.playback()
                    self.player.playPause()
                } label: {
                    Image(systemName: self.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .frame(width: 64, height: 64)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .compatGlass(interactive: true, in: .circle)
                .accessibilityLabel(self.player.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
                self.chromeButton(systemImage: "forward.fill", label: String(localized: "Next")) {
                    self.player.next()
                }
                .disabled(!self.player.hasNext)
                Spacer().frame(width: 18)
                self.chromeButton(systemImage: "record.circle", label: String(localized: "Where to buy")) {
                    guard let track = self.track else { return }
                    VinylFinderPresenter.shared.present(VinylQuery(
                        artist: track.artist,
                        title: track.albumTitle ?? track.title,
                        sourceURL: track.albumURL
                    ))
                }
                .disabled(self.track == nil)
            }

            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { self.player.volume }, set: { self.player.volume = $0 }),
                    in: 0 ... 1
                )
                .frame(width: 160)
                .tint(.white)
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .frame(maxWidth: 760)
        .compatGlass(in: .rect(cornerRadius: 26))
    }

    private var upNextPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(localized: "Up Next"))
                    .font(.headline)
                Spacer()
                Button {
                    self.presenter.showsUpNext = false
                } label: {
                    Image(systemName: "sidebar.trailing")
                }
                .buttonStyle(.plain)
                .help(String(localized: "Hide Up Next"))
            }
            .padding(18)

            if let track = self.track {
                self.queueRow(track: track, index: nil, isCurrent: true)
                    .padding(.horizontal, 10)
                Divider().padding(.vertical, 6)
            }

            if self.player.upNext.isEmpty {
                Text(String(localized: "Nothing else in the queue."))
                    .foregroundStyle(.secondary)
                    .padding(18)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(self.player.upNext, id: \.index) { entry in
                            self.queueRow(track: entry.track, index: entry.index, isCurrent: false)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 18)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.black.opacity(0.35))
    }

    private func queueRow(track: BandcampTrack, index: Int?, isCurrent: Bool) -> some View {
        Button {
            if let index {
                HapticService.playback()
                self.player.play(queueIndex: index)
            }
        } label: {
            HStack(spacing: 10) {
                BandcampArtwork(url: track.artURL, cornerRadius: 4, targetSize: CGSize(width: 96, height: 96))
                    .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 13, weight: isCurrent ? .bold : .medium))
                        .foregroundStyle(isCurrent ? BandcampStyle.accent : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isCurrent, self.player.isPlaying {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(BandcampStyle.accent)
                } else {
                    Text(Duration.seconds(track.duration).formatted(.time(pattern: .minuteSecond)))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(isCurrent ? Color.white.opacity(0.08) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(index == nil)
    }

    private func chromeButton(
        systemImage: String,
        label: String,
        isOn: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isOn ? BandcampStyle.accent : .primary)
                .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .compatGlass(interactive: true, in: .circle)
        .help(label)
        .accessibilityLabel(label)
    }

    private func registerActivity() {
        self.lastActivity = .now
        if !self.controlsVisible {
            self.controlsVisible = true
        }
    }
}
