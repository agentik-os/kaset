import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class DiggerHelperService {
    enum Status: Equatable {
        case unbundled
        case notRegistered
        case enabled
        case requiresApproval
        case notFound
    }

    static let shared = DiggerHelperService()

    private(set) var status: Status = .notRegistered
    private(set) var lastError: String?

    var isPackaged: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var plistName: String {
        "\(Bundle.main.bundleIdentifier ?? "com.sertacozercan.Kaset").digger-helper.plist"
    }

    private var service: SMAppService {
        SMAppService.agent(plistName: self.plistName)
    }

    func refresh() {
        guard self.isPackaged else {
            self.status = .unbundled
            return
        }
        self.status = switch self.service.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        case .notRegistered: .notRegistered
        @unknown default: .notRegistered
        }
    }

    func register() {
        guard self.isPackaged else {
            self.status = .unbundled
            return
        }
        do {
            try self.service.register()
            self.lastError = nil
        } catch {
            self.lastError = error.localizedDescription
        }
        self.refresh()
    }

    func unregister() async {
        guard self.isPackaged else { return }
        do {
            try await self.service.unregister()
            self.lastError = nil
        } catch {
            self.lastError = error.localizedDescription
        }
        self.refresh()
    }

    func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
