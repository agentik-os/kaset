import SwiftUI

struct DiggingSettingsView: View {
    @State private var tokenStore = DiscogsTokenStore.shared
    @State private var tokenInput = ""
    @State private var status: String?
    @State private var isChecking = false
    @AppStorage(VinylSettings.currencyKey) private var currency = VinylSettings.defaultCurrency
    @AppStorage(DiscogsWantlistSettings.enabledKey) private var wantlistEnabled = false

    var body: some View {
        Form {
            Section {
                if self.tokenStore.hasToken {
                    HStack {
                        Label(String(localized: "Discogs is connected"), systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        Button(String(localized: "Check")) {
                            Task {
                                await self.check(self.tokenStore.token)
                            }
                        }
                        .disabled(self.isChecking)
                        Button(String(localized: "Disconnect"), role: .destructive) {
                            self.tokenStore.remove()
                            self.status = nil
                        }
                    }
                } else {
                    SecureField(String(localized: "Personal access token"), text: self.$tokenInput)
                    HStack {
                        Link(
                            String(localized: "Create a token on discogs.com"),
                            destination: URL(string: "https://www.discogs.com/settings/developers") ?? URL(fileURLWithPath: "/")
                        )
                        Spacer()
                        Button(String(localized: "Connect")) {
                            Task {
                                await self.connect()
                            }
                        }
                        .disabled(self.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || self.isChecking)
                    }
                }
                if self.isChecking {
                    ProgressView()
                        .controlSize(.small)
                } else if let status {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle(String(localized: "Offer “Add to Discogs wantlist”"), isOn: self.$wantlistEnabled)
                Text(String(localized: "Adds an action to the ♥ menu, to Where to buy and to Finds. Kaset adds a record only when you choose it, shows what was added and lets you undo."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Discogs")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "The token stays on this Mac. Kaset reads the Discogs catalogue and marketplace, and adds records to your wantlist only when you ask. It never buys or lists anything."))
                    Text(verbatim: "This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.")
                        .foregroundStyle(.tertiary)
                }
            }

            Section(String(localized: "Prices")) {
                Picker(String(localized: "Currency"), selection: self.$currency) {
                    ForEach(VinylSettings.currencies, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
            }

            DiggingMemorySettingsSection()

            SceneSettingsSection()
        }
        .formStyle(.grouped)
        .task {
            self.tokenStore.loadIfNeeded()
        }
    }

    private func connect() async {
        let token = self.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        self.isChecking = true
        defer { self.isChecking = false }
        do {
            let username = try await DiscogsClient.shared.verify(token: token)
            self.tokenStore.save(token)
            self.tokenInput = ""
            self.status = username.map { String(localized: "Connected as \($0).") }
        } catch {
            self.status = error.localizedDescription
        }
    }

    private func check(_ token: String?) async {
        guard let token else { return }
        self.isChecking = true
        defer { self.isChecking = false }
        do {
            let username = try await DiscogsClient.shared.verify(token: token)
            self.status = username.map { String(localized: "Connected as \($0).") }
        } catch {
            self.status = error.localizedDescription
        }
    }
}
