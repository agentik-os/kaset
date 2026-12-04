import Foundation
import Observation

@MainActor
@Observable
final class DiggerAutonomy {
    enum Action: String, CaseIterable, Identifiable, Sendable {
        case like
        case wishlist
        case follow
        case playlist

        static let offeredInSettings: [Self] = [.like, .wishlist, .follow]

        var id: String {
            self.rawValue
        }

        var defaultQuota: Int {
            switch self {
            case .like: 30
            case .wishlist: 15
            case .follow: 10
            case .playlist: 3
            }
        }

        var settingsLabel: String {
            switch self {
            case .like: String(localized: "Likes per day")
            case .wishlist: String(localized: "Wishlist adds per day")
            case .follow: String(localized: "Follows per day")
            case .playlist: String(localized: "Playlists per day")
            }
        }
    }

    enum Mode: String, CaseIterable, Identifiable, Sendable {
        case withinLimits
        case askFirst

        var id: String {
            self.rawValue
        }

        var settingsLabel: String {
            switch self {
            case .withinLimits: String(localized: "On its own, within daily limits")
            case .askFirst: String(localized: "Ask first")
            }
        }
    }

    enum Approval: Equatable, Sendable {
        case autonomous(day: String)
        case confirmed
        case declined

        var isAutonomous: Bool {
            self.reservedDay != nil
        }

        var reservedDay: String? {
            if case let .autonomous(day) = self {
                return day
            }
            return nil
        }
    }

    static let shared = DiggerAutonomy()
    static let quotaRange = 0 ... 200
    static let enabledByDefault = true

    static let quotaCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        return calendar
    }()

    enum Keys {
        static let enabled = "diggerAutonomyEnabled"

        static func quota(_ action: Action) -> String {
            "diggerAutonomyQuota.\(action.rawValue)"
        }

        static func used(_ action: Action) -> String {
            "diggerAutonomyUsed.\(action.rawValue)"
        }

        static func day(_ action: Action) -> String {
            "diggerAutonomyDay.\(action.rawValue)"
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let calendar: Calendar

    var isEnabled: Bool {
        didSet {
            self.defaults.set(self.isEnabled, forKey: Keys.enabled)
        }
    }

    @ObservationIgnored private(set) var suspensions = 0
    private(set) var quotas: [Action: Int]
    private var counts: [Action: Int]
    private var days: [Action: String]

    init(defaults: UserDefaults = .standard, calendar: Calendar = DiggerAutonomy.quotaCalendar, now: @escaping @MainActor () -> Date = { Date() }) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? Self.enabledByDefault
        var quotas: [Action: Int] = [:]
        var counts: [Action: Int] = [:]
        var days: [Action: String] = [:]
        for action in Action.allCases {
            let stored = defaults.object(forKey: Keys.quota(action)) as? Int
            quotas[action] = stored.map { min(max($0, Self.quotaRange.lowerBound), Self.quotaRange.upperBound) } ?? action.defaultQuota
            counts[action] = defaults.integer(forKey: Keys.used(action))
            days[action] = defaults.string(forKey: Keys.day(action))
        }
        self.quotas = quotas
        self.counts = counts
        self.days = days
    }

    var mode: Mode {
        get { self.isEnabled ? .withinLimits : .askFirst }
        set { self.isEnabled = newValue == .withinLimits }
    }

    func quota(_ action: Action) -> Int {
        self.quotas[action] ?? action.defaultQuota
    }

    func setQuota(_ value: Int, for action: Action) {
        let clamped = min(max(value, Self.quotaRange.lowerBound), Self.quotaRange.upperBound)
        self.quotas[action] = clamped
        self.defaults.set(clamped, forKey: Keys.quota(action))
    }

    func used(_ action: Action) -> Int {
        guard self.days[action] == self.today else { return 0 }
        return self.counts[action] ?? 0
    }

    func remaining(_ action: Action) -> Int {
        max(self.quota(action) - self.used(action), 0)
    }

    func reserve(_ action: Action) -> String? {
        guard self.isEnabled, self.suspensions == 0, self.remaining(action) > 0 else { return nil }
        let day = self.today
        self.store(self.used(action) + 1, for: action)
        return day
    }

    func suspend() {
        self.suspensions += 1
    }

    func resume() {
        self.suspensions = max(self.suspensions - 1, 0)
    }

    func release(_ action: Action, day: String) {
        guard day == self.today else { return }
        let used = self.used(action)
        guard used > 0 else { return }
        self.store(used - 1, for: action)
    }

    func approve(_ action: Action, origin: DiggerOrigin, confirm: @MainActor () async -> Bool) async -> Approval {
        if origin.engineName != nil, let day = self.reserve(action) {
            return .autonomous(day: day)
        }
        return await confirm() ? .confirmed : .declined
    }

    private var today: String {
        let parts = self.calendar.dateComponents([.year, .month, .day], from: self.now())
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func store(_ count: Int, for action: Action) {
        let today = self.today
        self.counts[action] = count
        self.days[action] = today
        self.defaults.set(count, forKey: Keys.used(action))
        self.defaults.set(today, forKey: Keys.day(action))
    }
}
