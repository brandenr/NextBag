import Foundation
import Testing
@testable import NextBagKit

/// The String Catalogs turn counts into English plurals. These pin the words
/// users saw before the catalogs, so a wrong key or variant shows up here.
struct LocalizedPluralTests {
  @Test func appCatalogPicksTheSingularForOne() {
    #expect(String(localized: "\(1) bags") == "1 bag")
    #expect(String(localized: "\(1) pieces") == "1 piece")
    #expect(String(localized: "\(1) sets") == "1 set")
    #expect(String(localized: "\(1) sets found") == "1 set found")
    #expect(String(localized: "\(1) sets found in \("sets.csv").") == "1 set found in sets.csv.")
    #expect(String(localized: "Import \(1) Sets") == "Import 1 Set")
    #expect(String(localized: "Delete \(1) Sets") == "Delete Set")
    #expect(String(localized: "Its \(1) photos go too.") == "Its photo goes too.")
    #expect(String(localized: "\(1) photos couldn't be loaded.") == "One photo couldn't be loaded.")
    #expect(String(localized: "\(1) sets the catalogs had nothing more for are skipped for up to a month.")
      == "1 set the catalogs had nothing more for is skipped for up to a month.")
  }

  @Test func appCatalogKeepsThePluralForMore() {
    #expect(String(localized: "\(3) bags") == "3 bags")
    #expect(String(localized: "\(2) sets found in \("sets.csv").") == "2 sets found in sets.csv.")
    #expect(String(localized: "Delete \(2) Sets") == "Delete 2 Sets")
    #expect(String(localized: "\(2) photos couldn't be loaded.") == "2 photos couldn't be loaded.")
  }

  /// The package's own catalog ships in its resource bundle.
  @Test func packageCatalogIsBundled() {
    #expect(CollectionCounts(newBuilds: 1).newBuildSummary == "1 new build")
    #expect(CollectionCounts(newBuilds: 2).newBuildSummary == "2 new builds")
    #expect(AddBagOutcome.allBuilt(count: 1).answer(setName: "Falcon") == "The 1 bag of Falcon is built already.")
    #expect(SetProgressSummary(name: "Falcon", kind: .newBuild, progress: 1, bagsDone: 1, bagCount: 1).spokenProgress == "Its 1 bag is built.")
  }
}
