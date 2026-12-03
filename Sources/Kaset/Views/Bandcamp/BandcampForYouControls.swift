import SwiftUI

struct BandcampForYouControls: View {
    @Bindable var model: BandcampForYouModel
    @Binding var showsSeedPicker: Bool

    @State private var showsOptions = false
    @State private var shuffleTaps = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CompatGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    self.modePicker
                    self.seedMenu
                    self.optionsButton
                    self.shuffleButton
                    Spacer(minLength: 8)
                    self.caption
                }
            }
            if !self.model.options.activeFilterChips.isEmpty {
                self.filterChips
            }
            if let record = self.model.options.record {
                self.breadcrumb(record)
            }
        }
    }

    private var modePicker: some View {
        Picker(String(localized: "Mode"), selection: self.$model.options.mode) {
            ForEach(BandcampForYouMode.allCases) { mode in
                Label(mode.label, systemImage: mode.symbol)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .padding(3)
        .compatGlass(in: .capsule)
    }

    private var seedMenu: some View {
        Menu {
            ForEach(BandcampForYouSeedSource.allCases) { source in
                Toggle(isOn: Binding(
                    get: { self.model.options.record == nil && self.model.options.effectiveSources.contains(source) },
                    set: { _ in self.model.toggleSource(source) }
                )) {
                    Text(source.label)
                }
            }
            Divider()
            Button(String(localized: "Choose a record…")) {
                self.showsSeedPicker = true
            }
        } label: {
            Label(String(localized: "From: \(self.model.options.sourcesSummary)"), systemImage: "square.stack.3d.up")
                .lineLimit(1)
        }
        .menuStyle(.button)
        .fixedSize()
        .help(String(localized: "Choose the records your picks start from"))
    }

    private var optionsButton: some View {
        Button {
            self.showsOptions.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
                .overlay(alignment: .topTrailing) {
                    if !self.model.options.isDefault {
                        Circle()
                            .fill(BandcampStyle.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: 4, y: -3)
                    }
                }
        }
        .help(String(localized: "Options"))
        .accessibilityLabel(String(localized: "Options"))
        .popover(isPresented: self.$showsOptions, arrowEdge: .bottom) {
            BandcampForYouOptionsForm(model: self.model)
        }
    }

    private var shuffleButton: some View {
        Button {
            self.shuffleTaps += 1
            Task {
                await self.model.shuffle()
            }
        } label: {
            Label(String(localized: "Shuffle"), systemImage: "shuffle")
                .symbolEffect(.bounce, value: self.shuffleTaps)
        }
        .disabled(self.model.isShuffling)
        .help(String(localized: "Shuffle picks (⇧⌘R)"))
    }

    @ViewBuilder
    private var caption: some View {
        switch self.model.phase {
        case let .loading(done, total):
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                if total > 0 {
                    Text(String(localized: "Digging \(done)/\(total)"))
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        default:
            if let updatedAt = self.model.updatedAt {
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    Text(String(localized: "Updated \(updatedAt.formatted(.relative(presentation: .named)))"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(self.model.options.activeFilterChips) { chip in
                    Button {
                        self.model.options.clear(chip)
                    } label: {
                        HStack(spacing: 4) {
                            Text(self.model.options.label(for: chip))
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(BandcampStyle.accent, in: .capsule)
                    .foregroundStyle(.white)
                    .help(String(localized: "Remove this filter"))
                }
            }
        }
    }

    private func breadcrumb(_ record: BandcampForYouRecordSeed) -> some View {
        HStack(spacing: 8) {
            if self.model.trail.count > 1 {
                Button {
                    self.model.back()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.plain)
                .help(String(localized: "Back"))
                .accessibilityLabel(String(localized: "Back"))
            }
            BandcampArtwork(url: record.artURL, cornerRadius: 4, targetSize: CGSize(width: 60, height: 60))
                .frame(width: 22, height: 22)
            Text(String(localized: "Digging from \(record.title)"))
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            if let artist = record.artist {
                Text(artist)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Button {
                self.model.clearRecord()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Clear"))
            .accessibilityLabel(String(localized: "Clear"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .compatGlass(in: .capsule)
    }
}

struct BandcampForYouOptionsForm: View {
    @Bindable var model: BandcampForYouModel

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Vinyl only"), isOn: self.$model.options.vinylOnly)
                Toggle(String(localized: "Hide what I own"), isOn: self.$model.options.hideOwned)
                Toggle(String(localized: "Hide my wishlist"), isOn: self.$model.options.hideWishlisted)
                Toggle(String(localized: "Hide what I've heard"), isOn: self.$model.options.hideHeard)
                Toggle(String(localized: "New names only"), isOn: self.$model.options.newNamesOnly)
                Toggle(String(localized: "Show fan comments"), isOn: self.$model.options.showsFanComments)
            }
            Section {
                Picker(String(localized: "Released"), selection: self.$model.options.freshness) {
                    ForEach(BandcampForYouFreshness.allCases) { freshness in
                        Text(freshness.label).tag(freshness)
                    }
                }
                Picker(String(localized: "Range"), selection: self.$model.options.range) {
                    ForEach(BandcampForYouRange.allCases) { range in
                        Text(range.label).tag(range)
                    }
                }
            }
            Section {
                Button(String(localized: "Reset options")) {
                    self.model.resetOptions()
                }
                .disabled(self.model.options.isDefault)
            }
        }
        .formStyle(.grouped)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}
