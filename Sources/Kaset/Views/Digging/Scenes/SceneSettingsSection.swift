import SwiftUI

struct SceneSettingsSection: View {
    @AppStorage(SceneSettings.scopeKey) private var scope: SceneScope = .myCities
    @AppStorage(SceneSettings.radiusKey) private var radius = SceneSettings.defaultRadiusKm
    @AppStorage(SceneSettings.horizonKey) private var horizon = SceneSettings.defaultHorizonDays
    @AppStorage(SceneSettings.raEnabledKey) private var raEnabled = false
    @AppStorage(SceneSettings.musicBrainzEnabledKey) private var musicBrainzEnabled = true
    @AppStorage(SceneSettings.bandcampShowsEnabledKey) private var bandcampShowsEnabled = true
    @AppStorage(SceneSettings.discogsEnabledKey) private var discogsEnabled = true
    @AppStorage(SceneSettings.hideOmnipresentKey) private var hideOmnipresent = true
    @State private var seedSources = SceneSettings.seedSources
    @State private var showsRADisclosure = false
    @State private var showsPlaces = false
    @State private var confirmsClear = false
    @State private var keepsPins = true
    @State private var tokenStore = DiscogsTokenStore.shared

    var body: some View {
        Section {
            HStack {
                Text(String(localized: "Home places"))
                Spacer()
                Text(SceneSettings.homePlaces.map(\.name).joined(separator: ", "))
                    .foregroundStyle(.secondary)
                Button(String(localized: "Edit…")) {
                    self.showsPlaces = true
                }
            }
            Picker(String(localized: "Where"), selection: self.$scope) {
                ForEach(SceneScope.allCases) { scope in
                    Text(scope.displayName).tag(scope)
                }
            }
            Picker(String(localized: "Radius"), selection: self.$radius) {
                ForEach(SceneSettings.radiusChoices, id: \.self) { value in
                    Text(Measurement(value: value, unit: UnitLength.kilometers).formatted(.measurement(width: .abbreviated))).tag(value)
                }
            }
            Picker(String(localized: "Look ahead"), selection: self.$horizon) {
                ForEach(SceneSettings.horizonChoices, id: \.self) { days in
                    Text(String(localized: "\(days) days")).tag(days)
                }
            }
            Toggle(String(localized: "Hide headliners who play everywhere"), isOn: self.$hideOmnipresent)
        } header: {
            Text(String(localized: "Next nights & Scenes"))
        } footer: {
            Text(String(localized: "The radius applies when a home place and an event both have coordinates; otherwise Kaset matches the city name."))
        }

        Section(String(localized: "Seed Next nights from")) {
            ForEach(SceneSeedOrigin.allCases) { origin in
                Toggle(origin.displayName, isOn: Binding(
                    get: { self.seedSources.contains(origin) },
                    set: { isOn in
                        if isOn {
                            self.seedSources.insert(origin)
                        } else {
                            self.seedSources.remove(origin)
                        }
                        SceneSettings.seedSources = self.seedSources
                    }
                ))
            }
        }

        Section {
            Toggle(isOn: self.$musicBrainzEnabled) { Text(verbatim: "MusicBrainz") }
            Toggle(String(localized: "Shows on Bandcamp pages"), isOn: self.$bandcampShowsEnabled)
            Toggle(isOn: self.$discogsEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Discogs")
                    Text(self.tokenStore.hasToken ? String(localized: "Uses your Discogs token") : String(localized: "Needs a Discogs token (above)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: Binding(
                get: { self.raEnabled && SceneSettings.isRAEnabled },
                set: { isOn in
                    if isOn {
                        self.showsRADisclosure = true
                    } else {
                        SceneSettings.disableRA()
                        self.raEnabled = false
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Resident Advisor"))
                    Text(String(localized: "Off by default. Slow, cached, read-only lookups."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button(String(localized: "Clear scene cache…"), role: .destructive) {
                self.confirmsClear = true
            }
        } header: {
            Text(String(localized: "Event sources"))
        } footer: {
            Text(String(localized: "Shotgun, Dice, Bandsintown and Songkick have no usable public API, so Kaset only offers search links to them."))
        }
        .sheet(isPresented: self.$showsRADisclosure) {
            SceneRADisclosureSheet { accepted in
                if accepted {
                    SceneSettings.enableRA()
                    self.raEnabled = true
                }
                self.showsRADisclosure = false
            }
        }
        .sheet(isPresented: self.$showsPlaces) {
            SceneHomePlacesSheet()
        }
        .confirmationDialog(String(localized: "Clear the scene cache?"), isPresented: self.$confirmsClear) {
            Button(String(localized: "Clear, keep confirmed artists"), role: .destructive) {
                Task { await SceneStore.shared.clear(keepingPins: true) }
            }
            Button(String(localized: "Clear everything"), role: .destructive) {
                Task { await SceneStore.shared.clear(keepingPins: false) }
            }
        } message: {
            Text(String(localized: "Cached events, line-ups and matches are removed. They are fetched again when needed."))
        }
    }
}

struct SceneRADisclosureSheet: View {
    let completion: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Turn on Resident Advisor lookups?"))
                .font(.headline)
            Text(String(localized: "Resident Advisor's terms (4.4(a) and 4.4(f)) do not allow automated access to its website without its written permission. Kaset would send low-volume, read-only lookups from this Mac (at most 30 requests in 10 minutes, cached), with an honest app name, no account and no cookies. Turning this on is your own choice, for personal use. Kaset turns it off again if Resident Advisor refuses a request."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Link(String(localized: "Read Resident Advisor's terms"), destination: URL(string: "https://ra.co/terms") ?? URL(fileURLWithPath: "/"))
            HStack {
                Spacer()
                Button(String(localized: "Keep it off")) {
                    self.completion(false)
                }
                .keyboardShortcut(.cancelAction)
                Button(String(localized: "Turn on")) {
                    self.completion(true)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
