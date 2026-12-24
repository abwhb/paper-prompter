import XCTest

final class FlowTests: XCTestCase {
    func testScriptAndNotes() throws {
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try a practice script"]
        if sample.waitForExistence(timeout: 4) {
            sample.tap()
        } else {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Two ways to start")).firstMatch.tap()
        }
        let open = app.buttons["Open prompter"]
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        let editor = XCTAttachment(screenshot: app.screenshot())
        editor.name = "Script"
        editor.lifetime = .keepAlways
        add(editor)
        open.tap()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        let reader = XCTAttachment(screenshot: app.screenshot())
        reader.name = "Reader"
        reader.lifetime = .keepAlways
        add(reader)
        play.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 3))
        app.buttons["Pause"].tap()
        app.buttons["Reader settings"].tap()
        XCTAssertTrue(
            app.staticTexts["Video quality"].waitForExistence(timeout: 5)
                || app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Video quality")).firstMatch.exists
        )
        app.navigationBars.buttons["Done"].firstMatch.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Notebook"].waitForExistence(timeout: 5))
        app.buttons["Notebook"].tap()
        XCTAssertTrue(app.buttons["New idea"].waitForExistence(timeout: 5))
        app.buttons["New idea"].tap()
        let title = app.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        let testName = "Storyboard " + String(UUID().uuidString.prefix(5))
        title.tap()
        title.typeText(testName)
        app.buttons["Notebook"].tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", testName)).firstMatch.waitForExistence(
                timeout: 5))
    }
}

#if PAPER_SHARE_TEST
    final class ShareTests: XCTestCase {
        func testSharingFromAnotherApp() throws {
            let host = XCUIApplication(bundleIdentifier: "local.paper.TestHost")
            host.launch()
            let target = host.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "Paper Prompter")
            ).firstMatch
            guard target.waitForExistence(timeout: 6) else {
                print(host.debugDescription)
                XCTFail("Missing Paper Prompter")
                return
            }
            target.tap()
            let button = host.buttons["Save idea"]
            guard button.waitForExistence(timeout: 6) else {
                print(host.debugDescription)
                XCTFail("Missing extension")
                return
            }
            let shot = XCTAttachment(screenshot: host.screenshot())
            shot.name = "Extension"
            shot.lifetime = .keepAlways
            add(shot)
            let unique = "Camera angle " + String(UUID().uuidString.prefix(4))
            let title = host.textFields.firstMatch
            title.tap()
            title.typeText(unique)
            button.tap()
            XCTAssertTrue(button.waitForNonExistence(timeout: 5))
            let app = XCUIApplication()
            app.launch()
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", unique)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 6))
            row.tap()
            XCTAssertTrue(app.textFields["Paste a Reel or web link"].waitForExistence(timeout: 5))
            XCTAssertEqual(
                app.textFields["Paste a Reel or web link"].value as? String, "https://www.instagram.com/reel/DEMO/")
        }
    }
#endif
