import SwiftUI

struct BandcampForYouView: View {
    private let account = BandcampAccount.shared
    @Bindable private var model: BandcampForYouModel = .shared
    @State private var showsSignIn = false
    @State private var showsSeedPicker = false
    @State private var queueBuilder = BandcampReleaseQueueBuilder()
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let fan = self.account.fan {
                self.content(fan: fan)
            } else if self.account.state == .unknown {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let reason = self.account.unreachableReason {
                BandcampUnreachableView(reason: reason)
            } else {
                ContentUnavailableView {
                    Label(String(localized: "For you"), systemImage: "wand.and.stars")
                } description: {
                    Text(String(localized: "Sign in to Bandcamp to get releases, artists and labels picked from what you bought and wishlisted."))
                } actions: {
                    Button(String(localized: "Sign in to Bandcamp")) {
                        self.showsSignIn = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(String(localized: "For you"))
        .sheet(isPresented: self.$showsSignIn) {
            BandcampSignInSheet()
        }
        .onAppear {
            self.model.isVisible = true
        }
        .onDisappear {
            self.model.isVisible = false
        }
    }

    private var swapAnimation: Animation {
        self.reduceMotion ? .easeInOut(duration: 0.2) : AppAnimation.smooth
    }

    private func content(fan: BandcampFan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                BandcampForYouControls(model: self.model, showsSeedPicker: self.$showsSeedPicker)
                self.banners
                self.mainContent
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .bottom) {
            if let toast = self.model.lastHidden {
                BandcampForYouUndoToast(toast: toast) {
                    self.model.undoHide()
                } onDismiss: {
                    self.model.dismissToast()
                }
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(AppAnimation.smooth, value: self.model.lastHidden)
        .focusable()
        .focused(self.$isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            guard self.model.hero.count > 1 else { return .ignored }
            withAnimation(self.swapAnimation) {
                self.model.moveHero(by: press.key == .leftArrow ? -1 : 1)
            }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "pdxPDX ")) { press in
            self.handleKey(press.characters.lowercased())
        }
        .task(id: fan.id) {
            self.model.appear(fan: fan)
            self.isFocused = true
        }
        .onChange(of: self.account.libraryRevision) { _, _ in
            self.model.libraryChanged()
        }
        .sheet(isPresented: self.$showsSeedPicker) {
            BandcampForYouSeedPicker(model: self.model)
        }
    }

    private func handleKey(_ key: String) -> KeyPress.Result {
        if key == " " {
            guard BandcampPlayerService.shared.currentTrack != nil else { return .ignored }
            BandcampPlayerService.shared.playPause()
            return .handled
        }
        guard let pick = self.model.currentHero else { return .ignored }
        switch key {
        case "p":
            self.model.togglePreview(pick, in: self.model.hero)
        case "d":
            self.model.dig(from: pick)
        case "x":
            self.model.hide(pick, scope: .release)
        default:
            return .ignored
        }
        return .handled
    }

    @ViewBuilder
    private var banners: some View {
        if let notice = self.model.notice {
            Label(notice, systemImage: "tortoise")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if self.model.newPicksReady {
            Button {
                withAnimation(self.swapAnimation) {
                    self.model.showNewPicks()
                }
            } label: {
                Label(String(localized: "New picks ready"), systemImage: "arrow.clockwise")
            }
            .compatGlassProminentButton()
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if self.model.hasContent {
            BandcampForYouHero(model: self.model)
            LazyVStack(alignment: .leading, spacing: 28) {
                ForEach(self.model.sections) { section in
                    BandcampForYouSectionView(section: section, model: self.model, queueBuilder: self.queueBuilder)
                }
                if self.model.options.mode == .mix, !self.model.sellers.isEmpty {
                    BandcampSellerRow(title: String(localized: "Artists & labels you don't follow yet"), sellers: self.model.sellers)
                }
            }
        } else {
            switch self.model.phase {
            case .idle, .loading:
                BandcampForYouHeroSkeleton()
                BandcampGridSkeleton(count: 8)
            case let .failed(message):
                ContentUnavailableView {
                    Label(message, systemImage: "exclamationmark.triangle")
                } actions: {
                    Button(String(localized: "Retry")) {
                        self.model.refresh()
                    }
                }
                .frame(maxWidth: .infinity)
            case .ready:
                self.emptyState
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if self.model.seeds.isEmpty, self.model.options.record == nil {
            ContentUnavailableView {
                Label(String(localized: "For you"), systemImage: "wand.and.stars")
            } description: {
                Text(String(localized: "Nothing to suggest yet. Buy or wishlist a few records first."))
            }
            .frame(maxWidth: .infinity)
        } else {
            ContentUnavailableView {
                Label(String(localized: "Nothing matches these options."), systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(String(localized: "Loosen the filters or pick other seeds."))
            } actions: {
                Button(String(localized: "Reset options")) {
                    self.model.resetOptions()
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
