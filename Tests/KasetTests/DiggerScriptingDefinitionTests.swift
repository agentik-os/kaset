import Foundation
import Testing
@testable import Kaset

@Suite("DIGGER scripting definition", .serialized, .tags(.service))
struct DiggerScriptingDefinitionTests {
    private func loadScriptingDefinition() throws -> XMLDocument {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent("Sources/Kaset/Resources/Kaset.sdef"))
        return try XMLDocument(data: data)
    }

    private struct Command {
        let name: String
        let code: String
        let className: String
    }

    private static let commands = [
        Command(name: "digger tool", code: "Kastdtoo", className: "KasetDiggerToolCommand"),
        Command(name: "search bandcamp", code: "Kastbcsr", className: "KasetSearchBandcampCommand"),
        Command(name: "play bandcamp", code: "Kastbcpl", className: "KasetPlayBandcampCommand"),
        Command(name: "open bandcamp", code: "Kastbcop", className: "KasetOpenBandcampCommand"),
        Command(name: "get similar", code: "Kastsiml", className: "KasetGetSimilarCommand"),
        Command(name: "find vinyl", code: "Kastvinl", className: "KasetFindVinylCommand"),
        Command(name: "add to bandcamp wishlist", code: "Kastbcwl", className: "KasetAddToBandcampWishlistCommand"),
    ]

    @Test("DIGGER commands exist with their codes, classes and text results")
    func commandsExist() throws {
        let document = try self.loadScriptingDefinition()
        let suite = "//suite[@name='Kaset Suite']"
        for command in Self.commands {
            let path = "\(suite)/command[@name='\(command.name)' and @code='\(command.code)']"
            #expect(try !document.nodes(forXPath: "\(path)/cocoa[@class='\(command.className)']").isEmpty, "\(command.name)")
            #expect(try !document.nodes(forXPath: "\(path)/result[@type='text']").isEmpty, "\(command.name)")
            let commandClass: AnyClass? = NSClassFromString(command.className)
            #expect(commandClass?.isSubclass(of: NSScriptCommand.self) == true, "\(command.className)")
        }
    }

    @Test("digger tool declares the arguments and origin keys")
    func diggerToolParameters() throws {
        let document = try self.loadScriptingDefinition()
        let path = "//command[@name='digger tool']"
        #expect(try !document.nodes(forXPath: "\(path)/direct-parameter[@type='text']").isEmpty)
        #expect(try !document.nodes(forXPath:
            "\(path)/parameter[@name='arguments' and @code='Karg' and @type='text' and @optional='yes']/cocoa[@key='arguments']").isEmpty)
        #expect(try !document.nodes(forXPath:
            "\(path)/parameter[@name='origin' and @code='Korg' and @optional='yes']/cocoa[@key='origin']").isEmpty)
    }

    @Test("Convenience parameters are declared")
    func convenienceParameters() throws {
        let document = try self.loadScriptingDefinition()
        #expect(try !document.nodes(forXPath: "//command[@name='search bandcamp']/parameter[@code='Klim']/cocoa[@key='limit']").isEmpty)
        #expect(try !document.nodes(forXPath: "//command[@name='play bandcamp']/parameter[@code='Ktrk']/cocoa[@key='track']").isEmpty)
        #expect(try !document.nodes(forXPath: "//command[@name='find vinyl']/parameter[@code='Kart']/cocoa[@key='artist']").isEmpty)
        #expect(try !document.nodes(forXPath: "//command[@name='find vinyl']/parameter[@code='Kttl']/cocoa[@key='title']").isEmpty)
        #expect(try !document.nodes(forXPath: "//command[@name='get similar']/direct-parameter[@optional='yes']").isEmpty)
    }

    @Test("Parameter codes are unique within each command")
    func parameterCodesUnique() throws {
        let document = try self.loadScriptingDefinition()
        for command in try document.nodes(forXPath: "//command") {
            let codes = try command.nodes(forXPath: "parameter/@code").compactMap(\.stringValue)
            #expect(codes.count == Set(codes).count)
        }
    }
}
