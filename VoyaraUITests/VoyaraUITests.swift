import XCTest

final class VoyaraUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testEmptyStateOffersTripCreation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory"]
        app.launch()

        XCTAssertTrue(app.buttons["emptyCreateTripButton"].waitForExistence(timeout: 3))
        app.buttons["emptyCreateTripButton"].tap()
        XCTAssertTrue(app.textFields["tripTitleField"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["destinationSearchField"].exists)
    }

    @MainActor
    func testSettingsExposesBYOKFields() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory"]
        app.launch()

        XCTAssertTrue(app.buttons["settingsButton"].waitForExistence(timeout: 3))
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.textFields["byokBaseURLField"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["byokModelField"].exists)
        XCTAssertTrue(app.secureTextFields["byokAPIKeyField"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments = ["-in-memory"]
            app.launch()
        }
    }
}
