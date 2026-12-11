import XCTest

/// Info card, the pace method in Settings, and the satellite map toggle.
final class CourseInfoTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--offline"] + arguments
        app.launch()
        return app
    }

    func testInfoCardFollowsThePaceMethodChosenInSettings() {
        let app = launch(["--open-sample"])
        XCTAssertTrue(app.buttons["hardest-climb"].waitForExistence(timeout: 10))
        app.buttons["hardest-climb"].swipeUp(velocity: .fast)
        let card = app.descendants(matching: .any)["course-info"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["To the summit"].exists)
        XCTAssertTrue(app.staticTexts["Estimate: Effort distance"].exists)

        app.buttons["back-to-library"].tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        let tobler = app.buttons["Hiking speed (Tobler)"]
        XCTAssertTrue(tobler.waitForExistence(timeout: 5))
        tobler.tap()
        app.buttons["Done"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sample course'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["hardest-climb"].waitForExistence(timeout: 10))
        app.buttons["hardest-climb"].swipeUp(velocity: .fast)
        XCTAssertTrue(app.staticTexts["Estimate: Hiking speed (Tobler)"].waitForExistence(timeout: 5))
    }

    func testSatelliteMapTogglesWithTheTerrain() {
        let app = launch(["--open-sample"])
        let toggle = app.buttons["toggle-map"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        XCTAssertTrue(app.descendants(matching: .any)["course-map"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["reset-camera"].exists, "camera reset belongs to the 3D view")
        toggle.tap()
        XCTAssertTrue(app.buttons["reset-camera"].waitForExistence(timeout: 3))
    }

    func testFlyAlongPlaysThePausesAndFollowsTheSelectedClimb() {
        let app = launch(["--open-sample"])
        let fly = app.buttons["fly"]
        XCTAssertTrue(fly.waitForExistence(timeout: 10))
        XCTAssertEqual(fly.label, "Fly the course")
        fly.tap()
        XCTAssertTrue(app.descendants(matching: .any)["flight-readout"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["fly-speed"].exists)
        app.buttons["fly-speed"].tap()
        XCTAssertEqual(app.buttons["fly-speed"].label, "Speed 2 times")
        app.buttons["fly"].tap() // pause
        XCTAssertFalse(app.descendants(matching: .any)["flight-readout"].waitForExistence(timeout: 1))

        app.buttons["hardest-climb"].tap()
        XCTAssertTrue(app.buttons["fly"].label.hasPrefix("Fly Climb "))
    }
}
