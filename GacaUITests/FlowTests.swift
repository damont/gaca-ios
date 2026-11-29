import XCTest

/// End-to-end flows against a throwaway local gaca-api plus tools/fake_hermes.py, seeded by
/// tools/e2e.sh. Skipped unless the runner provides GACA_E2E_BASE (e2e.sh passes it as
/// TEST_RUNNER_GACA_E2E_BASE).
final class FlowTests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let base = env["GACA_E2E_BASE"], let token = env["GACA_E2E_TOKEN"] else {
            throw XCTSkip("No local API — run tools/e2e.sh")
        }
        app = XCUIApplication()
        app.launchEnvironment["GACA_API_BASE"] = base
        app.launchEnvironment["GACA_UITEST_RESET"] = "1"
        app.launchEnvironment["GACA_UITEST_TOKEN"] = token
        app.launch()
        XCTAssertTrue(app.navigationBars["Chat"].waitForExistence(timeout: 15), "should open on the Chat tab, paired")
    }

    /// Any element whose accessibility label contains `text` (SwiftUI often folds a row's
    /// texts into one button label).
    private func element(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testKeyboardCanBePutAwayOnChatHome() {
        let field = app.textFields["composer.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("draft")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "software keyboard is up")
        shot("08-typing-done-in-nav-bar")
        app.buttons["composer.done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done puts the keyboard away")
        app.tabBars.buttons["Alerts"].tap()
        XCTAssertTrue(app.navigationBars["Alerts"].waitForExistence(timeout: 5), "tab bar reachable again")
    }

    func testNewChatStreamsReplyWithActivityAndPageCard() {
        // Pick the second crew member and send from the home composer.
        XCTAssertTrue(app.buttons["Chat with Toolshed"].waitForExistence(timeout: 10))
        app.buttons["Chat with Toolshed"].tap()
        shot("01-chat-home")
        let field = app.textFields["composer.field"]
        field.tap()
        field.typeText("slow please check the disk and make a page")
        app.buttons["composer.send"].tap()

        // Live row while the fake agent runs its tools.
        XCTAssertTrue(app.staticTexts["Using web_search"].waitForExistence(timeout: 10), "live activity row")
        shot("02-thread-live")

        // Finished: the API's activity summary, the prose reply, and the page card.
        let activity = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Used web_search, terminal 2×'")).firstMatch
        XCTAssertTrue(activity.waitForExistence(timeout: 30), "activity chip from the API")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Want me to prep anything'")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Disk usage'")).firstMatch.exists, "page card")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'gaca://'")).firstMatch.exists, "raw link stripped")
        shot("03-thread-done")

        activity.tap()
        XCTAssertTrue(app.staticTexts["web_search"].waitForExistence(timeout: 3))
        shot("04-activity-expanded")

        // The page opens in the viewer and renders.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Disk usage'")).firstMatch.tap()
        XCTAssertTrue(app.webViews.staticTexts["E2E page body"].waitForExistence(timeout: 15), "artifact page rendered")
        shot("05-artifact")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Back home, the chat is in Recent.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'slow please check the disk'")).firstMatch.waitForExistence(timeout: 10))
        shot("06-home-recent")
    }

    func testFailedRunShowsError() {
        let field = app.textFields["composer.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("please fail")
        app.buttons["composer.send"].tap()
        XCTAssertTrue(app.staticTexts["The fake agent was asked to fail."].waitForExistence(timeout: 20))
        shot("07-run-failed")
    }

    func testAlertToChatAndTriage() {
        app.tabBars.buttons["Alerts"].tap()
        let alert = app.staticTexts["Disk usage on gaca-pi is at 92%"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        shot("08-inbox")
        alert.tap()
        XCTAssertTrue(app.staticTexts["Prune old Docker images"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["used"].exists, "data rows from the API")
        shot("09-alert-detail")

        // Take it to chat: lands in the thread with the alert card pinned on top. Nothing is drafted any more:
        // the chat itself carries the alert as context.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat about this'")).firstMatch.tap()
        let field = app.textFields["composer.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'URGENT ALERT'")).firstMatch.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Prune old Docker images, please")
        shot("10-alert-chat")
        app.buttons["composer.send"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Used web_search'")).firstMatch.waitForExistence(timeout: 30))
        shot("11-alert-chat-reply")
    }

    func testSwipeToHandleAlert() {
        app.tabBars.buttons["Alerts"].tap()
        let row = app.staticTexts["Nightly backup finished"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.swipeRight()
        app.buttons["Glad to know"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10))
        app.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Nightly backup finished"].waitForExistence(timeout: 10))
    }

    func testDelegationTodaySkillsAndCrew() {
        // New delegation from Alerts.
        app.tabBars.buttons["Alerts"].tap()
        app.buttons["Start a delegation"].tap()
        let text = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields["What should your crew do?"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Watch flight prices to Lisbon")
        shot("12-delegation")
        app.buttons["Start"].tap()
        // A delegation is an open alert now (there is no Delegated tab): it shows under Needs attention.
        app.buttons["Needs attention"].tap()
        XCTAssertTrue(app.staticTexts["Watch flight prices to Lisbon"].waitForExistence(timeout: 10))

        // Today shows the seeded briefing.
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'A quiet Saturday'")).firstMatch.waitForExistence(timeout: 10))
        shot("13-today")

        // Skills come live from the (fake) Hermes, behind the composer's sparkle button.
        app.tabBars.buttons["Chat"].tap()
        let skillsButton = app.buttons["composer.skills"]
        XCTAssertTrue(skillsButton.waitForExistence(timeout: 10))
        skillsButton.tap()
        XCTAssertTrue(app.staticTexts["disk-report"].waitForExistence(timeout: 10))
        shot("14-skills")
        app.staticTexts["disk-report"].tap()
        let field = app.descendants(matching: .any).matching(identifier: "composer.field").firstMatch
        XCTAssertEqual(field.value as? String, "/disk-report ")
        if app.buttons["composer.done"].exists { app.buttons["composer.done"].tap() }

        // Crew detail via Settings.
        app.buttons["Settings"].firstMatch.tap()
        if !element(containing: "Connected").waitForExistence(timeout: 10) {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "tree-settings"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(element(containing: "Connected").exists)
        shot("15-settings")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Toolshed' AND label CONTAINS 'port'")).firstMatch.tap()
        XCTAssertTrue(element(containing: "SCHEDULED").waitForExistence(timeout: 10))
        app.swipeUp()
        let job = element(containing: "Weekly Docker prune")
        if !job.waitForExistence(timeout: 10) {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "tree-crew-detail"
            tree.lifetime = .keepAlways
            add(tree)
            shot("crew-detail-failure")
        }
        XCTAssertTrue(job.exists)
        shot("16-crew-detail")
    }

    func testArtifactsListAndViewer() {
        app.tabBars.buttons["Artifacts"].tap()
        XCTAssertTrue(app.staticTexts["Disk usage"].waitForExistence(timeout: 10))
        // One list: each row says whose page it is and where it lives.
        XCTAssertTrue(element(containing: "My pages").exists)
        XCTAssertFalse(app.buttons["Shared with me"].exists, "no separate Shared with me chip any more")
        XCTAssertTrue(element(containing: "Yours and shared with you").exists)
        XCTAssertTrue(element(containing: "This server").exists, "location label on a local page")
        shot("17-artifacts")
        app.staticTexts["Disk usage"].tap()
        XCTAssertTrue(app.webViews.staticTexts["E2E page body"].waitForExistence(timeout: 15))
        // The page's data call went through the API bridge and came back.
        XCTAssertTrue(app.webViews.staticTexts["count: 1"].waitForExistence(timeout: 10), "window.app bridge round-trip")
        shot("18-artifact-bridge")
    }

    func testAutomationsTabAndRunNow() {
        // Automations come live from each crew member's (fake) Hermes, every crew member at once.
        app.tabBars.buttons["Automations"].tap()
        let job = element(containing: "Weekly Docker prune")
        XCTAssertTrue(job.waitForExistence(timeout: 10))
        XCTAssertTrue(element(containing: "Paused").exists, "the disabled job reads as paused")
        shot("19-automations")
        job.tap()
        let runNow = app.buttons["Run now"]
        XCTAssertTrue(runNow.waitForExistence(timeout: 10))
        runNow.tap()
        XCTAssertTrue(element(containing: "Requested.").waitForExistence(timeout: 10))
        shot("20-automation-detail")
    }

    // MARK: Reminders (gaca/docs/reminders.md "In the app")

    func testReminderCardInChatWithUndo() {
        let field = app.textFields["composer.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("remind me to call the dentist tomorrow")
        app.buttons["composer.send"].tap()

        let card = element(containing: "Call the dentist")
        XCTAssertTrue(card.waitForExistence(timeout: 30), "the reminder card under the reply")
        XCTAssertTrue(element(containing: "Alert set for Tomorrow").waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "delivered within half an hour").exists)
        shot("21-reminder-card")
        let undo = app.buttons["reminder.undo"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        XCTAssertTrue(element(containing: "Cancelled").waitForExistence(timeout: 10), "Undo cancels it")
        XCTAssertFalse(app.buttons["reminder.undo"].exists, "no Undo once cancelled")
        shot("22-reminder-cancelled")
    }

    func testLaterNoteCard() {
        let field = app.textFields["composer.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("remind me later to look at the gutters")
        app.buttons["composer.send"].tap()
        XCTAssertTrue(element(containing: "Look at the gutters").waitForExistence(timeout: 30))
        XCTAssertTrue(element(containing: "Saved for later").exists)
        shot("23-note-card")
    }

    func testFiredReminderAlertHasAClock() {
        app.tabBars.buttons["Alerts"].tap()
        XCTAssertTrue(app.staticTexts["Renew the car registration"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(containing: "Timed alert").exists, "a clock instead of the severity dot")
        shot("24-timed-alert")
    }

    func testSuggestedReminderActionOffersUndo() {
        app.tabBars.buttons["Alerts"].tap()
        let alert = app.staticTexts["Dentist moved your cleaning to Thursday"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.tap()
        let action = element(containing: "Alert me Thursday 8am")
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        action.tap()
        let undo = app.buttons["alert.reminder.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 30), "the finished action offers Undo")
        shot("25-suggested-reminder-set")
        undo.tap()
        XCTAssertTrue(element(containing: "Alert cancelled").waitForExistence(timeout: 10))
        shot("26-suggested-reminder-undone")
    }

    // MARK: Photos on pages (gaca/docs/artifact-photos.md)

    func testPagePhotoAdd() {
        app.tabBars.buttons["Artifacts"].tap()
        XCTAssertTrue(app.staticTexts["Meal photos"].waitForExistence(timeout: 10))
        app.staticTexts["Meal photos"].tap()
        let add = app.webViews.buttons["Add photos"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))

        // Cancel answers the page with no photos.
        add.tap()
        let choose = app.buttons["Choose Photos"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "the app's own dialog")
        shot("27-page-photo-dialog")
        // iOS 26 shows the dialog as a popover with no Cancel: tapping outside it cancels.
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        }
        XCTAssertTrue(app.webViews.staticTexts["added: 0"].waitForExistence(timeout: 10))

        // Choose one from the simulator's library: it is shrunk, uploaded, and the page gets its id.
        add.tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15), "the photo library")
        photo.tap()
        let done = app.buttons["Add"].exists ? app.buttons["Add"] : app.buttons["Done"]
        if done.waitForExistence(timeout: 3) { done.tap() }
        XCTAssertTrue(app.webViews.staticTexts["added: 1"].waitForExistence(timeout: 20), "uploaded and answered")
        shot("28-page-photo-added")
    }
}
