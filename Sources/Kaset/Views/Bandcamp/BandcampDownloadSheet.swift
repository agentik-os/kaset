import SwiftUI

struct BandcampDownloadRequest: Identifiable, Hashable {
    let key: String
    let artist: String
    let title: String
    let artURL: URL?

    var id: String {
        self.key
    }
}

struct BandcampDownloadSheet: View {
    let request: BandcampDownloadRequest

    @Environment(\.dismiss) private var dismiss
    @State private var service = BandcampDownloadService.shared
    @State private var formats: [BandcampDownloadFormat] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var pageURL: URL? {
        self.service.downloadPage(for: self.request.key)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                BandcampArtwork(url: self.request.artURL, cornerRadius: 6, targetSize: CGSize(width: 160, height: 160))
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(self.request.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(self.request.artist)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "From your Bandcamp purchases"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }

            Divider()

            if self.isLoading {
                VStack(spacing: 6) {
                    ForEach(0 ..< 4, id: \.self) { _ in
                        SkeletonView.rectangle(cornerRadius: 6)
                            .frame(height: 30)
                    }
                }
            } else if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else if self.formats.isEmpty {
                Text(String(localized: "Bandcamp did not list any download for this release here. Open the download page instead."))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(self.formats) { format in
                        HStack(spacing: 10) {
                            Text(format.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .frame(width: 90, alignment: .leading)
                            if format.isLossless {
                                Text(String(localized: "Lossless"))
                                    .font(.system(size: 9, weight: .heavy))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(BandcampStyle.accent, in: .capsule)
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            if let size = format.sizeText {
                                Text(size)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Button(String(localized: "Download")) {
                                Task {
                                    await self.service.start(
                                        format,
                                        key: self.request.key,
                                        artist: self.request.artist,
                                        title: self.request.title
                                    )
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(self.isBusy)
                        }
                        .padding(.vertical, 6)
                        Divider()
                    }
                }
            }

            self.status

            HStack {
                if let pageURL {
                    Link(destination: pageURL) {
                        Label(String(localized: "Open the download page"), systemImage: "safari")
                    }
                }
                Spacer()
                Button(String(localized: "Done")) {
                    self.dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .task {
            await self.load()
        }
    }

    private var isBusy: Bool {
        switch self.service.jobs[self.request.key] {
        case .preparing, .downloading, .unpacking: true
        default: false
        }
    }

    @ViewBuilder
    private var status: some View {
        switch self.service.jobs[self.request.key] {
        case .preparing:
            ProgressRow(text: String(localized: "Bandcamp is preparing the files…"))
        case .downloading:
            ProgressRow(text: String(localized: "Downloading…"))
        case .unpacking:
            ProgressRow(text: String(localized: "Unpacking…"))
        case let .done(url):
            HStack {
                Label(String(localized: "Saved in Music → Kaset → Bandcamp"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button(String(localized: "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        case nil:
            EmptyView()
        }
    }

    private func load() async {
        defer { self.isLoading = false }
        if self.pageURL == nil, let fan = BandcampAccount.shared.fan {
            await self.service.loadDownloadPages(fanID: fan.id)
        }
        guard let pageURL else {
            self.errorMessage = String(localized: "This release is not in your Bandcamp purchases.")
            return
        }
        do {
            self.formats = try await self.service.formats(for: pageURL)
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }
}

private struct ProgressRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(self.text)
                .foregroundStyle(.secondary)
        }
    }
}
