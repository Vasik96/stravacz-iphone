import XCTest

/// Walks through the app against the demo server and keeps a screenshot of every screen.
final class ScreenshotTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testWalkThrough() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset", "-AppleLanguages", "(cs)", "-AppleLocale", "cs_CZ"]
        app.launch()

        let username = app.textFields["username"]
        XCTAssertTrue(username.waitForExistence(timeout: 30))
        shot("01-login")
        // On a freshly booted simulator the first keyboard can give up before it appears.
        for _ in 0..<4 {
            username.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 15) { break }
        }
        // Return moves to the next field, as when typing by hand.
        username.typeText("novak\n")
        app.secureTextFields["password"].typeText("heslo\n")
        app.textFields["canteen"].typeText("0000")
        app.buttons["sign-in"].tap()

        XCTAssertTrue(app.staticTexts["Zůstatek"].waitForExistence(timeout: 20))
        // iOS may offer to save the password.
        let notNow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Teď ne"]
        if app.buttons["Not Now"].waitForExistence(timeout: 3) { app.buttons["Not Now"].tap() } else if notNow.exists { notNow.tap() }
        shot("02-menu")

        app.buttons["Další týden"].tap()
        // 162 is the second meal of next week's Tuesday.
        let meal = app.buttons["meal-162"]
        // `isHittable` is true even under the floating tab bar, so also check where the row is.
        let lowest = app.windows.firstMatch.frame.height - 200
        for _ in 0..<8 where !meal.exists || meal.frame.maxY > lowest { app.swipeUp(velocity: .slow) }
        meal.tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 5))
        shot("03-menu-selected")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["message"].waitForExistence(timeout: 20))
        shot("04-menu-saved")
        XCTAssertTrue(app.buttons["meal-162"].isSelected)
        app.swipeUp()
        shot("05-menu-holiday")

        // Scrolling down minimized the tab bar; scrolling back up expands it.
        app.swipeDown()
        app.tabBars.buttons["Vydáno"].tap()
        XCTAssertTrue(app.navigationBars["Vydané obědy"].waitForExistence(timeout: 10))
        shot("06-issued")
        app.tabBars.buttons["Info"].tap()
        XCTAssertTrue(app.staticTexts["Školní jídelna Ukázková"].waitForExistence(timeout: 10))
        shot("07-info")
        app.swipeUp()
        shot("08-info-statement")
        app.tabBars.buttons["Nastavení"].tap()
        shot("09-settings")
        app.buttons["theme"].tap()
        app.buttons["Tmavý"].tap()
        shot("10-settings-dark")
        app.tabBars.buttons["Jídelníček"].tap()
        shot("11-menu-dark")
    }
}
