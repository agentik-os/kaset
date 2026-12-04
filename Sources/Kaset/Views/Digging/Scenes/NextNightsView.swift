import SwiftUI

struct NextNightsView: View {
    let host: DiggingHost

    @State private var model = NextNightsModel.shared
    @AppStorage(SceneSettings.scopeKey) private var scope: SceneScope = .myCities
    @AppStorage(SceneSettings.thinNoticeDismissedKey) private var thinNoticeDismissed = false
    @AppStorage(SceneSettings.homePlacesKey) private var placesData = Data()
    @Environment(YouTubeViewModelStore.self) private var youtubeStore: YouTubeViewModelStore?
    @State private var showsPlaces = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                self.header
                if !SceneSettings.isRAEnabled, !self.thinNoticeDismissed {
                    self.thinNotice
                }
                if let result = self.model.result {
                    self.content(result)
                } else if self.model.isLoading {
                    SceneLoadingRow(text: String(localized: "Looking for nights with the artists you listen to…"))
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(String(localized: "Next nights"))
        .task {
            await self.model.load(youtubeClient: self.youtubeStore?.client)
        }
        .onChange(of: self.scope) { _, _ in
            Task { await self.model.replan() }
        }
        .onChange(of: self.placesData) { _, _ in
            Task { await self.model.replan() }
        }
        .sheet(isPresented: self.$showsPlaces) {
            SceneHomePlacesSheet()
        }
    }

    private var places: [SceneHomePlace] {
        SceneSettings.homePlaces
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Next nights"))
                        .font(.largeTitle.bold())
                    Text(String(localized: "Upcoming nights and festivals with the artists you follow, buy, save and play."))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if self.model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                }
                Button {
                    Task { await self.model.load(force: true, youtubeClient: self.youtubeStore?.client) }
                } label: {
                    Label(String(localized: "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(self.model.isLoading)
            }
            HStack(spacing: 8) {
                Button {
                    self.showsPlaces = true
                } label: {
                    Label(
                        self.places.isEmpty ? String(localized: "Add your city") : self.places.map(\.name).joined(separator: ", "),
                        systemImage: "mappin.and.ellipse"
                    )
                }
                .buttonStyle(.bordered)
                Picker(String(localized: "Where"), selection: self.$scope) {
                    ForEach(SceneScope.allCases) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if let updated = self.model.updatedAt {
                    Text(String(localized: "Updated \(updated.formatted(.relative(presentation: .named)))"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var thinNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Resident Advisor is off. Club nights are only partly covered."))
                    .font(.callout.weight(.medium))
                Text(String(localized: "Kaset reads MusicBrainz and the shows listed on Bandcamp pages. You can turn on Resident Advisor lookups in Settings → Digging."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                self.thinNoticeDismissed = true
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Dismiss"))
        }
        .padding(12)
        .compatGlass(in: .rect(cornerRadius: 12))
    }

    @ViewBuilder
    private func content(_ result: SceneNextNightsResult) -> some View {
        let today = SceneDay(date: Date(), calendar: .current)
        let thisWeek = result.plan.nights.filter { NextNightsPlanner.weekBucket($0.event.day, today: today) == 0 }
        let later = result.plan.nights.filter { NextNightsPlanner.weekBucket($0.event.day, today: today) == 1 }
        if result.plan.nights.isEmpty, result.plan.festivals.isEmpty {
            ContentUnavailableView {
                Label(String(localized: "No nights found yet"), systemImage: "calendar")
            } description: {
                Text(self.emptyText(result))
            }
        }
        if !thisWeek.isEmpty {
            self.section(String(localized: "This week"), thisWeek)
        }
        if !later.isEmpty {
            self.section(String(localized: "Next weeks"), later)
        }
        if !result.plan.festivals.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SceneSectionTitle(title: String(localized: "Festivals"))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(result.plan.festivals) { match in
                            SceneFestivalCard(match: match)
                        }
                    }
                }
            }
        }
        if !result.possible.isEmpty {
            self.possibleSection(result.possible)
        }
        if result.raRefused {
            Text(String(localized: "Resident Advisor refused the request. It stays off until Kaset restarts."))
                .font(.caption)
                .foregroundStyle(.orange)
        }
        SceneAttributionFooter(sources: Set(result.sourcesSearched))
        Text(String(localized: "Based on \(self.model.seedCount) artists from your listening."))
            .font(.caption2)
            .foregroundStyle(.tertiary)
    }

    private func emptyText(_ result: SceneNextNightsResult) -> String {
        if result.seeds.isEmpty {
            return String(localized: "Follow artists on Bandcamp, save finds or listen on YouTube Music, then refresh.")
        }
        let searched = result.sourcesSearched.map(\.displayName).joined(separator: ", ")
        return String(localized: "Sources searched: \(searched)")
    }

    private func section(_ title: String, _ matches: [SceneNightMatch]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SceneSectionTitle(title: title)
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(matches) { match in
                    SceneEventRow(
                        event: match.event,
                        seeds: match.seeds,
                        reason: match.reason,
                        origin: match.seeds.first?.artist
                    )
                    Divider()
                }
            }
        }
    }

    private func possibleSection(_ matches: [ScenePossibleMatch]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SceneSectionTitle(
                title: String(localized: "Possible matches"),
                subtitle: String(localized: "Same name, but no source confirms it is the same artist.")
            )
            ForEach(matches) { match in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(String(localized: "Is this \(match.seed.artist.name)?"))
                            .font(.callout.weight(.semibold))
                        if let url = match.candidate.url {
                            Button(match.candidate.source.displayName) {
                                NSWorkspace.shared.open(url)
                            }
                            .buttonStyle(.link)
                        }
                        Spacer()
                        Button(String(localized: "Confirm")) {
                            Task { await self.model.confirm(match) }
                        }
                        Button(String(localized: "Not this artist")) {
                            Task { await self.model.reject(match) }
                        }
                    }
                    ForEach(match.events.prefix(3)) { event in
                        SceneEventRow(event: event)
                    }
                }
                .padding(10)
                .compatGlass(in: .rect(cornerRadius: 12))
            }
        }
    }
}

struct SceneFestivalCard: View {
    let match: SceneNightMatch

    var body: some View {
        NavigationLink(value: SceneRoute.event(self.match.event.id, origin: self.match.seeds.first?.artist)) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [PackageResourceLookup.brandAccent.opacity(0.6), PackageResourceLookup.brandAccent.opacity(0.15)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Text(self.match.event.day.map(SceneProximityEngine.format) ?? "")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(8)
                }
                .frame(width: 220, height: 110)
                .clipShape(.rect(cornerRadius: 10))
                Text(self.match.event.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                Text(self.match.event.venue?.placeLine ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(self.match.reason)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(width: 220, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SceneHomePlacesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var places = SceneSettings.homePlaces
    @State private var name = ""
    @State private var countryCode = Locale.current.region?.identifier ?? ""
    @State private var suggestions: [SceneHomePlace] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Home places"))
                .font(.headline)
            Text(String(localized: "Next nights keeps events in these cities or countries."))
                .font(.caption)
                .foregroundStyle(.secondary)
            List {
                ForEach(self.places) { place in
                    HStack {
                        Text(place.name)
                        if let code = place.countryCode {
                            Text(SceneIdentity.countryName(for: code))
                                .foregroundStyle(.secondary)
                        }
                        if place.raAreaID != nil {
                            SceneTag(text: "RA")
                        }
                        Spacer()
                        Button(role: .destructive) {
                            self.places.removeAll { $0.id == place.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .frame(minHeight: 120)
            HStack {
                TextField(String(localized: "City"), text: self.$name)
                    .onSubmit { self.add(SceneHomePlace(name: self.name, countryCode: self.countryCode.isEmpty ? nil : self.countryCode)) }
                Picker(String(localized: "Country"), selection: self.$countryCode) {
                    ForEach(Self.countryCodes, id: \.self) { code in
                        Text(SceneIdentity.countryName(for: code)).tag(code)
                    }
                }
                .frame(width: 200)
                Button(String(localized: "Add")) {
                    self.add(SceneHomePlace(name: self.name, countryCode: self.countryCode.isEmpty ? nil : self.countryCode))
                }
                .disabled(self.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !self.suggestions.isEmpty {
                HStack {
                    Text(String(localized: "Resident Advisor areas:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(self.suggestions) { place in
                        Button(place.name + (place.countryCode.map { " (\($0))" } ?? "")) {
                            self.add(place)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) {
                    self.dismiss()
                }
                Button(String(localized: "Save")) {
                    SceneSettings.homePlaces = self.places
                    self.dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 420)
        .task(id: self.name) {
            guard SceneSettings.isRAEnabled, self.name.count >= 3 else {
                self.suggestions = []
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self.suggestions = await SceneRepository.shared.areas(matching: self.name)
        }
    }

    private func add(_ place: SceneHomePlace) {
        var place = place
        place.name = place.name.trimmingCharacters(in: .whitespaces)
        guard !place.name.isEmpty, !self.places.contains(where: { $0.id == place.id }) else { return }
        self.places.append(place)
        self.name = ""
        self.suggestions = []
    }

    private static let countryCodes: [String] = Locale.Region.isoRegions
        .map(\.identifier)
        .filter { $0.count == 2 }
        .sorted { SceneIdentity.countryName(for: $0) < SceneIdentity.countryName(for: $1) }
}
