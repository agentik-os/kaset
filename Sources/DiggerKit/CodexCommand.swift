import Foundation

public enum CodexCommand {
    public static let toolTimeoutSeconds = 330
    public static let startupTimeoutSeconds = 30
    public static let origin = "codex"

    public static let removedEnvironmentKeys = [
        "OPENAI_API_KEY",
        "CODEX_API_KEY",
        "OPENAI_BASE_URL",
        "OPENAI_ORG_ID",
        "OPENAI_PROJECT_ID",
        "CODEX_ACCESS_TOKEN",
    ]

    public static let disabledFeatures = [
        "apps",
        "plugins",
        "remote_plugin",
        "tool_suggest",
        "skill_search",
        "image_generation",
        "view_image",
        "multi_agent",
        "multi_agent_v2",
        "browser_use",
        "browser_use_external",
        "computer_use",
        "in_app_browser",
        "standalone_web_search",
        "memories",
        "hooks",
        "goals",
    ]

    public static func arguments(for chat: DiggerHelperChat, kasetctl: String, bundleID: String?) -> [String] {
        let prompt = if let context = chat.context, !context.isEmpty {
            "Kaset context:\n\(context)\n\nRequest: \(chat.prompt)"
        } else {
            chat.prompt
        }
        var arguments = ["exec"]
        if chat.resume {
            arguments.append("resume")
        }
        arguments += [
            "--json",
            "--ignore-user-config",
            "--ignore-rules",
            "--disable", "shell_tool",
            "--skip-git-repo-check",
        ]
        var overrides = [
            "sandbox_mode=\(Self.tomlString("read-only"))",
            "approval_policy=\(Self.tomlString("never"))",
            "web_search=\(Self.tomlString("disabled"))",
        ]
        overrides += Self.disabledFeatures.map { "features.\($0)=false" }
        guard chat.toolsEnabled else {
            for override in overrides {
                arguments += ["-c", override]
            }
            if let model = chat.codexModel?.trimmingCharacters(in: .whitespacesAndNewlines), Self.isValidModel(model) {
                arguments += ["-m", model]
            }
            arguments += ["--", prompt]
            return arguments
        }
        overrides += [
            "developer_instructions=\(Self.tomlString(DiggerPrompts.systemPrompt + "\n\n" + DiggerPrompts.codexToolGuide))",
            "mcp_servers.kaset.command=\(Self.tomlString(kasetctl))",
            "mcp_servers.kaset.args=[\(Self.tomlString("mcp"))]",
            "mcp_servers.kaset.default_tools_approval_mode=\(Self.tomlString("approve"))",
            "mcp_servers.kaset.tool_timeout_sec=\(Self.toolTimeoutSeconds)",
            "mcp_servers.kaset.startup_timeout_sec=\(Self.startupTimeoutSeconds)",
            "mcp_servers.kaset.env.KASET_DIGGER_ORIGIN=\(Self.tomlString(Self.origin))",
        ]
        if let bundleID, !bundleID.isEmpty {
            overrides.append("mcp_servers.kaset.env.KASET_BUNDLE_ID=\(Self.tomlString(bundleID))")
        }
        for override in overrides {
            arguments += ["-c", override]
        }
        if let model = chat.codexModel?.trimmingCharacters(in: .whitespacesAndNewlines), Self.isValidModel(model) {
            arguments += ["-m", model]
        }
        arguments.append("--")
        if chat.resume {
            arguments.append(chat.sessionID)
        }
        arguments.append(prompt)
        return arguments
    }

    public static func isValidModel(_ model: String) -> Bool {
        (1 ... 64).contains(model.count)
            && model.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.:".unicodeScalars.contains($0)) }
    }

    public static func tomlString(_ value: String) -> String {
        var escaped = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": escaped += "\\\""
            case "\\": escaped += "\\\\"
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "\t": escaped += "\\t"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    escaped += String(format: "\\u%04X", scalar.value)
                } else {
                    escaped.unicodeScalars.append(scalar)
                }
            }
        }
        return escaped + "\""
    }
}
