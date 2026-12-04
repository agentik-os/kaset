import SwiftUI

struct BandcampPlayAllBar: View {
    let releases: [BandcampItem]
    @Bindable var builder: BandcampReleaseQueueBuilder

    var body: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    await self.builder.playAll(self.releases)
                }
            } label: {
                Label(String(localized: "Play all"), systemImage: "play.fill")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(self.builder.isBusy || self.releases.isEmpty)
            .help(String(localized: "Play every release on this page, in the chosen order"))

            Menu {
                Picker(String(localized: "Order"), selection: self.$builder.order) {
                    ForEach(BandcampReleaseOrder.allCases) { order in
                        Label(order.label, systemImage: order.systemImage).tag(order)
                    }
                }
                .pickerStyle(.inline)

                Toggle(isOn: self.$builder.vinylOnly) {
                    Label(String(localized: "Vinyl releases only"), systemImage: "record.circle")
                }
            } label: {
                Label(self.menuTitle, systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.button)
            .controlSize(.large)
            .fixedSize()
            .disabled(self.builder.isBusy)

            self.status

            Spacer(minLength: 0)
        }
    }

    private var menuTitle: String {
        self.builder.vinylOnly
            ? "\(self.builder.order.label) · \(String(localized: "Vinyl only"))"
            : self.builder.order.label
    }

    @ViewBuilder
    private var status: some View {
        switch self.builder.state {
        case let .loading(done, total):
            HStack(spacing: 8) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .frame(width: 120)
                Text(String(localized: "Loading releases \(done)/\(total)"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button(String(localized: "Cancel")) {
                    self.builder.cancel()
                }
                .controlSize(.small)
            }
        case .empty:
            Text(self.builder.vinylOnly
                ? String(localized: "No vinyl release with a stream here")
                : String(localized: "Nothing on this page can be streamed"))
                .font(.callout)
                .foregroundStyle(.secondary)
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .idle:
            HStack(spacing: 8) {
                if let count = self.builder.queuedTrackCount {
                    Text(String(localized: "\(count) tracks queued"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if self.builder.isFilling {
                    ProgressView()
                        .controlSize(.small)
                    Text(String(localized: "Adding releases…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Cancel")) {
                        self.builder.cancel()
                    }
                    .controlSize(.small)
                }
            }
        }
    }
}
