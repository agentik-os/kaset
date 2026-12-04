import SwiftUI

struct BandcampUnreachableView: View {
    let reason: String
    private let account = BandcampAccount.shared

    var body: some View {
        ContentUnavailableView {
            Label(String(localized: "Bandcamp unreachable"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(self.reason)
        } actions: {
            Button(String(localized: "Retry")) {
                Task { await self.account.refresh() }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
