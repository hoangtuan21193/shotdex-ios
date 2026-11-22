import Foundation
import Testing
@testable import ShotDex

/// FS-19.07b AC-246 — the condition menus of New Smart Album with a server
/// source `NAS Home` and a drive `T7 RAW Archive`: the field menu has
/// **Also on Server**, and the **Source** value menu lists Photos Library and
/// the drive but never the server, which is asked through Also on Server.
struct SmartAlbumFieldListTests {

    @Test func fieldMenuOffersAlsoOnServer() {
        for extended in [false, true] {
            let fields = RuleField.selectableCases(extendedMetadata: extended)
            #expect(fields.contains(.alsoOnServer), "extendedMetadata \(extended)")
            #expect(fields.contains(.source), "extendedMetadata \(extended)")
        }
    }

    @Test func sourceMenuLeavesTheServerToAlsoOnServer() throws {
        let database = try AppDatabase.makeEmpty()
        let store = SourceStore(database: database)
        let drive = try store.addFolder(name: "T7 RAW Archive", bookmark: Data([1]), includesSubfolders: true,
                                        pairsRawAndJpeg: true, kind: "drive")
        let nas = try store.addServer(name: "NAS Home", connectionId: "C1")

        let choices = try store.ruleChoices()

        #expect(Set(choices.sources.map(\.name)) == ["Photos Library", "T7 RAW Archive"])
        #expect(choices.sources.map(\.id).contains(drive))
        #expect(!choices.sources.contains { $0.id == nas || $0.name == "NAS Home" })
        #expect(choices.servers == [.init(id: nas, name: "NAS Home")])
        #expect(choices.connections == [nas: "C1"])
    }

    /// No source added yet: Source still offers Photos Library, and Also on
    /// Server has no server to pick (AC-247 shows the hint instead).
    @Test func noSourcesLeavesPhotosLibraryOnly() throws {
        let choices = try SourceStore(database: AppDatabase.makeEmpty()).ruleChoices()
        #expect(choices.sources.map(\.name) == ["Photos Library"])
        #expect(choices.servers.isEmpty)
        #expect(choices.connections.isEmpty)
    }
}
