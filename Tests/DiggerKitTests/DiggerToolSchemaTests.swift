import DiggerKit
import Foundation
import Testing

@Suite("DIGGER tool schemas")
struct DiggerToolSchemaTests {
    @Test("Every tool has an object schema whose required keys are declared properties")
    func schemasAreObjects() throws {
        for tool in DiggerTool.allCases {
            let schema = tool.parameters
            #expect(schema["type"] == "object", "\(tool.rawValue)")
            let properties = try #require(schema["properties"]?.objectValue, "\(tool.rawValue)")
            for key in tool.requiredKeys {
                #expect(properties[key] != nil, "\(tool.rawValue) requires undeclared \(key)")
            }
            #expect(!tool.description.isEmpty)
        }
    }

    @Test("Tool names are unique snake_case")
    func namesAreSnakeCase() {
        let names = DiggerTool.allCases.map(\.rawValue)
        #expect(Set(names).count == names.count)
        for name in names {
            #expect(name.range(of: #"^[a-z]+(_[a-z]+)*$"#, options: .regularExpression) != nil, "\(name)")
        }
    }

    @Test("Only wishlist, like and follow write to an account, under a quota or a confirmation")
    func accountWritesAreConfirmed() {
        let account = DiggerTool.allCases.filter { $0.writeScope == .account }
        #expect(account == [.bandcampWishlistAdd, .likeCurrent, .bandcampFollow])
        for tool in account {
            #expect(tool.requiresConfirmation, "\(tool.rawValue)")
            #expect(tool.description.contains("confirmation"), "\(tool.rawValue)")
            #expect(tool.description.contains("daily quota"), "\(tool.rawValue)")
            #expect(tool.description.contains("Undo"), "\(tool.rawValue)")
            #expect(tool.defaultTimeout >= 300, "\(tool.rawValue) waits for the user")
        }
        #expect(DiggerTool.allCases.filter(\.requiresConfirmation) == account)
    }

    @Test("Only memory_save and crate_suggest write locally, without a confirmation")
    func localWrites() {
        let local = DiggerTool.allCases.filter { $0.writeScope == .local }
        #expect(local == [.memorySave, .crateSuggest])
        for tool in local {
            #expect(!tool.requiresConfirmation)
            #expect(tool.requiredKeys.contains("reason"), "\(tool.rawValue) needs a reason")
            #expect(tool.requiredKeys.contains("source"), "\(tool.rawValue) needs a source")
        }
        #expect(DiggerTool.allCases.filter(\.isMutating) == [.bandcampWishlistAdd, .memorySave, .crateSuggest, .likeCurrent, .bandcampFollow])
    }

    @Test("Reading tools write nothing")
    func readersWriteNothing() {
        for tool: DiggerTool in [
            .memorySearch, .influenceList, .foryouList, .dataChores, .nowPlaying, .bandcampSearch, .findVinyl,
            .versionCheck, .sceneSearch, .sceneArtist, .sceneLabel, .sceneNextNights,
        ] {
            #expect(tool.writeScope == .none, "\(tool.rawValue)")
            #expect(!tool.isMutating)
        }
    }

    @Test("Tool definitions publish the write scope and the confirmation flag")
    func definitionsPublishWrites() {
        for tool in DiggerTool.allCases {
            #expect(tool.definition["writes"]?.stringValue == tool.writeScope.rawValue)
            #expect(tool.definition["confirmation"]?.boolValue == tool.requiresConfirmation)
            #expect(tool.definition["mutating"]?.boolValue == tool.isMutating)
        }
    }

    @Test("No tool buys, unfollows, unlikes, removes, deletes or posts")
    func noForbiddenTools() {
        let forbidden: Set = [
            "buy", "purchase", "pay", "order", "unfollow", "unlike", "remove", "delete", "edit", "post", "checkout", "cart",
        ]
        for tool in DiggerTool.allCases {
            let words = Set(tool.rawValue.split(separator: "_").map(String.init))
            let verb = words.subtracting(["where", "to"])
            #expect(tool == .openWhereToBuy || verb.isDisjoint(with: forbidden), "\(tool.rawValue)")
        }
        #expect(DiggerTool.openWhereToBuy.description.contains("Open"))
    }

    @Test("Required keys match the spec")
    func requiredKeys() {
        #expect(DiggerTool.bandcampSearch.requiredKeys == ["query"])
        #expect(DiggerTool.playMusic.requiredKeys == ["videoIds"])
        #expect(DiggerTool.playback.requiredKeys == ["action"])
        #expect(DiggerTool.bandcampSimilar.requiredKeys.isEmpty)
        #expect(DiggerTool.nowPlaying.requiredKeys.isEmpty)
        #expect(DiggerTool.memorySearch.requiredKeys.isEmpty)
        #expect(DiggerTool.memorySave.requiredKeys == ["reason", "source"])
        #expect(DiggerTool.crateSuggest.requiredKeys == ["find_ids", "reason", "source"])
        #expect(DiggerTool.likeCurrent.requiredKeys.isEmpty)
        #expect(DiggerTool.influenceList.requiredKeys.isEmpty)
        #expect(DiggerTool.foryouList.requiredKeys.isEmpty)
        #expect(DiggerTool.dataChores.requiredKeys == ["chore"])
        #expect(DiggerTool.versionCheck.requiredKeys.isEmpty)
        #expect(DiggerTool.sceneSearch.requiredKeys == ["query"])
        #expect(DiggerTool.sceneArtist.requiredKeys == ["name"])
        #expect(DiggerTool.sceneLabel.requiredKeys == ["name"])
        #expect(DiggerTool.sceneNextNights.requiredKeys.isEmpty)
        #expect(DiggerTool.bandcampFollow.requiredKeys == ["url"])
    }

    @Test("like_current takes no arguments, so it can only like what is playing")
    func likeTakesNoArguments() throws {
        let properties = try #require(DiggerTool.likeCurrent.parameters["properties"]?.objectValue)
        #expect(properties.isEmpty)
        #expect(DiggerTool.likeCurrent.parameters["additionalProperties"] == false)
    }

    @Test("The schemas listing is valid JSON with every tool")
    func schemasListing() throws {
        let text = DiggerTool.schemasJSON().prettyString()
        let parsed = try DiggerJSON(parsing: text)
        let tools = try #require(parsed["tools"]?.arrayValue)
        #expect(tools.count == DiggerTool.allCases.count)
        #expect(tools.first?["name"] == "now_playing")
    }

    @Test("Default timeouts")
    func timeouts() {
        #expect(DiggerTool.bandcampSearch.defaultTimeout == 60)
        #expect(DiggerTool.findVinyl.defaultTimeout == 120)
        #expect(DiggerTool.bandcampSimilar.defaultTimeout == 120)
        #expect(DiggerTool.bandcampWishlistAdd.defaultTimeout == 300)
        #expect(DiggerTool.likeCurrent.defaultTimeout == 300)
        #expect(DiggerTool.dataChores.defaultTimeout == 300)
        #expect(DiggerTool.influenceList.defaultTimeout == 180)
        #expect(DiggerTool.foryouList.defaultTimeout == 180)
        #expect(DiggerTool.memorySearch.defaultTimeout == 60)
        #expect(DiggerTool.versionCheck.defaultTimeout == 180)
        #expect(DiggerTool.sceneNextNights.defaultTimeout == 180)
        #expect(DiggerTool.sceneArtist.defaultTimeout == 120)
        #expect(DiggerTool.bandcampFollow.defaultTimeout == 300)
    }
}

@Suite("DIGGER JSON")
struct DiggerJSONTests {
    @Test("Round-trips nested values with sorted keys and unescaped slashes")
    func roundTrip() throws {
        let value: DiggerJSON = ["b": [1, 2.5, "x/y"], "a": ["ok": true, "none": nil]]
        let text = value.encodedString()
        #expect(text == #"{"a":{"none":null,"ok":true},"b":[1,2.5,"x/y"]}"#)
        #expect(try DiggerJSON(parsing: text) == value)
    }

    @Test("Subscripts and accessors")
    func accessors() throws {
        let value = try DiggerJSON(parsing: #"{"n":3,"s":"t","l":[true]}"#)
        #expect(value["n"]?.intValue == 3)
        #expect(value["s"]?.stringValue == "t")
        #expect(value["l"]?[0]?.boolValue == true)
        #expect(value["missing"] == nil)
    }
}
