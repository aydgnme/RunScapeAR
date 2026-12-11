import XCTest

/// The GPX-first MVP flow (M3). `--ui-testing` starts with an empty library; `--offline` keeps
/// the terrain out so results don't depend on the network (route-only mode is a supported state).
final class MVPFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--offline"] + arguments
        app.launch()
        return app
    }

    func testEmptyLibraryOpensTheSampleCourse() {
        let app = launch([])
        XCTAssertTrue(app.staticTexts["Study a course before you run it"].waitForExistence(timeout: 5))
        app.buttons["try-sample"].tap()
        XCTAssertTrue(app.otherElements["course-stats"].waitForExistence(timeout: 10)
            || app.staticTexts["course-stats"].waitForExistence(timeout: 1))
        XCTAssertTrue(app.buttons["hardest-climb"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["terrain-pill"].exists, "offline shows the route-only pill")
    }

    func testHardestLineSelectsAndClearsTheClimb() {
        let app = launch(["--open-sample"])
        let hardest = app.buttons["hardest-climb"]
        XCTAssertTrue(hardest.waitForExistence(timeout: 10))
        hardest.tap()
        let card = app.descendants(matching: .any)["selection-card"]
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        app.buttons["clear-selection"].tap()
        XCTAssertFalse(card.waitForExistence(timeout: 1))
    }

    func testExpandedPanelListsClimbsInRouteOrder() {
        let app = launch(["--open-sample"])
        XCTAssertTrue(app.buttons["hardest-climb"].waitForExistence(timeout: 10))
        app.buttons["hardest-climb"].swipeUp(velocity: .fast)
        app.buttons["hardest-climb"].swipeUp(velocity: .fast)
        let allClimbs = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All climbs'")).firstMatch
        XCTAssertTrue(allClimbs.waitForExistence(timeout: 3))
        allClimbs.tap()
        let first = app.buttons["section-climb-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        first.tap()
        XCTAssertTrue(app.descendants(matching: .any)["selection-card"].waitForExistence(timeout: 3))
    }

    func testProfileScrubShowsAReadout() {
        let app = launch(["--open-sample"])
        XCTAssertTrue(app.buttons["hardest-climb"].waitForExistence(timeout: 10))
        app.buttons["hardest-climb"].swipeUp()
        let profile = app.descendants(matching: .any)["elevation-profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 3))
        let start = profile.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let end = profile.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        let readout = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '· GPX'")).firstMatch
        XCTAssertTrue(
            readout.waitForExistence(timeout: 2),
            app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | ")
        )
    }

    func testBackShowsTheLibraryAndReopens() {
        let app = launch(["--open-sample"])
        XCTAssertTrue(app.buttons["back-to-library"].waitForExistence(timeout: 10))
        app.buttons["back-to-library"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sample course'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["hardest-climb"].waitForExistence(timeout: 10))
    }
}
