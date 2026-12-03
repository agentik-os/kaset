import AppKit
import DiggerKit
import Foundation

private struct ScriptCommandReference: @unchecked Sendable {
    let command: NSScriptCommand
}

private extension NSScriptCommand {
    var diggerOrigin: DiggerOrigin {
        let client = (self.evaluatedArguments?["origin"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .external(client: client.flatMap { $0.isEmpty ? nil : String($0.prefix(32)) } ?? "script")
    }

    func stringArgument(_ key: String) -> String? {
        guard let value = self.evaluatedArguments?[key] as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @MainActor
    func runDiggerTool(_ tool: String, argumentsJSON: String) {
        let origin = self.diggerOrigin
        self.suspendExecution()
        Task { @MainActor in
            let envelope = await DiggerToolbox.shared.execute(tool: tool, argumentsJSON: argumentsJSON, origin: origin)
            self.resumeExecution(withResult: envelope.jsonString)
        }
    }

    @MainActor
    func runDiggerTool(_ tool: DiggerTool, arguments: [String: DiggerJSON]) {
        self.runDiggerTool(tool.rawValue, argumentsJSON: DiggerJSON.object(arguments).encodedString())
    }
}

@objc(KasetDiggerToolCommand)
final class DiggerToolCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let tool = (self.directParameter as? String) ?? ""
        let arguments = (self.evaluatedArguments?["arguments"] as? String) ?? "{}"
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(tool, argumentsJSON: arguments)
        }
        return nil
    }
}

@objc(KasetSearchBandcampCommand)
final class SearchBandcampCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        var arguments: [String: DiggerJSON] = [:]
        if let query = self.directParameter as? String {
            arguments["query"] = .string(query)
        }
        if let limit = self.evaluatedArguments?["limit"] as? Int {
            arguments["limit"] = .number(Double(limit))
        }
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(.bandcampSearch, arguments: arguments)
        }
        return nil
    }
}

@objc(KasetPlayBandcampCommand)
final class PlayBandcampCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        var arguments: [String: DiggerJSON] = [:]
        if let url = self.directParameter as? String {
            arguments["url"] = .string(url)
        }
        if let track = self.evaluatedArguments?["track"] as? Int {
            arguments["track"] = .number(Double(track))
        }
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(.playBandcamp, arguments: arguments)
        }
        return nil
    }
}

@objc(KasetOpenBandcampCommand)
final class OpenBandcampCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        var arguments: [String: DiggerJSON] = [:]
        if let url = self.directParameter as? String {
            arguments["url"] = .string(url)
        }
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(.openBandcamp, arguments: arguments)
        }
        return nil
    }
}

@objc(KasetGetSimilarCommand)
final class GetSimilarCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        var arguments: [String: DiggerJSON] = [:]
        if let url = (self.directParameter as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            arguments["url"] = .string(url)
        }
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(.bandcampSimilar, arguments: arguments)
        }
        return nil
    }
}

@objc(KasetFindVinylCommand)
final class FindVinylCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        var arguments: [String: DiggerJSON] = [:]
        if let artist = self.stringArgument("artist") {
            arguments["artist"] = .string(artist)
        }
        if let title = self.stringArgument("title") {
            arguments["title"] = .string(title)
        }
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(.findVinyl, arguments: arguments)
        }
        return nil
    }
}

@objc(KasetAddToBandcampWishlistCommand)
final class AddToBandcampWishlistCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        var arguments: [String: DiggerJSON] = [:]
        if let url = self.directParameter as? String {
            arguments["url"] = .string(url)
        }
        let reference = ScriptCommandReference(command: self)
        MainActor.assumeIsolated {
            reference.command.runDiggerTool(.bandcampWishlistAdd, arguments: arguments)
        }
        return nil
    }
}
