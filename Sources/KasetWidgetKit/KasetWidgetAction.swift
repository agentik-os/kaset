import Foundation

public enum KasetWidgetAction: String, CaseIterable, Sendable {
    case togglePlayPause
    case next
    case previous
    case toggleLike
    case toggleSubscribe
    case volumeUp
    case volumeDown

    public static let notificationPrefix = "com.agentik.kaset.widget."

    public var notificationName: Notification.Name {
        Notification.Name(Self.notificationPrefix + self.rawValue)
    }

    public init?(notificationName: Notification.Name) {
        guard notificationName.rawValue.hasPrefix(Self.notificationPrefix) else { return nil }
        self.init(rawValue: String(notificationName.rawValue.dropFirst(Self.notificationPrefix.count)))
    }

    public static let volumeStep = 0.1

    public func post() {
        DistributedNotificationCenter.default().postNotificationName(
            self.notificationName,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
