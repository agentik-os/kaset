import DiggerKit
import SwiftUI

struct DiggerPanelOverlay: View {
    @State private var state = DiggerPanelState.shared

    var body: some View {
        if self.state.isPresented {
            VStack {
                DiggerPanelView(model: self.state.model)
                    .frame(maxHeight: .infinity)
                    .padding(.top, 12)
                    .padding(.bottom, 76)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            .padding(.trailing, 16)
        }
    }
}

struct DiggerPanelView: View {
    @Bindable var model: DiggerPanelModel
    @State private var settings = DiggerSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            self.header
            Divider()
                .opacity(0.5)
            if self.settings.engine == .grok {
                self.grokBody
            } else {
                self.transcript
                Divider()
                    .opacity(0.5)
                self.composer
            }
        }
        .frame(width: 400)
        .compatGlass(in: .rect(cornerRadius: 16))
        .task(id: self.settings.engine) {
            await self.model.refreshStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(verbatim: "DIGGER")
                .font(.system(size: 14, weight: .heavy))
                .tracking(1.5)
            DiggerStatusPill(status: self.model.status)
            Spacer()
            Button {
                self.model.newChat()
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "New chat"))
            Button {
                DiggerPanelState.shared.isPresented = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Close"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(self.model.transcript) { item in
                        switch item {
                        case let .message(message):
                            DiggerMessageRow(message: message)
                        case let .activity(entry):
                            DiggerToolCardView(entry: entry, engine: self.settings.engine)
                        }
                    }
                    if self.model.isSending {
                        ProgressView()
                            .controlSize(.small)
                            .padding(.vertical, 4)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("digger-bottom")
                }
                .padding(12)
            }
            .onChange(of: self.model.transcript.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("digger-bottom", anchor: .bottom)
                }
            }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(String(localized: "Ask DIGGER…"), text: self.$model.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1 ... 5)
                .onSubmit {
                    self.model.send()
                }
                .disabled(self.model.isSending)
            if self.model.isSending {
                Button(String(localized: "Stop")) {
                    self.model.stop()
                }
                .controlSize(.small)
            } else {
                Button(String(localized: "Send")) {
                    self.model.send()
                }
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(self.model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
    }

    private var grokBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                DiggerGrokHandoffView()
                ForEach(self.model.transcript) { item in
                    switch item {
                    case let .message(message):
                        DiggerMessageRow(message: message)
                    case let .activity(entry):
                        DiggerToolCardView(entry: entry, engine: .grok)
                    }
                }
            }
            .padding(12)
        }
    }
}

struct DiggerStatusPill: View {
    let status: DiggerEngineStatus

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(self.color)
                .frame(width: 7, height: 7)
            Text(verbatim: self.status.label)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(self.color.opacity(0.15), in: .capsule)
    }

    private var color: Color {
        switch self.status.level {
        case .ready: .green
        case .warning: .orange
        case .unavailable: .red
        }
    }
}

struct DiggerMessageRow: View {
    let message: DiggerChatMessage

    var body: some View {
        HStack {
            if self.message.role == .user {
                Spacer(minLength: 40)
            }
            Text(self.attributed)
                .font(.system(size: 13))
                .textSelection(.enabled)
                .foregroundStyle(self.foreground)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(self.background, in: .rect(cornerRadius: 10))
            if self.message.role != .user {
                Spacer(minLength: 20)
            }
        }
    }

    private var attributed: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: self.message.text, options: options)) ?? AttributedString(self.message.text)
    }

    private var foreground: Color {
        switch self.message.role {
        case .error: .red
        case .notice: .secondary
        default: .primary
        }
    }

    private var background: Color {
        switch self.message.role {
        case .user: .accentColor.opacity(0.22)
        case .assistant: .primary.opacity(0.06)
        case .notice: .clear
        case .error: .red.opacity(0.08)
        }
    }
}

extension View {
    func diggerPageContext(url: URL, title: String?) -> some View {
        self.modifier(DiggerPageContextModifier(url: url, title: title))
    }
}

private struct DiggerPageContextModifier: ViewModifier {
    let url: URL
    let title: String?

    func body(content: Content) -> some View {
        content
            .task(id: "\(self.url.absoluteString)|\(self.title ?? "")") {
                DiggerPageTracker.shared.show(DiggerBandcampPageContext(url: self.url, title: self.title))
            }
            .onDisappear {
                DiggerPageTracker.shared.hide(self.url)
            }
    }
}
