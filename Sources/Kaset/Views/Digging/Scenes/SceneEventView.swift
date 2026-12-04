import SwiftUI

struct SceneEventView: View {
    let eventID: String
    let origin: SceneArtistRef?

    @State private var page = SceneLoader<SceneEventPage?>()
    @State private var selectedDay: String?
    @State private var whyItem: SceneProximity?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let loaded = self.page.value {
                    if let page = loaded {
                        self.header(page.event)
                        self.lineup(page)
                        self.suggestions(page)
                        if !page.otherEditions.isEmpty {
                            SceneEventSection(title: String(localized: "Other editions"), events: page.otherEditions, origin: self.origin, limit: 12)
                        }
                        SceneAttributionFooter(sources: Set(page.event.sources.map(\.source)))
                    } else {
                        ContentUnavailableView(String(localized: "This event is no longer in the cache"), systemImage: "calendar.badge.exclamationmark")
                    }
                } else {
                    SceneLoadingRow(text: String(localized: "Reading the line-up…"))
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(self.page.value??.event.title ?? "")
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await self.load(force: true) }
                } label: {
                    Label(String(localized: "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(self.page.isLoading)
            }
        }
        .task(id: self.eventID) {
            await self.load(force: false)
        }
        .sheet(item: self.$whyItem) { proximity in
            SceneWhySheet(
                title: proximity.candidate.name,
                documented: proximity.topContexts.map { hit in
                    [hit.context.title, hit.context.place, hit.context.day.map(SceneProximityEngine.format), hit.context.source.displayName]
                        .compactMap(\.self).joined(separator: " · ")
                },
                computed: [SceneProximityEngine.reason(for: proximity)],
                score: proximity.score,
                independentContexts: proximity.independentContexts
            )
        }
    }

    private func load(force: Bool) async {
        let id = self.eventID
        let origin = self.origin
        await self.page.load(key: id, force: force) {
            await SceneRepository.shared.eventPage(id, origin: origin, force: force)
        }
    }

    private func header(_ event: SceneEvent) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                if let flyer = event.flyerURL {
                    BandcampArtwork(url: flyer, cornerRadius: 12)
                        .frame(maxWidth: 260, maxHeight: 260)
                } else {
                    LinearGradient(
                        colors: [PackageResourceLookup.brandAccent.opacity(0.55), PackageResourceLookup.brandAccent.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 90)
                    .clipShape(.rect(cornerRadius: 12))
                }
            }
            HStack(spacing: 8) {
                Text(event.title)
                    .font(.largeTitle.bold())
                    .lineLimit(3)
                if event.isFestival {
                    SceneTag(text: String(localized: "Festival"))
                }
            }
            HStack(spacing: 10) {
                if let day = event.day {
                    Label(self.dateLine(event, day: day), systemImage: "calendar")
                }
                if event.datePrecision == .inferredYear {
                    Text(String(localized: "Year inferred"))
                        .foregroundStyle(.orange)
                } else if event.startTime == nil, event.datePrecision == .localTimeOnly {
                    Text(String(localized: "Local time"))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            HStack(spacing: 8) {
                if let venue = event.venue {
                    NavigationLink(value: SceneRoute.venue(venue)) {
                        Label(venue.placeLine, systemImage: "building.2")
                    }
                    .buttonStyle(.bordered)
                }
                ForEach(event.promoters) { promoter in
                    NavigationLink(value: SceneRoute.promoter(promoter)) {
                        Label(promoter.name, systemImage: promoter.isFestival ? "tent" : "megaphone")
                    }
                    .buttonStyle(.bordered)
                }
                if let parent = event.parentID {
                    NavigationLink(value: SceneRoute.event(parent, origin: self.origin)) {
                        Label(event.parentTitle ?? String(localized: "Festival"), systemImage: "arrow.up.forward.square")
                    }
                    .buttonStyle(.bordered)
                }
            }
            HStack(spacing: 8) {
                SceneSourceBadges(sources: event.sources.map(\.source))
                Menu {
                    ForEach(self.openLinks(event)) { link in
                        Button(link.title) {
                            NSWorkspace.shared.open(link.url)
                        }
                    }
                } label: {
                    Label(String(localized: "Open on…"), systemImage: "arrow.up.right.square")
                }
                .menuStyle(.button)
                .fixedSize()
                SceneLinkOutMenu(query: event.title, city: event.venue?.city)
            }
        }
    }

    private func dateLine(_ event: SceneEvent, day: SceneDay) -> String {
        var parts = [SceneProximityEngine.format(day)]
        if let end = event.endDay, end != day {
            parts.append("– " + SceneProximityEngine.format(end))
        }
        if let start = event.startTime {
            parts.append(start + (event.endTime.map { "–\($0)" } ?? ""))
        }
        return parts.joined(separator: " ")
    }

    private func openLinks(_ event: SceneEvent) -> [SceneLink] {
        var links: [SceneLink] = []
        for record in event.sources {
            if let url = record.url {
                links.append(SceneLink(title: record.source.displayName, url: url))
            }
        }
        if let info = event.infoURL, !links.contains(where: { $0.url == info }) {
            links.append(SceneLink(title: info.host() ?? info.absoluteString, url: info))
        }
        if let official = event.officialURL {
            links.append(SceneLink(title: String(localized: "Official page"), url: official))
        }
        return links
    }

    @ViewBuilder
    private func lineup(_ page: SceneEventPage) -> some View {
        let days = page.edition.days.filter { day in day.stages.contains { !$0.slots.isEmpty } }
        VStack(alignment: .leading, spacing: 12) {
            SceneSectionTitle(
                title: String(localized: "Line-up"),
                subtitle: page.event.hasFullLineup ? nil : String(localized: "Partial: only the artists Kaset has seen at this event")
            )
            if days.count > 1 {
                Picker(String(localized: "Day"), selection: Binding(
                    get: { self.selectedDay ?? days.first?.id ?? "" },
                    set: { self.selectedDay = $0 }
                )) {
                    ForEach(days) { day in
                        Text(day.title).tag(day.id)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            let day = days.first { $0.id == (self.selectedDay ?? days.first?.id) } ?? days.first
            if let day {
                SceneLineupGrid(day: day, origin: self.origin)
            } else {
                Text(String(localized: "No line-up published in the sources yet."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func suggestions(_ page: SceneEventPage) -> some View {
        if !page.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SceneSectionTitle(
                    title: String(localized: "Artists you might like from this lineup"),
                    subtitle: String(localized: "Close to the artists you know here, in other documented contexts")
                )
                ForEach(page.suggestions) { proximity in
                    HStack(alignment: .top, spacing: 10) {
                        SceneArtistChip(ref: proximity.candidate)
                        Text(SceneProximityEngine.reason(for: proximity))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                        Spacer()
                        Button(String(localized: "Why?")) {
                            self.whyItem = proximity
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
            }
        }
        if !page.alsoOnLineup.isEmpty, !page.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SceneSectionTitle(title: String(localized: "Also on this lineup"))
                DigFlowLayout(spacing: 6) {
                    ForEach(page.alsoOnLineup) { ref in
                        SceneArtistChip(ref: ref)
                    }
                }
            }
        }
    }
}

struct SceneLineupGrid: View {
    let day: SceneFestivalDay
    let origin: SceneArtistRef?

    var body: some View {
        if self.day.stages.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(self.day.stages) { stage in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(stage.name)
                                .font(.headline)
                            ForEach(stage.slots) { slot in
                                self.slotRow(slot)
                            }
                        }
                        .padding(10)
                        .frame(width: 230, alignment: .topLeading)
                        .compatGlass(in: .rect(cornerRadius: 12))
                    }
                }
            }
        } else if let stage = self.day.stages.first {
            if stage.slots.contains(where: { $0.start != nil }) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(stage.slots) { slot in
                        self.slotRow(slot)
                    }
                }
            } else {
                DigFlowLayout(spacing: 6) {
                    ForEach(self.groups(stage.slots), id: \.first?.id) { group in
                        if group.count > 1 {
                            HStack(spacing: 3) {
                                ForEach(Array(group.enumerated()), id: \.element.id) { index, slot in
                                    if index > 0 {
                                        Text(verbatim: "×")
                                            .foregroundStyle(.secondary)
                                    }
                                    self.chip(slot)
                                }
                                SceneTag(text: String(localized: "B2B"))
                            }
                        } else if let slot = group.first {
                            self.chip(slot)
                        }
                    }
                }
            }
        }
    }

    private func slotRow(_ slot: SceneSlot) -> some View {
        HStack(spacing: 8) {
            if let start = slot.start {
                Text(start + (slot.end.map { "–\($0)" } ?? ""))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 84, alignment: .leading)
            }
            self.chip(slot)
        }
    }

    @ViewBuilder
    private func chip(_ slot: SceneSlot) -> some View {
        if let artist = slot.artist {
            SceneArtistChip(ref: artist, isLive: slot.isLive)
        } else {
            SceneUnlinkedChip(name: slot.displayName, isLive: slot.isLive)
        }
    }

    private func groups(_ slots: [SceneSlot]) -> [[SceneSlot]] {
        var result: [[SceneSlot]] = []
        var indexByGroup: [Int: Int] = [:]
        for slot in slots {
            if let group = slot.b2bGroup {
                if let index = indexByGroup[group] {
                    result[index].append(slot)
                } else {
                    indexByGroup[group] = result.count
                    result.append([slot])
                }
            } else {
                result.append([slot])
            }
        }
        return result
    }
}

enum SceneListSubject: Hashable {
    case venue(SceneVenue)
    case promoter(ScenePromoter)
}

struct SceneEventListView: View {
    let subject: SceneListSubject

    @State private var list = SceneLoader<SceneEventList>()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(self.title)
                        .font(.largeTitle.bold())
                    if case let .venue(venue) = self.subject, let city = venue.city {
                        Text([city, venue.countryCode.map(SceneIdentity.countryName(for:))].compactMap(\.self).joined(separator: ", "))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        if let website = self.list.value?.website {
                            SceneExternalLinks(links: [SceneLink(title: String(localized: "Official page"), url: website)])
                        }
                        if let source = self.list.value?.sourceURL {
                            SceneExternalLinks(links: [SceneLink(title: String(localized: "Resident Advisor"), url: source)])
                        }
                        SceneLinkOutMenu(query: self.title)
                    }
                }
                if let list = self.list.value {
                    SceneEventSection(
                        title: String(localized: "Upcoming"),
                        events: list.upcoming,
                        emptyText: String(localized: "No upcoming dates in the sources that are turned on.")
                    )
                    if !list.topArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SceneSectionTitle(title: String(localized: "Resident Advisor lists as top artists"))
                            DigFlowLayout(spacing: 6) {
                                ForEach(list.topArtists) { ref in
                                    SceneArtistChip(ref: ref)
                                }
                            }
                        }
                    }
                    SceneEventSection(title: String(localized: "Past"), events: list.past, limit: 30)
                } else {
                    SceneLoadingRow(text: String(localized: "Reading events…"))
                }
            }
            .padding(BandcampLayout.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(self.title)
        .task(id: self.subject) {
            let subject = self.subject
            let key: String = switch subject {
            case let .venue(venue): venue.key
            case let .promoter(promoter): promoter.id
            }
            await self.list.load(key: key) {
                switch subject {
                case let .venue(venue): await SceneRepository.shared.venueList(venue)
                case let .promoter(promoter): await SceneRepository.shared.promoterList(promoter)
                }
            }
        }
    }

    private var title: String {
        switch self.subject {
        case let .venue(venue): venue.name
        case let .promoter(promoter): promoter.name
        }
    }
}
