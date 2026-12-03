import AppKit
import SwiftUI

struct BandcampInfluenceReleaseCard: View {
    let release: BandcampInfluenceRelease
    let item: BandcampItem
    let isHeard: Bool
    let isMarkedHeard: Bool
    let isOwned: Bool
    let dimsHeard: Bool
    let onSetHeard: (Bool) -> Void

    var body: some View {
        BandcampItemCard(item: self.item)
            .overlay(alignment: .topLeading) {
                if self.isOwned {
                    Text(String(localized: "Owned"))
                        .font(.system(size: 9, weight: .heavy))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.6), in: .capsule)
                        .foregroundStyle(.white)
                        .padding(6)
                } else if !self.isHeard {
                    Circle()
                        .fill(BandcampStyle.accent)
                        .frame(width: 8, height: 8)
                        .overlay {
                            Circle().stroke(.white.opacity(0.8), lineWidth: 1)
                        }
                        .padding(8)
                        .help(String(localized: "Unheard"))
                }
            }
            .opacity(self.dimsHeard && self.isHeard ? 0.6 : 1)
            .accessibilityValue(self.isHeard ? "" : String(localized: "Unheard"))
            .contextMenu {
                if self.isMarkedHeard {
                    Button(String(localized: "Mark as unheard"), systemImage: "circle") {
                        self.onSetHeard(false)
                    }
                } else {
                    Button(String(localized: "Mark as heard"), systemImage: "checkmark.circle") {
                        self.onSetHeard(true)
                    }
                }
                Divider()
                Button(
                    self.release.source.isLabel ? String(localized: "Open label page") : String(localized: "Open artist page"),
                    systemImage: self.release.source.isLabel ? "building.columns" : "person"
                ) {
                    BandcampNavigator.shared.push(.band(self.release.source.url))
                }
                Button(String(localized: "Where to buy"), systemImage: "record.circle") {
                    VinylFinderPresenter.shared.present(VinylQuery(
                        artist: self.release.details.artist,
                        title: self.release.details.title,
                        label: self.release.details.labelName,
                        sourceURL: self.release.details.url
                    ))
                }
                Link(destination: self.release.details.url) {
                    Label(String(localized: "Open on Bandcamp"), systemImage: "safari")
                }
                Button(String(localized: "Copy Link"), systemImage: "link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(self.release.details.url.absoluteString, forType: .string)
                }
            }
    }
}
