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
        func testSelectedText() throws { try checkShare("excerpt") }
        func testXPostWithCaption() throws { try checkShare("xpost") }
        func testTikTokMovieWithShortLink() throws { try checkShare("tiktok") }
        func testWebWithSeparateTitle() throws { try checkShare("web") }
        func testCombinedRepresentations() throws { try checkShare("combined") }
        func testFileURLAndCaption() throws { try checkShare("file-url") }
        func testAlternateFileAfterFailedDelivery() throws { try checkShare("alternate") }
        func testInvalidMovieKeepsLink() throws { try checkShare("invalid") }
        func testBrokenMovieKeepsLink() throws { try checkShare("broken") }
        func testReelURLAlone() throws { try checkShare("url") }
        func testLink() throws { try checkShare("link") }
        func testMovie() throws { try checkShare("video") }
        func testMovieWithLink() throws { try checkShare("both") }
        #if PAPER_PHOTOS_TEST
            func testAttachVideoToURL() throws { try checkShare("photos") }
        #endif
        private func checkShare(_ kind: String) throws {
            let movie = !["link", "url", "broken", "invalid", "xpost", "web", "excerpt"].contains(kind)
            let site = ["excerpt": "Text", "xpost": "X", "tiktok": "TikTok", "web": "example.org"][kind] ?? "Instagram"
            let original = [
                "xpost": "https://x.com/studio/status/12345",
                "tiktok": "https://vm.tiktok.com/ZDemo/",
                "web": "https://example.org/research?page=2#methods",
            ][kind] ?? "https://www.instagram.com/reel/DEMO/"
            let receiver = XCUIApplication()
            receiver.launch()
            XCTAssertTrue(receiver.buttons["New idea"].waitForExistence(timeout: 8))
            receiver.terminate()
            let host = XCUIApplication(bundleIdentifier: "local.paper.TestHost")
            host.launchArguments = [kind]
            host.launch()
            let target = host.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "Someplace")
            ).firstMatch
            guard target.waitForExistence(timeout: 6) else {
                print(host.debugDescription)
                XCTFail("Missing Someplace")
                return
            }
            // The activity row shifts when the system finishes sizing a file preview.
            var last = CGRect.zero
            for _ in 0..<12 {
                let frame = target.frame
                if !frame.isEmpty, frame == last, target.isHittable { break }
                last = frame
                usleep(250_000)
            }
            let menu = XCTAttachment(screenshot: host.screenshot())
            menu.name = "Menu-" + kind
            menu.lifetime = .keepAlways
            add(menu)
            target.tap()
            let button = host.buttons[movie ? "Save video" : (kind == "excerpt" ? "Save text" : "Save link")]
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
            if kind == "excerpt" {
                XCTAssertFalse(host.buttons["Save link"].exists)
                XCTAssertFalse(host.buttons["Save video"].exists)
            } else if !movie {
                XCTAssertTrue(host.buttons["Add video from Photos"].exists)
                XCTAssertFalse(host.buttons["Save video"].exists)
                let message = ["broken", "invalid"].contains(kind) ? "The video couldn’t be saved" : "\(site) · Opens online"
                XCTAssertTrue(host.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", message)).firstMatch.exists)
            }
            let shot = XCTAttachment(screenshot: host.screenshot())
            shot.name = "Extension-" + kind
            shot.lifetime = .keepAlways
            add(shot)
            let unique = (movie ? "Sample movie " : "Camera angle ") + kind + " " + String(UUID().uuidString.prefix(5))
            let title = host.textFields.firstMatch
            title.tap()
            title.typeText(unique)
            button.tap()
            XCTAssertTrue(button.waitForNonExistence(timeout: 5))
            let app = XCUIApplication()
            app.launch()
            if ["xpost", "tiktok", "web", "excerpt"].contains(kind) {
                app.buttons["Research"].tap()
                XCTAssertTrue(app.buttons["Add voice note to " + unique].waitForExistence(timeout: 4))
            } else if movie { app.buttons["Videos"].tap() }
            let row = app.buttons.matching(NSPredicate(
                format: "label CONTAINS %@ AND NOT (label BEGINSWITH %@)", unique, "Add voice note to ")
            ).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 6))
            if kind != "video" { XCTAssertTrue(row.label.contains(site), row.label) }
            row.tap()
            if kind == "excerpt" {
                XCTAssertTrue(app.buttons["Voice note"].waitForExistence(timeout: 4))
                XCTAssertFalse(app.buttons["Play saved video"].exists)
                return
            }
            XCTAssertTrue(app.textFields["Paste a post or web link"].waitForExistence(timeout: 5))
            if kind != "video" {
                XCTAssertEqual(
                    app.textFields["Paste a post or web link"].value as? String,
                    original)
                XCTAssertTrue(app.buttons["Open " + site + " link"].exists || app.links["Open " + site + " link"].exists)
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
                XCTAssertFalse(app.buttons["Play saved video"].exists)
            }
        }
    }
#endif

#if OFFLINE_SPEECH_TEST
final class OfflineNoteTests: XCTestCase {
    func testResearchFilterAndVoiceAction() {
        let app = XCUIApplication()
        app.launch()
        guard app.buttons["Research"].waitForExistence(timeout: 6) else { return XCTFail("Missing Research") }
        app.buttons["Research"].tap()
        let x = app.buttons["Add voice note to A line worth keeping"]
        let tiktok = app.buttons["Add voice note to A quiet moment"]
        XCTAssertTrue(x.waitForExistence(timeout: 5))
        XCTAssertTrue(tiktok.exists)
        let card = XCTAttachment(screenshot: app.screenshot())
        card.name = "Research"
        card.lifetime = .keepAlways
        add(card)
        let menu = app.buttons["Filter by source"]
        guard menu.exists else { print(app.debugDescription); return XCTFail("Missing source menu") }
        menu.tap()
        guard app.buttons["X"].waitForExistence(timeout: 5) else {
            print(app.debugDescription)
            return XCTFail("Missing X source")
        }
        app.buttons["X"].tap()
        XCTAssertTrue(tiktok.waitForNonExistence(timeout: 5))
        XCTAssertTrue(x.exists)
        #if RESEARCH_DENIED_MIC && targetEnvironment(simulator)
            x.tap()
            guard app.staticTexts["Enable Microphone in Settings to record."].waitForExistence(timeout: 8) else {
                print(app.staticTexts.allElementsBoundByIndex.map { $0.label }.suffix(14))
                return XCTFail("The selected post did not request voice recording")
            }
            XCTAssertEqual(app.textFields["Paste a post or web link"].value as? String, "https://x.com/studio/status/12345")
            app.buttons["Notebook"].tap()
            XCTAssertTrue(x.waitForExistence(timeout: 5))
            XCTAssertFalse(tiktok.exists)
        #endif
        app.terminate()
    }

    func testSilenceAndCancellation() {
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "A quiet moment")).firstMatch
        guard sample.waitForExistence(timeout: 8) else { return XCTFail("Missing test recordings") }
        sample.tap()
        let retries = app.buttons.matching(identifier: "Transcribe")
        guard retries.element(boundBy: 1).waitForExistence(timeout: 6) else { return XCTFail("Missing clips") }
        retries.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "No clear speech"))
            .firstMatch.waitForExistence(timeout: 8))
        retries.element(boundBy: 1).tap()
        let stop = app.buttons["Cancel"]
        guard stop.waitForExistence(timeout: 8) else { return XCTFail("No way to cancel") }
        stop.tap()
        XCTAssertTrue(app.staticTexts["Recording saved. Tap Transcribe to try again."].waitForExistence(timeout: 15))
        app.buttons["Notebook"].tap()
        XCTAssertTrue(app.buttons["New idea"].waitForExistence(timeout: 5))
        app.terminate()
    }

    func testTranscribeAndRetry() {
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "A line worth keeping")).firstMatch
        guard sample.waitForExistence(timeout: 8) else { return XCTFail("Missing test recording") }
        sample.tap()
        let start = app.buttons["Transcribe"].firstMatch
        guard start.waitForExistence(timeout: 6) else { return XCTFail("Missing retry button") }
        start.tap()
        let done = app.staticTexts["Transcript added. Recording saved."]
        guard done.waitForExistence(timeout: 45) else {
            print(app.staticTexts.allElementsBoundByIndex.map { $0.label }.suffix(10))
            return XCTFail("No offline transcript")
        }
        let view = XCTAttachment(screenshot: app.screenshot())
        view.name = "Offline note"
        view.lifetime = .keepAlways
        add(view)
        start.tap()
        XCTAssertTrue(app.staticTexts["This transcript is already in your notes."].waitForExistence(timeout: 45))
        app.buttons["Notebook"].tap()
        XCTAssertTrue(app.buttons["New idea"].waitForExistence(timeout: 5))
        app.terminate()
    }
}
#endif

final class MacTransferUITests: XCTestCase {
    func testPairAndSendEntryPoints() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 6))
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Pair Mac"].waitForExistence(timeout: 5))
        app.buttons["Pair Mac"].tap()
        XCTAssertTrue(app.buttons["Scan code"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Choose a QR image"].exists)
        app.navigationBars.buttons["Done"].firstMatch.tap()
        app.buttons["New idea"].tap()
        let transfer = app.buttons["Share or transfer idea"]
        XCTAssertTrue(transfer.waitForExistence(timeout: 5))
        transfer.tap()
        let local = app.buttons["Send to Mac"]
        XCTAssertTrue(local.waitForExistence(timeout: 5))
        local.tap()
        XCTAssertTrue(app.buttons["Scan code"].waitForExistence(timeout: 5))
        let pic = XCTAttachment(screenshot: app.screenshot())
        pic.name = "Send to Mac"
        pic.lifetime = .keepAlways
        add(pic)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["Choose a QR image"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Send to Mac"].exists)
        app.terminate()
    }
}
