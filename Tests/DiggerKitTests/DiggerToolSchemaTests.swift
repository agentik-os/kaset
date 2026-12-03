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

    @Test("Only the wishlist tool is mutating")
    func onlyWishlistMutates() {
        let mutating = DiggerTool.allCases.filter(\.isMutating)
        #expect(mutating == [.bandcampWishlistAdd])
    }

    @Test("No tool buys, follows, removes, deletes or posts")
    func noForbiddenTools() {
        let forbidden: Set = ["buy", "purchase", "follow", "unfollow", "remove", "delete", "edit", "post", "checkout", "cart"]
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
