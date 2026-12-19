import Testing
@testable import NextBag

/// A set picked in a sheet opens only once the sheet has closed, so its
/// page never pushes mid-dismissal (which left a blank title on iPhone).
struct SheetPickTests {
  /// Closes the sheet and waits for what the pick hands on, giving up
  /// after `limit` so a pick that never comes doesn't hang the test. The
  /// limit is generous because the hand-off runs on the main actor, which
  /// other suites' store tests can keep busy for seconds on CI; a pick that
  /// arrives returns at once.
  private func handOff(from pick: SheetPick<String>, limit: Duration = .seconds(10)) async -> String? {
    var opened: String?
    pick.sheetClosed { opened = $0 }
    let deadline = ContinuousClock.now + limit
    while opened == nil, pick.isPending, ContinuousClock.now < deadline {
      try? await Task.sleep(for: .milliseconds(10))
    }
    return opened
  }

  @Test func handsOnThePickOnceTheSheetCloses() async {
    let pick = SheetPick<String>()
    pick.pick("Moon Base")
    #expect(pick.isPending)
    #expect(await handOff(from: pick) == "Moon Base")
    #expect(!pick.isPending)
  }

  @Test func closingWithNothingPickedOpensNothing() async {
    let pick = SheetPick<String>()
    #expect(await handOff(from: pick, limit: .milliseconds(100)) == nil)
  }

  @Test func aLaterPickReplacesAnEarlierOne() async {
    let pick = SheetPick<String>()
    pick.pick("Galaxy Rover")
    pick.pick("Harbor Lighthouse")
    #expect(await handOff(from: pick) == "Harbor Lighthouse")
  }

  @Test func waitsOutTheDelayEvenWhenTheSheetClosesSooner() async {
    let pick = SheetPick<String>()
    let start = ContinuousClock.now
    pick.pick("Moon Base", after: .milliseconds(200))
    #expect(await handOff(from: pick) == "Moon Base")
    #expect(ContinuousClock.now - start >= .milliseconds(200))
  }

  @Test func cancellingDropsAPickWaitingOutItsDelay() async {
    let pick = SheetPick<String>()
    var opened: String?
    pick.pick("Moon Base", after: .milliseconds(100))
    pick.sheetClosed { opened = $0 }
    pick.cancel()
    #expect(!pick.isPending)
    try? await Task.sleep(for: .milliseconds(250))
    #expect(opened == nil)
  }

  @Test func eachPickIsHandedOnOnce() async {
    let pick = SheetPick<String>()
    pick.pick("Moon Base")
    #expect(await handOff(from: pick) == "Moon Base")
    // A second sheet closing without a new pick opens nothing.
    #expect(await handOff(from: pick, limit: .milliseconds(100)) == nil)
  }
}
