import XCTest

final class MVPFlowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFirstLaunchCanSkipSourcesAndReturnToSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-onboarding"]
        app.launch()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 15))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["Let's get started"].waitForExistence(timeout: 5))
        app.buttons["Let's get started"].tap()
        XCTAssertTrue(app.buttons["Continue to library"].waitForExistence(timeout: 5))
        app.buttons["Continue to library"].tap()
        XCTAssertTrue(app.buttons["Account and library options"].waitForExistence(timeout: 10))
        app.buttons["Account and library options"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Account and library options"].exists)
        XCTAssertTrue(app.buttons["Manage data sources"].waitForExistence(timeout: 15))
        saveScreenshot(app, name: "mvp-library")
    }

    @MainActor
    func testSkippingOnboardingStillAllowsSourceChoice() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-onboarding"]
        app.launch()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 10))
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.buttons["Connect with Strava"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Continue to library"].exists)
        saveScreenshot(app, name: "mvp-sources")
    }

    @MainActor
    func testReturningUserSkipsIntroduction() {
        let app = XCUIApplication()
        app.launchArguments = ["-hasCompletedOnboarding", "YES", "-hasCompletedSourceSetup", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Account and library options"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Let's get started"].exists)
    }

    @MainActor
    func testLoginShowsConfigurationErrorAndCanReopenIntroduction() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview-login"]
        app.launch()
        XCTAssertTrue(app.buttons["Connect with Strava"].waitForExistence(timeout: 10))
        app.buttons["Connect with Strava"].tap()
        XCTAssertTrue(app.staticTexts["Strava sign-in isn't available yet. Please try again later."]
            .waitForExistence(timeout: 5))
        app.buttons["New here? See how it works"].tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 5))
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.buttons["Connect with Strava"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLibrarySearchCanClearNoResults() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview-library"]
        app.launch()
        let search = app.textFields["Find an activity"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("zzznomatch")
        XCTAssertTrue(app.buttons["Clear search"].waitForExistence(timeout: 5))
        app.buttons["Clear search"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Account and library options"].exists)
    }

    @MainActor
    func testRouteMapCanChangeStyleAndReframe() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview-detail"]
        app.launch()
        // Scroll beside the interactive scene so the gesture moves the page.
        let page = app.scrollViews.firstMatch
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.8)).press(
            forDuration: 0.1,
            thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.35))
        )
        let satellite = app.segmentedControls.buttons["Satellite"]
        XCTAssertTrue(satellite.waitForExistence(timeout: 15))
        satellite.tap()
        XCTAssertTrue(satellite.isSelected)
        let reframe = app.buttons["Show entire route"]
        XCTAssertTrue(reframe.exists)
        reframe.tap()
        let standard = app.segmentedControls.buttons["Trail map"]
        standard.tap()
        XCTAssertTrue(standard.isSelected)
        saveScreenshot(app, name: "geographic-route-detail")
    }

    @MainActor
    func testTerrainCameraControlsWithLiveData() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_LIVE_TERRAIN_TEST"] == "1",
            "Enable RUN_LIVE_TERRAIN_TEST to exercise live DEM and imagery."
        )
        let app = XCUIApplication()
        app.launchArguments = ["--preview-terrain"]
        app.launch()
        let top = app.buttons["Top view"]
        XCTAssertTrue(top.waitForExistence(timeout: 60))
        saveScreenshot(app, name: "terrain-orbit-polished")
        top.tap()
        let orbit = app.buttons["Orbit view"]
        XCTAssertTrue(orbit.waitForExistence(timeout: 5))
        saveScreenshot(app, name: "terrain-top-polished")
        orbit.tap()
        XCTAssertTrue(top.waitForExistence(timeout: 5))
        app.buttons["Map sources"].tap()
        XCTAssertTrue(app.buttons["Satellite imagery © Apple"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Elevation: Mapzen & contributors"].exists)
    }

    @MainActor
    private func saveScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
