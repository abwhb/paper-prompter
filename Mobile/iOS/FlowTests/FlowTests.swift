import XCTest

final class FlowTests: XCTestCase {
    func testScriptAndNotes() throws {
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try a practice script"]
        if sample.waitForExistence(timeout: 4) {
            sample.tap()
        } else {
            app.buttons["Scripts"].tap()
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
        func testLink() throws { try checkShare("link") }
        func testMovie() throws { try checkShare("video") }
        func testMovieWithLink() throws { try checkShare("both") }
        #if PAPER_PHOTOS_TEST
            func testAttachVideoToURL() throws { try checkShare("photos") }
        #endif
        private func checkShare(_ kind: String) throws {
            let movie = kind != "link"
            let receiver = XCUIApplication()
            receiver.launch()
            XCTAssertTrue(receiver.buttons["New idea"].waitForExistence(timeout: 8))
            receiver.terminate()
            let host = XCUIApplication(bundleIdentifier: "local.paper.TestHost")
            host.launchArguments = [kind]
            host.launch()
            let target = host.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "First Draft")
            ).firstMatch
            guard target.waitForExistence(timeout: 6) else {
                print(host.debugDescription)
                XCTFail("Missing First Draft")
                return
            }
            let menu = XCTAttachment(screenshot: host.screenshot())
            menu.name = "Menu-" + kind
            menu.lifetime = .keepAlways
            add(menu)
            target.tap()
            let button = host.buttons[movie ? "Save video" : "Save link"]
            if kind == "photos" {
                let addVideo = host.buttons["Add video from Photos"]
                guard addVideo.waitForExistence(timeout: 6) else { return XCTFail("No Photos option") }
                addVideo.tap()
                let clip = host.images.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Video, four seconds")).firstMatch
                guard clip.waitForExistence(timeout: 6) else {
                    print(host.debugDescription)
                    return XCTFail("No test video in Photos")
                }
                // Photos exposes the label on an image inside the tappable grid tile.
                let rect = clip.frame
                XCTAssertTrue(host.frame.contains(rect))
                host.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: rect.midX, dy: rect.midY)).tap()
            }
            guard button.waitForExistence(timeout: 6) else {
                print(host.debugDescription)
                XCTFail("Missing extension")
                return
            }
            XCTAssertTrue(button.isEnabled)
            if !movie { XCTAssertTrue(host.buttons["Add video from Photos"].exists) }
            let shot = XCTAttachment(screenshot: host.screenshot())
            shot.name = "Extension-" + kind
            shot.lifetime = .keepAlways
            add(shot)
            let unique = (movie ? "Sample movie " : "Camera angle ") + String(UUID().uuidString.prefix(5))
            let title = host.textFields.firstMatch
            title.tap()
            title.typeText(unique)
            button.tap()
            XCTAssertTrue(button.waitForNonExistence(timeout: 5))
            let app = XCUIApplication()
            app.launch()
            if movie { app.buttons["Videos"].tap() }
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", unique)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 6))
            row.tap()
            XCTAssertTrue(app.textFields["Paste a Reel or web link"].waitForExistence(timeout: 5))
            if kind != "video" {
                XCTAssertEqual(
                    app.textFields["Paste a Reel or web link"].value as? String,
                    "https://www.instagram.com/reel/DEMO/")
            }
            if movie {
                let play = app.buttons["Play saved video"]
                XCTAssertTrue(play.waitForExistence(timeout: 5))
                let card = XCTAttachment(screenshot: app.screenshot())
                card.name = "Saved-" + kind
                card.lifetime = .keepAlways
                add(card)
                play.tap()
                let done = app.buttons["Close playback"]
                guard done.waitForExistence(timeout: 5) else {
                    print(app.debugDescription)
                    return XCTFail("No playback sheet")
                }
                let playback = XCTAttachment(screenshot: app.screenshot())
                playback.name = "Playing-" + kind
                playback.lifetime = .keepAlways
                add(playback)
                done.tap()
                XCTAssertTrue(done.waitForNonExistence(timeout: 4))
            } else {
                XCTAssertTrue(app.buttons["Add video from Photos"].exists)
            }
        }
    }
#endif
