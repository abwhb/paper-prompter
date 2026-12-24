import XCTest

final class FlowTests: XCTestCase {
    func testScriptAndNotes() throws {
        let app=XCUIApplication()
        app.launch()
        let sample=app.buttons["Try a practice script"]
        if sample.waitForExistence(timeout:4) {sample.tap()}
        else {app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "Two ways to start")).firstMatch.tap()}
        let open=app.buttons["Open prompter"]
        XCTAssertTrue(open.waitForExistence(timeout:6))
        let editor=XCTAttachment(screenshot:app.screenshot());editor.name="Script";editor.lifetime = .keepAlways;add(editor)
        open.tap()
        let play=app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout:5))
        let reader=XCTAttachment(screenshot:app.screenshot());reader.name="Reader";reader.lifetime = .keepAlways;add(reader)
        play.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout:3))
        app.buttons["Pause"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Notebook"].waitForExistence(timeout:5))
        app.buttons["Notebook"].tap()
        XCTAssertTrue(app.buttons["New idea"].waitForExistence(timeout:5))
        app.buttons["New idea"].tap()
        let title=app.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout:4))
        let testName="Storyboard "+String(UUID().uuidString.prefix(5))
        title.tap();title.typeText(testName)
        app.buttons["Notebook"].tap()
        app.terminate();app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",testName)).firstMatch.waitForExistence(timeout:5))
    }
}
