import DiggerKit
import SwiftUI

struct DiggerSettingsTabView: View {
    static var tabLabel: some View {
        Label {
            Text(verbatim: "DIGGER")
        } icon: {
            Image(systemName: "sparkle.magnifyingglass")
        }
    }

    @State private var settings = DiggerSettings.shared
    @State private var autonomy = DiggerAutonomy.shared
    @State private var helperService = DiggerHelperService.shared
    @State private var helperStatus: DiggerHelperStatus?
    @State private var helperReachable = false
    @State private var ollamaVersion: String?
    @State private var ollamaModels: [OllamaTags.Model] = []
    @State private var ollamaChecked = false
    @State private var grokInstalled = DiggerGrokLauncher.isInstalled

    var body: some View {
        Form {
            Section(String(localized: "Engine")) {
                Picker(String(localized: "Engine"), selection: self.$settings.engine) {
                    ForEach(DiggerEngineKind.allCases) { engine in
                        Text(engine.settingsLabel).tag(engine)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            self.autonomySection
            self.grokSection
            self.claudeSection
            self.codexSection
            self.ollamaSection
        }
        .formStyle(.grouped)
        .task {
            await self.refresh()
        }
    }

    private var autonomySection: some View {
        Section {
            Picker(String(localized: "When DIGGER wants to like, wishlist, follow or make a playlist"), selection: self.$autonomy.mode) {
                ForEach(DiggerAutonomy.Mode.allCases) { mode in
                    Text(mode.settingsLabel).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier(AccessibilityID.DiggerAutonomySettings.autonomyToggle)
            ForEach(DiggerAutonomy.Action.allCases) { action in
                Stepper(value: self.quotaBinding(action), in: DiggerAutonomy.quotaRange) {
                    LabeledContent(action.settingsLabel) {
                        Text(String(localized: "\(self.autonomy.used(action)) of \(self.autonomy.quota(action)) today"))
                            .monospacedDigit()
                    }
                }
                .disabled(!self.autonomy.isEnabled)
                .accessibilityIdentifier(AccessibilityID.DiggerAutonomySettings.quota(action))
            }
            Text(String(localized: "On by default: DIGGER likes, adds to your Bandcamp wishlist and follows on its own within these daily limits (30 likes, 15 wishlist adds, 10 follows, 3 playlists). Every action shows an Undo toast and an Undo button in the activity log. Lower a limit to 0 or choose Ask first to confirm each one. Past a limit, and for kasetctl or AppleScript calls, Kaset still asks. DIGGER never buys anything."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } header: {
            Text(String(localized: "Act on its own"))
        }
    }

    private func quotaBinding(_ action: DiggerAutonomy.Action) -> Binding<Int> {
        Binding {
            self.autonomy.quota(action)
        } set: { value in
            self.autonomy.setQuota(value, for: action)
        }
    }

    private var grokSection: some View {
        Section {
            if self.grokInstalled {
                Label(String(localized: "Grok Bot is installed."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label(String(localized: "Grok Bot isn't installed."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            TextField(String(localized: "Agent ID"), text: self.$settings.grokAgentID)
                .font(.system(.body, design: .monospaced))
            HStack {
                Button(String(localized: "Copy DIGGER instructions")) {
                    DiggerGrokLauncher.copy(DiggerPrompts.grokInstructions)
                }
                Button(String(localized: "Copy symlink command")) {
                    DiggerGrokLauncher.copy(DiggerGrokLauncher.symlinkCommand)
                }
            }
            Text(verbatim: DiggerGrokLauncher.kasetctlPath)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        } header: {
            Text(verbatim: "Grok Bot")
        }
    }

    private var claudeSection: some View {
        Section {
            switch self.helperService.status {
            case .unbundled:
                Text(String(localized: "Install from a packaged build (Scripts/build-app.sh)."))
                    .foregroundStyle(.secondary)
            case .enabled:
                Label(
                    self.helperReachable ? String(localized: "Helper running") : String(localized: "The helper is installed but not answering yet."),
                    systemImage: self.helperReachable ? "checkmark.circle.fill" : "clock"
                )
                .foregroundStyle(self.helperReachable ? .green : .orange)
            case .requiresApproval:
                Label(String(localized: "Approve the helper in System Settings → General → Login Items."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .notRegistered, .notFound:
                Label(String(localized: "Helper not installed"), systemImage: "xmark.circle")
                    .foregroundStyle(.secondary)
            }

            if let status = self.helperStatus {
                if status.claudePath == nil {
                    Text(String(localized: "Claude Code isn't installed."))
                        .foregroundStyle(.orange)
                } else if status.subscription {
                    Label(
                        [String(localized: "Signed in with a subscription"), status.subscriptionType, status.claudeVersion]
                            .compactMap(\.self).joined(separator: " · "),
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                    .foregroundStyle(.green)
                } else {
                    Text(String(localized: "Claude Code isn't signed in with a subscription."))
                        .foregroundStyle(.orange)
                }
                if let bundleID = status.bundleID, bundleID != Bundle.main.bundleIdentifier {
                    Text(verbatim: bundleID)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                if self.helperService.status == .enabled || self.helperService.status == .requiresApproval {
                    Button(String(localized: "Uninstall helper")) {
                        Task {
                            await self.helperService.unregister()
                            await self.refresh()
                        }
                    }
                } else {
                    Button(String(localized: "Install helper")) {
                        self.helperService.register()
                        Task {
                            try? await Task.sleep(for: .seconds(1))
                            await self.refresh()
                        }
                    }
                    .disabled(self.helperService.status == .unbundled)
                }
                if self.helperService.status == .requiresApproval {
                    Button(String(localized: "Open Login Items")) {
                        self.helperService.openSystemSettingsLoginItems()
                    }
                }
                Spacer()
                Button {
                    Task {
                        await self.refresh()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
            }
            if let error = self.helperService.lastError {
                Text(verbatim: error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            Picker(String(localized: "Model"), selection: self.$settings.claudeModel) {
                ForEach(DiggerHelperModel.allCases, id: \.self) { model in
                    Text(verbatim: model.rawValue.capitalized).tag(model)
                }
            }
            Text(String(localized: "Uses your Claude subscription through Claude Code. Kaset never uses an API key."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } header: {
            Text(verbatim: "Claude")
        }
    }

    private var codexSection: some View {
        Section {
            if let status = self.helperStatus {
                if status.codexPath == nil {
                    Text(String(localized: "The Codex CLI isn't installed."))
                        .foregroundStyle(.orange)
                } else if status.codexSubscription {
                    Label(
                        [String(localized: "Signed in with ChatGPT"), status.codexVersion].compactMap(\.self).joined(separator: " · "),
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                    .foregroundStyle(.green)
                } else {
                    Text(String(localized: "Codex isn't signed in with a ChatGPT plan."))
                        .foregroundStyle(.orange)
                }
            } else {
                Text(String(localized: "Install the helper above to use Codex."))
                    .foregroundStyle(.secondary)
            }
            TextField(String(localized: "Model"), text: self.$settings.codexModel, prompt: Text(String(localized: "Default")))
                .font(.system(.body, design: .monospaced))
            Text(String(localized: "Uses your ChatGPT plan through the Codex CLI. Kaset turns off Codex's shell, web search, connectors and plugins, and stops a chat that reaches for any other tool. Kaset never uses an API key."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } header: {
            Text(verbatim: "OpenAI (Codex)")
        }
    }

    private var ollamaSection: some View {
        Section {
            if let version = self.ollamaVersion {
                Label(String(localized: "Ollama is running") + " · \(version)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Picker(String(localized: "Model"), selection: self.ollamaModelBinding) {
                    Text(String(localized: "Automatic")).tag("")
                    ForEach(self.ollamaModels, id: \.name) { model in
                        Text(model.supportsTools ? model.name : model.name + " " + String(localized: "(no tool support)"))
                            .tag(model.name)
                            .selectionDisabled(!model.supportsTools)
                    }
                }
            } else if self.ollamaChecked {
                Label(String(localized: "Ollama isn't running."), systemImage: "xmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            Text(String(localized: "Local models run on your Mac and stay private, but smaller models often pick the wrong tool or make things up. A 20B+ model with tool support works best."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Toggle(String(localized: "Run data chores on Ollama"), isOn: self.$settings.choresOnOllama)
            Text(String(localized: "Ranking, duplicate checks, tag and list summaries run on the local model for every engine. When Ollama isn't running, Kaset uses simple built-in rules."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } header: {
            Text(verbatim: "Ollama")
        }
    }

    private var ollamaModelBinding: Binding<String> {
        Binding {
            self.settings.ollamaModel ?? ""
        } set: { value in
            self.settings.ollamaModel = value.isEmpty ? nil : value
        }
    }

    private func refresh() async {
        self.grokInstalled = DiggerGrokLauncher.isInstalled
        self.helperService.refresh()
        do {
            self.helperStatus = try await DiggerHelperConnection.shared.status()
            self.helperReachable = true
        } catch {
            self.helperStatus = nil
            self.helperReachable = false
        }
        let client = OllamaClient()
        self.ollamaVersion = try? await client.version()
        self.ollamaModels = await (try? client.tags().models) ?? []
        self.ollamaChecked = true
    }
}

extension AccessibilityID {
    enum DiggerAutonomySettings {
        static let autonomyToggle = "diggerSettings.autonomy.toggle"

        static func quota(_ action: DiggerAutonomy.Action) -> String {
            "diggerSettings.autonomy.quota.\(action.rawValue)"
        }
    }
}
