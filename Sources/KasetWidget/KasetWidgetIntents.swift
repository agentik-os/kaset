import AppIntents
import KasetWidgetKit
import WidgetKit

private func send(_ action: KasetWidgetAction) async {
    action.post()
    try? await Task.sleep(for: .milliseconds(350))
    WidgetCenter.shared.reloadTimelines(ofKind: KasetWidgetStore.widgetKind)
}

struct WidgetTogglePlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Play or Pause Kaset"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.togglePlayPause)
        return .result()
    }
}

struct WidgetNextIntent: AppIntent {
    static let title: LocalizedStringResource = "Next in Kaset"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.next)
        return .result()
    }
}

struct WidgetPreviousIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous in Kaset"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.previous)
        return .result()
    }
}

struct WidgetToggleLikeIntent: AppIntent {
    static let title: LocalizedStringResource = "Like in Kaset"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.toggleLike)
        return .result()
    }
}

struct WidgetToggleSubscribeIntent: AppIntent {
    static let title: LocalizedStringResource = "Subscribe in Kaset"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.toggleSubscribe)
        return .result()
    }
}

struct WidgetVolumeUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Kaset Volume Up"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.volumeUp)
        return .result()
    }
}

struct WidgetVolumeDownIntent: AppIntent {
    static let title: LocalizedStringResource = "Kaset Volume Down"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await send(.volumeDown)
        return .result()
    }
}
