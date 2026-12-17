import XCTest

/// Walks the app the way a person does, on a fresh in-memory store with
/// three made-up sets (see `UITestingLaunch` in the app). Each test covers
/// a bug that reached TestFlight.
final class NextBagUITests: XCTestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
  }

  @MainActor
  private func launch() -> XCUIApplication {
    let app = XCUIApplication()
    // Launch arguments win over saved settings, so an earlier run's sort
    // order or filter can't change what the list shows. The names are the
    // app's `SettingsKey` strings; this target doesn't import the app.
    app.launchArguments = ["-UITesting", "-setSortOrder", "theme", "-setKindFilter", "all"]
    app.launch()
    return app
  }

  @MainActor
  private func row(_ name: String, in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: "SetRow-\(name)").firstMatch
  }

  @MainActor
  private func waitFor(_ element: XCUIElement, _ description: String, timeout: TimeInterval = 10) {
    XCTAssertTrue(element.waitForExistence(timeout: timeout), description)
  }

  /// Build 12.1: rows couldn't be selected, so a set never opened.
  @MainActor
  func testTappingASetOpensIt() {
    let app = launch()
    let rover = row("Galaxy Rover", in: app)
    waitFor(rover, "The fixture sets should be listed")
    rover.tap()
    waitFor(app.navigationBars["Galaxy Rover"], "Tapping a set should open its page")
  }

  /// Build 12.1: searching opened a set the user never picked.
  @MainActor
  func testSearchingFiltersWithoutOpeningASet() {
    let app = launch()
    waitFor(row("Galaxy Rover", in: app), "The fixture sets should be listed")
    let search = app.searchFields.firstMatch
    if !search.waitForExistence(timeout: 3) {
      // The search field hides until the list is pulled down a little.
      app.swipeDown()
    }
    waitFor(search, "The list should offer a search field")
    search.tap()
    search.typeText("Lighthouse")

    waitFor(row("Harbor Lighthouse", in: app), "The matching set should stay listed")
    XCTAssertFalse(row("Galaxy Rover", in: app).exists, "Sets that don't match should be hidden")
    XCTAssertFalse(app.navigationBars["Harbor Lighthouse"].exists, "Searching shouldn't open a set")
    XCTAssertFalse(app.navigationBars["Galaxy Rover"].exists, "Searching shouldn't open a set")
  }

  /// Build 17.1: adding progress animated unevenly, and a save could put
  /// back stale progress. A tap should move the bar one brick and keep it.
  @MainActor
  func testAddingABrickMovesTheBarOneBrick() {
    let app = launch()
    let rover = row("Galaxy Rover", in: app)
    waitFor(rover, "The fixture sets should be listed")
    rover.tap()
    waitFor(app.navigationBars["Galaxy Rover"], "Tapping a set should open its page")

    // Found by its spoken label, which the bar sets in place of an identifier.
    let bar = app.descendants(matching: .any)
      .matching(NSPredicate(format: "label == %@", "Rebuild progress"))
      .firstMatch
    waitFor(bar, "The set page should show the progress bar")
    expectValue(of: bar, "30 percent")

    let add = app.buttons["Add brick"]
    waitFor(add, "The set page should offer Add brick")
    add.tap()
    expectValue(of: bar, "40 percent")

    app.buttons["Remove"].firstMatch.tap()
    expectValue(of: bar, "30 percent")
  }

  /// Adding a set saves it and closes the form. Build 16.2 had the form
  /// close early when the camera opened; this checks the plain add path.
  @MainActor
  func testAddingASetSavesIt() {
    let app = launch()
    waitFor(row("Galaxy Rover", in: app), "The fixture sets should be listed")
    app.buttons["Add Set"].firstMatch.tap()

    let name = app.textFields["Name"]
    waitFor(name, "The add form should ask for a name")
    name.tap()
    name.typeText("Moon Base")
    app.buttons["Add"].tap()

    let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: name)
    XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed, "Adding should close the form")
    // On iPhone the new set may open on its own page; otherwise it's listed.
    let opened = app.navigationBars["Moon Base"]
    let listed = row("Moon Base", in: app)
    let wasOpened = opened.waitForExistence(timeout: 5)
    if !(wasOpened || listed.waitForExistence(timeout: 5)) {
      print(app.debugDescription)
      XCTFail("The new set should be saved and shown")
    }
    print("NextBagUITests: new set \(wasOpened ? "opened" : "listed")")
  }

  @MainActor
  private func expectValue(of element: XCUIElement, _ value: String, timeout: TimeInterval = 5) {
    let matches = NSPredicate(format: "value == %@", value)
    let expectation = XCTNSPredicateExpectation(predicate: matches, object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, "Expected \(value), got \(String(describing: element.value))")
  }
}
