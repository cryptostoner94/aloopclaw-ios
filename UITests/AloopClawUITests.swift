import XCTest

final class AloopClawUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitest-fresh"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - Helpers

    private func waitForTabBar(timeout: TimeInterval = 90) {
        let chatTab = app.tabBars.buttons["Chat"]
        XCTAssertTrue(chatTab.waitForExistence(timeout: timeout), "Main tab bar never appeared. The app stayed on auth or hit a network error.")
    }

    private func signInIfConfigured() -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["ALOOP_TEST_EMAIL"], !email.isEmpty,
              let password = env["ALOOP_TEST_PASSWORD"], !password.isEmpty else { return false }
        if app.tabBars.buttons["Chat"].exists { return true }

        let emailField = app.textFields["Email"]
        guard emailField.waitForExistence(timeout: 60) else { return false }
        emailField.tap()
        emailField.typeText(email)

        let passwordField = app.secureTextFields["Password"]
        guard passwordField.waitForExistence(timeout: 10) else { return false }
        passwordField.tap()
        passwordField.typeText(password)

        let submit = app.buttons["signInSubmit"]
        guard submit.waitForExistence(timeout: 10), submit.isEnabled else { return false }
        submit.tap()
        waitForTabBar()
        return true
    }

    private func signUpIfNeeded() {
        if app.tabBars.buttons["Chat"].exists { return }
        if signInIfConfigured() { return }

        let signUpEntry = app.buttons["Create an account"]
        XCTAssertTrue(signUpEntry.waitForExistence(timeout: 60), "Sign-in screen never appeared.")
        signUpEntry.tap()

        let suffix = Int(Date().timeIntervalSince1970)
        let nameField = app.textFields["Name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 20), "Sign-up name field missing.")
        nameField.tap()
        nameField.typeText("QA Runner")

        let emailField = app.textFields["Work email"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 10), "Sign-up email field missing.")
        emailField.tap()
        emailField.typeText("qa-ios-\(suffix)@aloopclaw.test")

        let passwordField = app.secureTextFields["Password (10+ characters)"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 10), "Sign-up password field missing.")
        passwordField.tap()
        passwordField.typeText("AloopClaw-QA-\(suffix)")

        let confirmField = app.secureTextFields["Confirm password"]
        XCTAssertTrue(confirmField.waitForExistence(timeout: 10), "Sign-up confirm field missing.")
        confirmField.tap()
        confirmField.typeText("AloopClaw-QA-\(suffix)")

        app.swipeUp()

        let submit = app.buttons["signUpSubmit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "Create account button missing.")
        XCTAssertTrue(submit.isEnabled, "Create account button is disabled. Validation did not pass.")
        submit.tap()

        waitForTabBar()
    }

    private func openTab(_ name: String) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.exists, "\(name) tab is missing.")
        tab.tap()
    }

    private func text(containing needle: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", needle))
            .firstMatch
    }

    // MARK: - Tests

    func testSignUpFiveTabsAndLiveChat() throws {
        signUpIfNeeded()

        for tab in ["Home", "Chat", "Teammates", "Inbox", "Usage"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "\(tab) tab missing from the five-tab bar.")
        }

        openTab("Chat")
        let composer = app.textFields["chatComposer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 20), "Chat composer did not appear.")
        composer.tap()
        composer.typeText("In one sentence, what can AloopClaw teammates do?")

        let send = app.buttons["Send message"]
        XCTAssertTrue(send.waitForExistence(timeout: 10), "Send button missing.")
        send.tap()

        let reply = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Assistant said:"))
            .firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 120), "No assistant reply arrived from /api/chat.")

        let failedReply = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "didn't go through"))
            .firstMatch
        XCTAssertFalse(failedReply.exists, "Chat reported a delivery failure.")

        openTab("Home")
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 20), "Home did not render.")
        XCTAssertFalse(text(containing: "Home couldn't load").exists, "Home surfaced a load error.")

        openTab("Usage")
        XCTAssertTrue(text(containing: "REMAINING").waitForExistence(timeout: 30), "Usage summary did not load.")
        XCTAssertFalse(text(containing: "Usage couldn't load").exists, "Usage surfaced a load error.")

        openTab("Inbox")
        XCTAssertTrue(
            text(containing: "Nothing needs you").waitForExistence(timeout: 30)
                || text(containing: "Waiting on you").waitForExistence(timeout: 5)
                || text(containing: "No activity yet").waitForExistence(timeout: 5),
            "Inbox did not render a real state."
        )

        openTab("Teammates")
        XCTAssertTrue(
            text(containing: "Build your first teammate").waitForExistence(timeout: 30)
                || app.navigationBars["Teammates"].exists,
            "Teammates did not render."
        )
    }

    func testCreateTeammateAndRunTaskToCompletion() throws {
        signUpIfNeeded()

        openTab("Teammates")
        let createButton = app.buttons["Create teammate"].firstMatch
        if createButton.waitForExistence(timeout: 20) {
            createButton.tap()
        } else {
            let alt = app.buttons["New teammate"].firstMatch
            XCTAssertTrue(alt.waitForExistence(timeout: 10), "No way to create a teammate.")
            alt.tap()
        }

        let nameField = app.textFields["e.g. Inbox Triage"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 20), "Teammate name field missing.")
        nameField.tap()
        let mateName = "QA Runner \(Int(Date().timeIntervalSince1970) % 10000)"
        nameField.typeText(mateName)

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "Instructions editor missing.")
        editor.tap()
        editor.typeText("Summarize a short status update in one sentence. Keep it under 40 words.")

        app.swipeUp()
        let submit = app.buttons["createTeammateSubmit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "Create teammate submit missing.")
        XCTAssertTrue(submit.isEnabled, "Create teammate submit is disabled — validation failed.")
        submit.tap()

        XCTAssertTrue(text(containing: mateName).waitForExistence(timeout: 60), "Created teammate never appeared in the list.")

        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", mateName)).firstMatch
        XCTAssertTrue(card.exists, "Teammate card is not tappable.")
        card.tap()

        let runButton = app.buttons["Run a task"].firstMatch
        XCTAssertTrue(runButton.waitForExistence(timeout: 20), "Run a task action missing.")
        runButton.tap()

        let title = app.textFields["What should ship?"]
        XCTAssertTrue(title.waitForExistence(timeout: 20), "Task title field missing.")
        title.tap()
        let runTitle = "QA smoke \(Int(Date().timeIntervalSince1970) % 100000)"
        title.typeText(runTitle)

        let instructions = app.textViews.firstMatch
        if instructions.exists {
            instructions.tap()
            instructions.typeText("Reply with one sentence explaining what AloopClaw does.")
        }

        app.swipeUp()
        let runSubmit = app.buttons["runTaskSubmit"]
        XCTAssertTrue(runSubmit.waitForExistence(timeout: 10), "Run task submit missing.")
        XCTAssertTrue(runSubmit.isEnabled, "Run task submit is disabled.")
        runSubmit.tap()

        // The run detail sheet opens after creation and polls the live backend.
        let timeline = text(containing: "Timeline")
        XCTAssertTrue(timeline.waitForExistence(timeout: 90), "Run detail never opened after creating the task.")

        let output = app.staticTexts["Output"]
        XCTAssertTrue(output.waitForExistence(timeout: 180), "Run did not reach COMPLETED with an artifact in 3 minutes.")

        let approvalPill = text(containing: "Needs approval")
        XCTAssertFalse(approvalPill.exists, "Run was unexpectedly gated on approval despite Run immediately being on.")
    }

    func testInboxDecideHasNoExpiredApproval() throws {
        signUpIfNeeded()

        openTab("Inbox")

        let nothing = text(containing: "Nothing needs you")
        let waiting = text(containing: "Waiting on you")
        let activity = text(containing: "No activity yet")
        XCTAssertTrue(
            nothing.waitForExistence(timeout: 60) || waiting.waitForExistence(timeout: 10) || activity.waitForExistence(timeout: 10),
            "Inbox never rendered a real state."
        )

        if waiting.exists {
            let approve = app.buttons["Approve"].firstMatch
            if approve.waitForExistence(timeout: 20) {
                approve.tap()
                XCTAssertFalse(
                    text(containing: "expired").waitForExistence(timeout: 10),
                    "An expired approval was presented as actionable (QA.tech 409 failure)."
                )
                XCTAssertFalse(
                    text(containing: "409").waitForExistence(timeout: 5),
                    "Inbox surfaced a 409 conflict error when deciding a run."
                )
            }
        }
    }
}
