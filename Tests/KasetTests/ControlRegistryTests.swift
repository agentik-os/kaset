import DiggerKit
import Foundation
import Testing
@testable import Kaset

@Suite("Control registry")
@MainActor
struct ControlRegistryTests {
    struct Proof: Decodable {
        let file: String
        let test: String
        let asserts: String
        let tier: String
    }

    struct CodeReference: Decodable {
        let file: String
        let symbol: String?
    }

    struct Removal: Decodable {
        let text: String
        let adr: String
    }

    struct Control: Decodable {
        let id: String
        let label: String
        let area: String
        let surface: String
        let priority: String
        let status: String
        let code: CodeReference?
        let proof: Proof?
        let titleKeys: [String]?
        let shortcut: String?
        let shortcutScope: String?
        let shortcutSource: String?
        let duplicateOK: Bool?
        let accessibilityId: String?
        let sdefCommand: String?
        let kasetctlVerb: String?
        let appIntent: String?
        let playerBarControl: String?
        let sidebarItem: String?
        let diggingDestination: String?
        let gapReason: String?
        let targetItem: String?
        let waiverUntil: String?
        let planned: String?
        let renamedFrom: String?
        let decision: String?
        let userQuote: String?
        let quoteSource: String?
        let removed: Removal?
    }

    struct Registry: Decodable {
        let schemaVersion: Int
        let nonControlAccessibilityIds: [String: String]
        let sharedControlFiles: [String: String]
        let controls: [Control]
    }

    private static let statuses: Set = ["active", "known-gap", "deprecated"]
    private static let priorities: Set = ["P0", "P1", "P2", "P3"]
    private static let assertions: Set = ["presence", "effect"]
    private static let tiers: Set = ["U", "S", "X", "K", "C", "L", "M"]
    private static let dialogKeys = ["cancelAction": "escape", "defaultAction": "return"]
    private static let unscannedShortcutSources = ["onSubmit": ".onSubmit", "onExitCommand": ".onExitCommand", "keyMonitor": "KeyMonitor", "system": nil, "planned": nil] as [String: String?]
    private static let titledSurfaces: Set = ["menu", "dock"]
    private static let maxRowsPerPlainProof = 4

    @Test("The registry decodes, ids are unique and well formed")
    func registryIsWellFormed() throws {
        let registry = try Self.registry()
        #expect(registry.schemaVersion == 1)
        #expect(registry.controls.count > 1000)
        let pattern = try Regex("^[a-z][A-Za-z0-9]*(\\.[A-Za-z0-9]+)+$")
        var problems: [String] = []
        var seen: Set<String> = []
        for control in registry.controls {
            if !seen.insert(control.id).inserted {
                problems.append("\(control.id): duplicate id")
            }
            if control.id.wholeMatch(of: pattern) == nil {
                problems.append("\(control.id): id is not dotted camelCase")
            }
            if control.label.trimmingCharacters(in: .whitespaces).isEmpty {
                problems.append("\(control.id): empty label")
            }
            if !Self.statuses.contains(control.status) {
                problems.append("\(control.id): unknown status \(control.status)")
            }
            if !Self.priorities.contains(control.priority) {
                problems.append("\(control.id): unknown priority \(control.priority)")
            }
            if let proof = control.proof {
                if !Self.assertions.contains(proof.asserts) {
                    problems.append("\(control.id): proof asserts \(proof.asserts)")
                }
                if !Self.tiers.contains(proof.tier) {
                    problems.append("\(control.id): proof tier \(proof.tier)")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("Each status carries what it needs")
    func statusRules() throws {
        var problems: [String] = []
        for control in try Self.registry().controls {
            switch control.status {
            case "active":
                if control.proof == nil {
                    problems.append("\(control.id): active without a proof")
                }
                if control.code == nil {
                    problems.append("\(control.id): active without a code reference")
                }
            case "known-gap":
                if (control.gapReason ?? "").isEmpty {
                    problems.append("\(control.id): known-gap without a reason")
                }
                if (control.targetItem ?? "").isEmpty {
                    problems.append("\(control.id): known-gap without a target item")
                }
                if control.waiverUntil == nil {
                    problems.append("\(control.id): known-gap without a waiver date")
                }
                if control.code == nil, control.planned == nil, control.surface != "menu" {
                    problems.append("\(control.id): known-gap with no code must name the plan item that builds it")
                }
            case "deprecated":
                if control.decision == nil {
                    problems.append("\(control.id): deprecated without a decision")
                }
                if control.removed == nil {
                    problems.append("\(control.id): deprecated without the removed text")
                }
                if control.proof == nil {
                    problems.append("\(control.id): deprecated without a proof that it stays removed")
                }
                try Self.checkQuote(control, into: &problems)
            default:
                break
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("No waiver has expired")
    func noExpiredWaiver() throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let today = Date()
        var problems: [String] = []
        for control in try Self.registry().controls {
            guard let waiver = control.waiverUntil else { continue }
            guard let date = formatter.date(from: waiver) else {
                problems.append("\(control.id): waiver date \(waiver) is not yyyy-MM-dd")
                continue
            }
            if date.addingTimeInterval(86400) < today {
                problems.append("\(control.id): waiver expired on \(waiver) (\(control.gapReason ?? ""))")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("Every code reference points at an existing file and symbol")
    func codeReferencesResolve() throws {
        var problems: [String] = []
        var cache: [String: String] = [:]
        for control in try Self.registry().controls {
            guard let code = control.code else { continue }
            let url = Self.repositoryRoot.appendingPathComponent(code.file)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                problems.append("\(control.id): missing \(code.file)")
                continue
            }
            guard let symbol = code.symbol, !isDirectory.boolValue else { continue }
            let text = try cache[code.file] ?? String(contentsOf: url, encoding: .utf8)
            cache[code.file] = text
            if !text.contains(symbol) {
                problems.append("\(control.id): \(code.file) has no \(symbol)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("Every proof names a test that exists")
    func proofsExist() throws {
        var problems: [String] = []
        var cache: [String: String] = [:]
        for control in try Self.registry().controls {
            guard let proof = control.proof else { continue }
            let url = Self.repositoryRoot.appendingPathComponent(proof.file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                problems.append("\(control.id): missing test file \(proof.file)")
                continue
            }
            let text = try cache[proof.file] ?? String(contentsOf: url, encoding: .utf8)
            cache[proof.file] = text
            if !text.contains("func \(proof.test)(") {
                problems.append("\(control.id): \(proof.file) has no func \(proof.test)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("Active P0 and P1 controls are proven by an effect, not by presence")
    func primaryControlsNeedEffectProofs() throws {
        let weak = try Self.registry().controls.filter {
            $0.status == "active" && ["P0", "P1"].contains($0.priority) && $0.proof?.asserts != "effect"
        }
        #expect(weak.isEmpty, "Presence-only proofs on primary controls: \(weak.map(\.id))")
    }

    @Test("An effect proof shared by more than four controls is a parameterized test")
    func sharedEffectProofsAreParameterized() throws {
        let effects = try Self.registry().controls.filter { $0.status == "active" && $0.proof?.asserts == "effect" }
        let groups = Dictionary(grouping: effects) { "\($0.proof?.file ?? "")|\($0.proof?.test ?? "")" }
        var problems: [String] = []
        for (key, controls) in groups.sorted(by: { $0.key < $1.key }) where controls.count > Self.maxRowsPerPlainProof {
            let parts = key.split(separator: "|").map(String.init)
            let text = try Self.readSource(parts[0])
            guard let function = text.range(of: "func \(parts[1])("),
                  let attribute = text.range(of: "@Test(", options: .backwards, range: text.startIndex ..< function.lowerBound),
                  text[attribute.lowerBound ..< function.lowerBound].contains("arguments:")
            else {
                problems.append("\(key) proves \(controls.count) controls but takes no arguments")
                continue
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("Shortcuts are unique within their scope")
    func shortcutsAreUnique() throws {
        let controls = try Self.registry().controls.filter { $0.status != "deprecated" && $0.shortcut != nil }
        let groups = Dictionary(grouping: controls) { "\($0.shortcutScope ?? "app")|\($0.shortcut ?? "")" }
        let clashes = groups
            .filter { $0.value.count > 1 && !$0.value.allSatisfy { $0.duplicateOK == true } }
            .map { "\($0.key): \($0.value.map(\.id).sorted().joined(separator: ", "))" }
            .sorted()
        #expect(clashes.isEmpty, "Shortcut clashes:\n\(clashes.joined(separator: "\n"))")
    }

    @Test("Every keyboard shortcut in the app is registered, and every registered shortcut is in the code")
    func everyKeyboardShortcutIsRegistered() throws {
        let problems = try Self.shortcutProblems(sources: Self.sourceTexts(), controls: Self.registry().controls)
        #expect(problems.isEmpty, "Shortcut mismatches:\n\(problems.joined(separator: "\n"))")
    }

    @Test("Deleting a shortcut from the code fails the shortcut check")
    func removedShortcutIsCaught() throws {
        let controls = try Self.registry().controls
        var sources = try Self.sourceTexts()
        let file = "Sources/Kaset/KasetApp.swift"
        let text = try #require(sources[file])
        let shortcut = #".keyboardShortcut("l", modifiers: .command)"#
        #expect(text.contains(shortcut))
        sources[file] = text.replacingOccurrences(of: shortcut, with: "")
        let problems = Self.shortcutProblems(sources: sources, controls: controls)
        #expect(problems.contains { $0.hasPrefix("\(file)|cmd+l:") }, "\(problems)")

        var keyPresses = try Self.sourceTexts()
        let immersive = "Sources/Kaset/Views/Immersive/BandcampImmersivePlayerView.swift"
        let immersiveText = try #require(keyPresses[immersive])
        keyPresses[immersive] = immersiveText.replacingOccurrences(of: #"CharacterSet(charactersIn: "qQ")"#, with: #"CharacterSet(charactersIn: "wW")"#)
        let rebound = Self.shortcutProblems(sources: keyPresses, controls: controls)
        #expect(rebound.contains { $0.hasPrefix("\(immersive)|q:") }, "\(rebound)")
        #expect(rebound.contains { $0.hasPrefix("\(immersive)|w:") }, "\(rebound)")
    }

    @Test("Shortcuts default to Command when no modifiers are given")
    func shortcutModifiersDefaultToCommand() throws {
        #expect(try Self.keyboardShortcuts(in: #".keyboardShortcut("d")"#) == ["cmd+d"])
        #expect(try Self.keyboardShortcuts(in: #".keyboardShortcut("d", modifiers: [])"#) == ["d"])
        #expect(try Self.keyboardShortcuts(in: ".keyboardShortcut(.escape)") == ["cmd+escape"])
        #expect(try Self.keyboardShortcuts(in: ".keyboardShortcut(.cancelAction)") == ["escape"])
        #expect(try Self.keyboardShortcuts(in: ".keyboardShortcut(.defaultAction)") == ["return"])
        #expect(try Self.keyboardShortcuts(in: ".keyboardShortcut(self.playbackShortcut(.space, modifiers: []))") == ["space"])
        #expect(try Self.keyboardShortcuts(in: #".keyboardShortcut("f", modifiers: [.command, .shift])"#) == ["cmd+shift+f"])
        #expect(try Self.keyPresses(in: #".onKeyPress(characters: CharacterSet(charactersIn: "pdxPDX ")) { _ in"#) == ["p", "d", "x", "space"])
        #expect(try Self.keyPresses(in: ".onKeyPress(keys: [.leftArrow, .rightArrow]) { press in") == ["left", "right"])
    }

    @Test("Every AppleScript command is registered")
    func everyScriptingCommandIsRegistered() throws {
        let sdef = try String(
            contentsOf: Self.repositoryRoot.appendingPathComponent("Sources/Kaset/Resources/Kaset.sdef"),
            encoding: .utf8
        )
        let commands = try Set(sdef.matches(of: Regex("<command name=\"([^\"]+)\"")).compactMap {
            $0.output[1].substring.map(String.init)
        })
        #expect(commands.count > 20)
        let registered = try Set(Self.registry().controls.compactMap(\.sdefCommand))
        #expect(commands.subtracting(registered).isEmpty, "Unregistered: \(commands.subtracting(registered).sorted())")
        #expect(registered.subtracting(commands).isEmpty, "Registered but gone: \(registered.subtracting(commands).sorted())")
    }

    @Test("Every kasetctl verb is registered")
    func everyKasetctlVerbIsRegistered() throws {
        let verbs = Set(KasetctlArguments.verbs)
        let registered = try Set(Self.registry().controls.compactMap(\.kasetctlVerb))
        #expect(verbs.subtracting(registered).isEmpty, "Unregistered: \(verbs.subtracting(registered).sorted())")
        #expect(registered.subtracting(verbs).isEmpty, "Registered but gone: \(registered.subtracting(verbs).sorted())")
    }

    @Test("Every App Intent and widget intent is registered")
    func everyAppIntentIsRegistered() throws {
        let pattern = try Regex("struct ([A-Za-z]+Intent): [^{]*(AppIntent|AudioPlaybackIntent)")
        var intents: Set<String> = []
        for url in Self.swiftFiles(under: "Sources/Kaset") + Self.swiftFiles(under: "Sources/KasetWidget") {
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in text.matches(of: pattern) {
                if let name = match.output[1].substring {
                    intents.insert(String(name))
                }
            }
        }
        #expect(intents.count > 15)
        let controls = try Self.registry().controls
        let registered = Set(controls.filter { $0.status != "deprecated" }.compactMap(\.appIntent))
        #expect(intents.subtracting(registered).isEmpty, "Unregistered: \(intents.subtracting(registered).sorted())")
        #expect(registered.subtracting(intents).isEmpty, "Registered but gone: \(registered.subtracting(intents).sorted())")
    }

    @Test("Every customizable player-bar control is registered")
    func everyPlayerBarControlIsRegistered() throws {
        let expected = Set(PlayerBarControl.allCases.map { "PlayerBarControl.\($0.rawValue)" })
            .union(YouTubePlayerBarControl.allCases.map { "YouTubePlayerBarControl.\($0.rawValue)" })
        let registered = try Set(Self.registry().controls.compactMap(\.playerBarControl))
        #expect(expected == registered, "Missing \(expected.subtracting(registered).sorted()), stale \(registered.subtracting(expected).sorted())")
    }

    @Test("Every sidebar row of the three sources is registered")
    func everySidebarRowIsRegistered() throws {
        let expected = Set(NavigationItem.allCases.map { "NavigationItem.\(Self.caseName($0))" })
            .union(YouTubeNavigationItem.allCases.map { "YouTubeNavigationItem.\(Self.caseName($0))" })
            .union(BandcampSection.allCases.map { "BandcampSection.\($0.rawValue)" })
        let destinations = Set(DiggingHost.allCases.flatMap { host in
            DiggingDestination.rows(for: host, bandcampReachable: true).map { "\(Self.hostName(host)).\($0.rawValue)" }
        })
        let controls = try Self.registry().controls
        let registeredItems = Set(controls.compactMap(\.sidebarItem))
        let registeredDestinations = Set(controls.compactMap(\.diggingDestination))
        #expect(expected == registeredItems, "Missing \(expected.subtracting(registeredItems).sorted()), stale \(registeredItems.subtracting(expected).sorted())")
        #expect(
            destinations == registeredDestinations,
            "Missing \(destinations.subtracting(registeredDestinations).sorted()), stale \(registeredDestinations.subtracting(destinations).sorted())"
        )
    }

    @Test("Every accessibility identifier is a registered control or a listed non-control")
    func everyAccessibilityIdentifierIsRegistered() throws {
        let registry = try Self.registry()
        let identifiers = try Self.accessibilityIdentifiers()
        #expect(identifiers.count > 100)
        let registered = Set(registry.controls.compactMap(\.accessibilityId))
        let nonControls = Set(registry.nonControlAccessibilityIds.keys)
        let unknown = identifiers.subtracting(registered).subtracting(nonControls)
        let stale = registered.union(nonControls).subtracting(identifiers)
        let both = registered.intersection(nonControls)
        #expect(unknown.isEmpty, "Unregistered identifiers: \(unknown.sorted())")
        #expect(stale.isEmpty, "Identifiers that no longer exist: \(stale.sorted())")
        #expect(both.isEmpty, "Listed as control and non-control: \(both.sorted())")
    }

    @Test("Every menu and Dock title is registered, and every registered menu title is in the code")
    func everyMenuTitleIsRegistered() throws {
        let titles = try Self.menuTitles(Self.readSource)
        #expect(titles.count > 25)
        let problems = try Self.titleProblems(titles: titles, controls: Self.registry().controls)
        #expect(problems.isEmpty, "Menu title mismatches:\n\(problems.joined(separator: "\n"))")
    }

    @Test("Deleting a menu title from the code fails the title check")
    func removedMenuTitleIsCaught() throws {
        let titles = try Self.menuTitles { path in
            let text = try Self.readSource(path)
            guard path == "Sources/Kaset/KasetApp.swift" else { return text }
            return text.replacingOccurrences(of: #"String(localized: "Volume Up")"#, with: "")
        }
        let problems = try Self.titleProblems(titles: titles, controls: Self.registry().controls)
        #expect(problems.contains { $0.contains("\"Volume Up\"") }, "\(problems)")
    }

    @Test("Every view file with controls is referenced by the registry")
    func everyControlFileIsReferenced() throws {
        let registry = try Self.registry()
        let referenced = Set(registry.controls.compactMap(\.code?.file))
        let shared = Set(registry.sharedControlFiles.keys)
        let pattern = try Regex(#"\bButton\s*[({]|\bMenu\s*[({]|\.contextMenu\b|\bToggle\s*\(|NSMenuItem\(|\bPicker\s*\(|\bStepper\s*\(|\bSlider\s*\("#)
        var unreferenced: [String] = []
        var withControls: Set<String> = []
        for url in Self.swiftFiles(under: "Sources/Kaset") {
            let text = try String(contentsOf: url, encoding: .utf8)
            guard text.firstMatch(of: pattern) != nil else { continue }
            let relative = Self.relativePath(url)
            withControls.insert(relative)
            if !referenced.contains(relative), !shared.contains(relative) {
                unreferenced.append(relative)
            }
        }
        let staleShared = shared.subtracting(withControls)
        #expect(unreferenced.isEmpty, "Files with controls missing from the registry:\n\(unreferenced.sorted().joined(separator: "\n"))")
        #expect(staleShared.isEmpty, "sharedControlFiles entries without controls: \(staleShared.sorted())")
    }

    @Test("Every registered title is localized in the catalog and the 17 mirrors")
    func titlesAreLocalized() throws {
        let catalogURL = Self.resourcesDirectory.appendingPathComponent("Localizable.xcstrings")
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        let mirrors = try FileManager.default.contentsOfDirectory(atPath: Self.resourcesDirectory.path)
            .filter { $0.hasSuffix(".lproj") && $0 != "en.lproj" }
            .sorted()
        #expect(mirrors.count == 17)
        var mirrorTexts: [String: String] = [:]
        for mirror in mirrors {
            mirrorTexts[mirror] = try String(
                contentsOf: Self.resourcesDirectory.appendingPathComponent("\(mirror)/Localizable.strings"),
                encoding: .utf8
            )
        }
        var problems: [String] = []
        for control in try Self.registry().controls where control.status != "deprecated" {
            for key in control.titleKeys ?? [] {
                guard let entry = strings[key] as? [String: Any] else {
                    problems.append("\(control.id): \"\(key)\" missing from the catalog")
                    continue
                }
                if Self.frenchValue(entry) == nil {
                    problems.append("\(control.id): \"\(key)\" has no French translation")
                }
                let needle = "\"\(Self.stringsEscaped(key))\" = "
                for (mirror, text) in mirrorTexts where !text.contains(needle) {
                    problems.append("\(control.id): \"\(key)\" missing from \(mirror)")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.prefix(80).joined(separator: "\n"))")
    }

    @Test("Deprecated controls stay removed from the app")
    func deprecatedControlsStayRemoved() throws {
        let sources = try Self.swiftFiles(under: "Sources/Kaset").map { try String(contentsOf: $0, encoding: .utf8) }
        let catalog = try String(contentsOf: Self.resourcesDirectory.appendingPathComponent("Localizable.xcstrings"), encoding: .utf8)
        var problems: [String] = []
        let deprecated = try Self.registry().controls.filter { $0.status == "deprecated" }
        #expect(deprecated.contains { $0.id == "settings.intelligence.siriLink" })
        #expect(deprecated.count(where: { $0.id.hasPrefix("ytm.appShortcuts.") }) == 9)
        for control in deprecated {
            guard let removed = control.removed else { continue }
            if sources.contains(where: { $0.contains(removed.text) }) || catalog.contains(removed.text) {
                problems.append("\(control.id): \"\(removed.text)\" is back in the app")
            }
            if !FileManager.default.fileExists(atPath: Self.repositoryRoot.appendingPathComponent(removed.adr).path) {
                problems.append("\(control.id): missing ADR \(removed.adr)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test("No orphan ids: renames point at removed ids, and no id was dropped from the baseline")
    func noOrphans() throws {
        let controls = try Self.registry().controls
        let ids = Set(controls.map(\.id))
        var problems: [String] = []
        let renames = controls.compactMap { control in control.renamedFrom.map { (control.id, $0) } }
        for (id, old) in renames where ids.contains(old) {
            problems.append("\(id): renamedFrom \(old), which still exists")
        }
        let renamedSources = Set(renames.map(\.1))
        if renames.count != renamedSources.count {
            problems.append("Two controls claim the same renamedFrom")
        }
        let baseline = try String(
            contentsOf: Self.repositoryRoot.appendingPathComponent("Tests/ControlRegistry/baseline-ids.txt"),
            encoding: .utf8
        )
        .split(separator: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        #expect(baseline.count > 1000)
        for id in baseline where !ids.contains(id) && !renamedSources.contains(id) {
            problems.append("\(id): dropped from the registry without a renamedFrom successor")
        }
        let baselineSet = Set(baseline)
        for id in ids.subtracting(baselineSet).sorted() {
            problems.append("\(id): new control missing from baseline-ids.txt")
        }
        for control in controls where control.status == "active" && control.code == nil {
            problems.append("\(control.id): active control with no code")
        }
        #expect(problems.isEmpty, "\(problems.prefix(80).joined(separator: "\n"))")
    }

    private static func checkQuote(_ control: Control, into problems: inout [String]) throws {
        guard let quote = control.userQuote, let source = control.quoteSource else {
            problems.append("\(control.id): deprecated without the user's quote and its source")
            return
        }
        let text = try String(contentsOf: self.repositoryRoot.appendingPathComponent(source), encoding: .utf8)
        if !text.contains(quote) {
            problems.append("\(control.id): the quote is not verbatim in \(source)")
        }
    }

    private static func shortcutProblems(sources: [String: String], controls: [Control]) -> [String] {
        var problems: [String] = []
        var occurrences: [String: Int] = [:]
        for (file, text) in sources {
            let keys: [String]
            do {
                keys = try Self.keyboardShortcuts(in: text) + Self.keyPresses(in: text)
            } catch {
                return ["\(file): \(error)"]
            }
            for key in keys {
                occurrences["\(file)|\(key)", default: 0] += 1
            }
        }
        var registered: [String: [String]] = [:]
        for control in controls where control.status != "deprecated" {
            guard let shortcut = control.shortcut, let file = control.code?.file else { continue }
            if let source = control.shortcutSource {
                guard let marker = Self.unscannedShortcutSources[source] else {
                    problems.append("\(control.id): unknown shortcutSource \(source)")
                    continue
                }
                if let marker, sources[file]?.contains(marker) != true {
                    problems.append("\(control.id): shortcutSource \(source) but \(file) has no \(marker)")
                }
                continue
            }
            for key in Self.expandedKeys(shortcut) {
                registered["\(file)|\(key)", default: []].append(control.id)
            }
        }
        for key in Set(occurrences.keys).union(registered.keys).sorted() {
            let inCode = occurrences[key] ?? 0
            let rows = registered[key] ?? []
            if inCode > rows.count {
                problems.append("\(key): \(inCode) in code, \(rows.count) registered")
            } else if inCode < rows.count {
                problems.append("\(key): \(inCode) in code, \(rows.count) registered (\(rows.sorted().joined(separator: ", ")))")
            }
        }
        return problems
    }

    private static func titleProblems(titles: Set<String>, controls: [Control]) throws -> [String] {
        let all = Set(controls.flatMap { $0.titleKeys ?? [] })
        var problems = titles.subtracting(all).sorted().map { "\"\($0)\": in the menus but not registered" }
        for control in controls where control.status != "deprecated" && Self.titledSurfaces.contains(control.surface) {
            for key in control.titleKeys ?? [] where !titles.contains(key) {
                problems.append("\(control.id): \"\(key)\" is registered but no menu or Dock item has it")
            }
        }
        return problems
    }

    private static func expandedKeys(_ shortcut: String) -> [String] {
        let parts = shortcut.split(separator: "/").map(String.init)
        guard parts.count > 1, parts.allSatisfy({ !$0.isEmpty && !$0.contains("+") }) else { return [shortcut] }
        return parts
    }

    private static func keyboardShortcuts(in text: String) throws -> [String] {
        let pattern = try Regex(
            #"\.keyboardShortcut\((?:self\.playbackShortcut\()?(?:"(.)"|\.([A-Za-z]+))(,\s*modifiers:\s*(\[[^\]]*\]|\.[a-z]+))?\)"#
        )
        return text.matches(of: pattern).map { match in
            let character = match.output[1].substring.map(String.init)
            let named = match.output[2].substring.map(String.init) ?? ""
            if character == nil, let dialog = Self.dialogKeys[named] {
                return dialog
            }
            let key = character ?? Self.keyName(named)
            guard match.output[3].substring != nil else {
                return "cmd+\(key)"
            }
            let modifiers = match.output[4].substring.map(String.init) ?? ""
            let parts = [("command", "cmd"), ("shift", "shift"), ("option", "opt"), ("control", "ctrl")]
                .filter { modifiers.contains(".\($0.0)") }
                .map(\.1)
            return (parts + [key]).joined(separator: "+")
        }
    }

    private static func keyPresses(in text: String) throws -> [String] {
        let pattern = try Regex(#"\.onKeyPress\((?:\.([A-Za-z]+)|keys:\s*\[([^\]]*)\]|characters:\s*CharacterSet\(charactersIn:\s*"([^"]*)"\))"#)
        var keys: [String] = []
        for match in text.matches(of: pattern) {
            if let single = match.output[1].substring {
                keys.append(Self.keyName(String(single)))
            } else if let list = match.output[2].substring {
                keys += list.split(separator: ",").map { Self.keyName($0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
            } else if let characters = match.output[3].substring {
                var seen: [String] = []
                for character in characters.lowercased() {
                    let key = character == " " ? "space" : String(character)
                    if !seen.contains(key) {
                        seen.append(key)
                    }
                }
                keys += seen
            }
        }
        return keys
    }

    private static func keyName(_ named: String) -> String {
        switch named {
        case "rightArrow": "right"
        case "leftArrow": "left"
        case "upArrow": "up"
        case "downArrow": "down"
        default: named
        }
    }

    private static func readSource(_ path: String) throws -> String {
        try String(contentsOf: self.repositoryRoot.appendingPathComponent(path), encoding: .utf8)
    }

    private static func sourceTexts() throws -> [String: String] {
        var texts: [String: String] = [:]
        for url in self.swiftFiles(under: "Sources/Kaset") {
            texts[self.relativePath(url)] = try String(contentsOf: url, encoding: .utf8)
        }
        return texts
    }

    private static func menuTitles(_ read: (String) throws -> String) throws -> Set<String> {
        let literal = try Regex(#"(CommandMenu\()?String\(localized: "([^"]+)"\)"#)
        var titles: Set<String> = []
        func collect(_ text: Substring) {
            for match in text.matches(of: literal) where match.output[1].substring == nil {
                if let title = match.output[2].substring {
                    titles.insert(String(title))
                }
            }
        }
        let app = try read("Sources/Kaset/KasetApp.swift")
        let start = try #require(app.range(of: ".commands {"))
        let end = app.range(of: "private func handleAppExperienceChange", range: start.upperBound ..< app.endIndex)?.lowerBound ?? app.endIndex
        collect(app[start.upperBound ..< end])
        for path in ["Sources/Kaset/Views/Digger/DiggerCommands.swift", "Sources/Kaset/Views/Digging/DiggingCommands.swift"] {
            try collect(read(path)[...])
        }
        let digger = try read("Sources/Kaset/KasetApp+Digger.swift")
        if let range = digger.range(of: "var commandTitle") {
            collect(digger[range.lowerBound...].prefix(400))
        }
        let delegate = try read("Sources/Kaset/AppDelegate.swift")
        for line in delegate.split(separator: "\n") where line.contains("title:") {
            collect(line)
        }
        return titles
    }

    private static func accessibilityIdentifiers() throws -> Set<String> {
        let opener = try Regex("^(extension|enum) AccessibilityID[.{ ]")
        let constant = try Regex("^\\s*static let \\w+ = \"([^\"]+)\"")
        var identifiers: Set<String> = []
        for url in self.swiftFiles(under: "Sources/Kaset") {
            let text = try String(contentsOf: url, encoding: .utf8)
            guard text.contains("AccessibilityID") else { continue }
            var depth = 0
            var inside = false
            var opened = false
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                if !inside, line.firstMatch(of: opener) != nil {
                    inside = true
                    depth = 0
                    opened = false
                }
                guard inside else { continue }
                if let match = line.firstMatch(of: constant), let value = match.output[1].substring {
                    identifiers.insert(String(value))
                }
                let opens = line.count(where: { $0 == "{" })
                depth += opens - line.count(where: { $0 == "}" })
                opened = opened || opens > 0
                if opened, depth <= 0 {
                    inside = false
                }
            }
        }
        return identifiers
    }

    private static func frenchValue(_ entry: [String: Any]) -> String? {
        guard let localizations = entry["localizations"] as? [String: Any],
              let french = localizations["fr"] as? [String: Any]
        else { return nil }
        if let unit = french["stringUnit"] as? [String: Any], let value = unit["value"] as? String, !value.isEmpty {
            return value
        }
        return french["variations"] == nil ? nil : "variations"
    }

    private static func stringsEscaped(_ key: String) -> String {
        key.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func caseName(_ value: some Any) -> String {
        String(describing: value)
    }

    private static func hostName(_ host: DiggingHost) -> String {
        switch host {
        case .music: "music"
        case .youtube: "youtube"
        case .bandcamp: "bandcamp"
        }
    }

    private static func registry() throws -> Registry {
        let url = self.repositoryRoot.appendingPathComponent("Tests/ControlRegistry/controls.json")
        return try JSONDecoder().decode(Registry.self, from: Data(contentsOf: url))
    }

    private static func swiftFiles(under path: String) -> [URL] {
        let root = self.repositoryRoot.appendingPathComponent(path)
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
    }

    private static func relativePath(_ url: URL) -> String {
        url.standardizedFileURL.path.replacingOccurrences(of: self.repositoryRoot.standardizedFileURL.path + "/", with: "")
    }

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var resourcesDirectory: URL {
        self.repositoryRoot.appendingPathComponent("Sources/Kaset/Resources")
    }
}
