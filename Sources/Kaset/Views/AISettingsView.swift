import AppKit
import DiggerKit
import SwiftUI

struct AISettingsView: View {
    @State private var settings = AIProviderSettings.shared
    @State private var service = AIProviderService.shared
    @State private var installer = QwenInstaller.shared

    var body: some View {
        Form {
            self.providerSection
            self.statusSection
            self.ollamaSection
            self.featuresSection
        }
        .formStyle(.grouped)
        .task {
            await self.service.refresh()
        }
    }

    private var providerSection: some View {
        Section {
            Picker(String(localized: "Provider"), selection: self.$settings.engine) {
                ForEach(AIFeatureProvider.allCases) { provider in
                    Text(provider.settingsLabel).tag(provider.engine)
                }
                Text(DiggerEngineKind.grok.settingsLabel).tag(DiggerEngineKind.grok)
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier(AccessibilityID.AISettings.providerPicker)

            if self.settings.engine == .grok {
                Picker(String(localized: "In-app features use"), selection: self.$settings.featureProvider) {
                    ForEach(AIFeatureProvider.allCases) { provider in
                        Text(provider.settingsLabel).tag(provider)
                    }
                }
                .accessibilityIdentifier(AccessibilityID.AISettings.featureProviderPicker)
                Text(String(localized: "Grok Bot + DIGGER opens in Grok Bot, outside Kaset. The command bar, lyrics explanations, playlist Refine and queue analysis use the provider above."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "DIGGER and Kaset's AI features share this choice. Kaset never uses an API key: Claude Code and Codex use your subscriptions, and Ollama runs on your Mac."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } header: {
            Text(String(localized: "AI provider"))
        }
    }

    private var statusSection: some View {
        Section {
            ForEach(AIFeatureProvider.allCases) { provider in
                LabeledContent(provider.settingsLabel) {
                    self.statusLabel(self.service.status(provider))
                }
                .accessibilityIdentifier(AccessibilityID.AISettings.status(provider))
            }
            HStack {
                Text(String(localized: "Set up Claude Code and Codex in Settings → DIGGER."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task {
                        await self.service.refresh()
                    }
                } label: {
                    if self.service.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(String(localized: "Refresh"))
                    }
                }
                .disabled(self.service.isRefreshing)
                .accessibilityIdentifier(AccessibilityID.AISettings.refresh)
            }
        } header: {
            Text(String(localized: "Status"))
        }
    }

    @ViewBuilder
    private func statusLabel(_ status: AIProviderStatus) -> some View {
        switch status {
        case .unknown:
            ProgressView()
                .controlSize(.small)
        case let .ready(detail):
            Label(detail, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .lineLimit(2)
        case let .needsSetup(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .lineLimit(3)
        }
    }

    private var ollamaSection: some View {
        Section {
            switch AIInstallOffer.resolve(self.service.ollamaState) {
            case .none:
                if let model = self.service.ollamaState?.featureModel {
                    Label(String(localized: "Ready with \(model)"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            case .getOllama:
                Text(String(localized: "Ollama runs AI models on your Mac. It isn't installed yet. Download it, open it once, then come back to install Qwen."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Button(String(localized: "Get Ollama")) {
                    if let url = URL(string: OllamaSetupState.downloadURL) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .accessibilityIdentifier(AccessibilityID.AISettings.getOllama)
            case .openOllama:
                Text(String(localized: "Ollama is installed but not running. Open it, then press Refresh."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if let appURL = AIProviderService.liveOllamaAppURL() {
                    Button(String(localized: "Open Ollama")) {
                        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                    }
                    .accessibilityIdentifier(AccessibilityID.AISettings.openOllama)
                } else {
                    Text(verbatim: "ollama serve")
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
            case .installQwen:
                self.installQwenRows
            }
        } header: {
            Text(verbatim: "Ollama")
        }
    }

    @ViewBuilder
    private var installQwenRows: some View {
        Text(String(localized: "No Qwen model is installed. Install Qwen downloads \(self.installer.model) through Ollama. It is a large download, and Kaset shows its size as soon as Ollama reports it. Nothing downloads until you click."))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        switch self.installer.phase {
        case .idle:
            Button(String(localized: "Install Qwen")) {
                self.installer.start()
            }
            .accessibilityIdentifier(AccessibilityID.AISettings.installQwen)
        case let .running(status, completed, total):
            VStack(alignment: .leading, spacing: 4) {
                if let fraction = self.installer.phase.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
                HStack {
                    Text(verbatim: status)
                    Spacer()
                    if let total {
                        Text(verbatim: Self.byteText(completed ?? 0) + " / " + Self.byteText(total))
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            Button(String(localized: "Cancel")) {
                self.installer.cancel()
            }
        case .finished:
            Label(String(localized: "Qwen is installed."), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case let .failed(message):
            Text(verbatim: message)
                .font(.system(size: 11))
                .foregroundStyle(.red)
            Button(String(localized: "Try Again")) {
                self.installer.start()
            }
        }
    }

    private var featuresSection: some View {
        Section {
            Toggle(String(localized: "Enable AI Features"), isOn: self.$settings.featuresEnabled)
                .accessibilityIdentifier(AccessibilityID.AISettings.featuresToggle)
            HStack {
                Image(systemName: "command")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Command Bar"))
                Spacer()
                Text(String(localized: "⌘K"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "The command bar (⌘K), Explain lyrics, playlist Refine and queue analysis run on the provider above and answer in structured JSON. The command bar still handles simple commands when AI is off."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } header: {
            Text(String(localized: "Features"))
        }
    }

    private static func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

extension AccessibilityID {
    enum AISettings {
        static let providerPicker = "aiSettings.provider"
        static let featureProviderPicker = "aiSettings.featureProvider"
        static let refresh = "aiSettings.refresh"
        static let getOllama = "aiSettings.ollama.get"
        static let openOllama = "aiSettings.ollama.open"
        static let installQwen = "aiSettings.ollama.installQwen"
        static let featuresToggle = "aiSettings.enable"

        static func status(_ provider: AIFeatureProvider) -> String {
            "aiSettings.status.\(provider.rawValue)"
        }
    }
}
