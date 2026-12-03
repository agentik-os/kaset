import SwiftUI

struct DiggingCaptureMenuItems: View {
    let candidate: DigCaptureCandidate

    @State private var store = DiggingMemoryStore.shared
    private let capture = DiggingCaptureController.shared

    var body: some View {
        let existing = self.store.find(matching: self.candidate)

        Button {
            self.capture.save(self.candidate, via: .contextMenu)
        } label: {
            Label(
                existing == nil ? String(localized: "Save to Finds") : String(localized: "Saved in Finds: add a sighting"),
                systemImage: "tray.and.arrow.down"
            )
        }

        Button {
            self.capture.save(self.candidate, via: .contextMenu, openEditor: true)
        } label: {
            Label(String(localized: "Save and edit…"), systemImage: "square.and.pencil")
        }

        Menu {
            ForEach(self.store.activeCrates.prefix(8)) { crate in
                Button(crate.name) {
                    self.capture.saveToCrate(self.candidate, crateID: crate.id, via: .contextMenu)
                }
            }
            if !self.store.activeCrates.isEmpty {
                Divider()
            }
            Button(String(localized: "New crate…")) {
                self.capture.save(self.candidate, via: .contextMenu, openEditor: true)
            }
        } label: {
            Label(String(localized: "Add to crate"), systemImage: "square.stack.3d.up")
        }

        if let existing {
            Button(role: .destructive) {
                let confirmed = DiggingFileTransfer.confirmDelete(
                    title: String(localized: "Remove “\(existing.subject.title)” from Finds?"),
                    message: String(localized: "Its notes, sightings and crate places are removed too.")
                )
                if confirmed {
                    self.capture.remove(existing.id)
                }
            } label: {
                Label(String(localized: "Remove from Finds…"), systemImage: "trash")
            }
        }
    }
}

struct DiggingCaptureContextMenu: ViewModifier {
    let candidate: DigCaptureCandidate
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if self.isEnabled {
            content.contextMenu {
                DiggingCaptureMenuItems(candidate: self.candidate)
            }
        } else {
            content
        }
    }
}

struct DiggingPlayerBarMenuItems: View {
    let candidate: DigCaptureCandidate?

    @AppStorage(DiscogsWantlistSettings.enabledKey) private var wantlistEnabled = false

    var body: some View {
        if let candidate {
            if candidate.subject.supportsVersionCheck {
                DiscogsRecordMenuItems(candidate: candidate, wantlistEnabled: self.wantlistEnabled)
                Divider()
            }
            Button {
                DiggingCaptureController.shared.save(candidate, via: .playerBar)
            } label: {
                Label(String(localized: "Save to Finds without liking"), systemImage: "tray.and.arrow.down")
            }
            Button {
                DiggingCaptureController.shared.save(candidate, via: .playerBar, openEditor: true)
            } label: {
                Label(String(localized: "Save and edit…"), systemImage: "square.and.pencil")
            }
        }
    }
}

struct DiscogsRecordMenuItems: View {
    let candidate: DigCaptureCandidate
    let wantlistEnabled: Bool

    var body: some View {
        if self.wantlistEnabled {
            Button {
                DiscogsWantlistController.shared.want(self.candidate)
            } label: {
                Label(String(localized: "Add to Discogs wantlist…"), systemImage: "opticaldisc")
            }
        }
        Button {
            let findID = DiggingMemoryStore.shared.find(matching: self.candidate)?.id
            VersionCheckPresenter.shared.present(VersionCheckRequest(candidate: self.candidate, findID: findID))
        } label: {
            Label(String(localized: "Which record?"), systemImage: "square.stack.3d.down.right")
        }
    }
}

extension View {
    func diggingCaptureMenu(_ candidate: DigCaptureCandidate, isEnabled: Bool = true) -> some View {
        self.modifier(DiggingCaptureContextMenu(candidate: candidate, isEnabled: isEnabled))
    }
}
