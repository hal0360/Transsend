//
//  TranssendUITests.swift
//  TranssendUITests
//
//  Created on 9/10/25.
//

import XCTest

final class TranssendUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Launch with settings forced via UserDefaults launch arguments, then open
    /// Settings. Settings is reachable from the login screen, so no credentials
    /// are needed. Driving state through defaults rather than tapping toggles
    /// keeps the tests deterministic regardless of what the simulator kept from
    /// a previous run.
    private func openSettings(defaults: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        for (key, value) in defaults {
            app.launchArguments += ["-\(key)", value]
        }
        app.launch()

        // The notification permission prompt is a system alert and steals the
        // first tap while it's up.
        let allow = app.springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }

        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15), "Settings link not found on the login screen")
        settings.tap()

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Settings screen did not open")
        return app
    }

    /// A Form renders lazily, so anything below the fold is absent from the
    /// accessibility tree until it is scrolled into view.
    @discardableResult
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 8) -> Bool {
        for _ in 0..<swipes {
            if element.exists { return true }
            app.swipeUp()
        }
        return element.exists
    }

    /// Diagnostic: surfaces what Settings exposes, via a failure so the text is
    /// retrievable from the xcresult. Delete once the queries are settled.
    func testZZDiagnosticSettingsElements() throws {
        let app = openSettings(defaults: ["AutomaticSync": "YES", "SyncInterval": "60"])
        func labels(_ q: XCUIElementQuery, _ tag: String) -> String {
            let l = q.allElementsBoundByIndex.prefix(25).map { "\($0.label)=\(($0.value as? String) ?? "-")" }
            return "\(tag)[\(l.joined(separator: " ; "))]"
        }
        XCTFail(labels(app.switches, "SW") + " " + labels(app.buttons, "BTN")
                + " " + labels(app.otherElements, "OTH"))
    }

    /// The Sync Interval picker had Int tags against a Double selection. A
    /// Picker matches tags by type as well as value, so nothing matched and the
    /// control rendered with no current value.
    ///
    /// Stored interval is forced to 60, so the picker must read "1 hour".
    func testSyncIntervalPickerShowsStoredValue() throws {
        let app = openSettings(defaults: ["AutomaticSync": "YES", "SyncInterval": "60"])

        let picker = app.buttons["Sync Interval"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10),
                      "Sync Interval picker not found — is Automatic Syncing on?")

        let shown = [(picker.value as? String) ?? "", picker.label].joined(separator: " ")
        XCTAssertTrue(shown.contains("1 hour"),
                      "Picker does not show its stored selection. Expected \"1 hour\", got \"\(shown)\"")
    }

    /// Changing the picker must write back to the stored setting.
    func testSyncIntervalPickerUpdatesSelection() throws {
        let app = openSettings(defaults: ["AutomaticSync": "YES", "SyncInterval": "60"])

        let picker = app.buttons["Sync Interval"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "Sync Interval picker not found")
        picker.tap()

        let option = app.buttons["4 hours"]
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Picker menu did not open")
        option.tap()

        let shown = [(picker.value as? String) ?? "", picker.label].joined(separator: " ")
        XCTAssertTrue(shown.contains("4 hours"),
                      "Picker did not adopt the new selection, got \"\(shown)\"")
    }

    /// The reset warning must say it signs you out, and must be cancellable.
    func testResetLocalDataWarnsAndCanBeCancelled() throws {
        let app = openSettings()

        let reset = app.buttons["Reset Local Data"]
        XCTAssertTrue(scrollTo(reset, in: app), "Reset Local Data button not found after scrolling")
        reset.tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Reset confirmation did not appear")

        let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        XCTAssertTrue(text.lowercased().contains("signed out"),
                      "Reset warning does not mention being signed out: \(text)")
        XCTAssertTrue(alert.buttons["Cancel"].exists, "Reset confirmation has no Cancel")
        XCTAssertTrue(alert.buttons["Reset"].exists, "Reset confirmation has no Reset")

        alert.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5),
                      "Cancelling the reset left the Settings screen")
    }

    /// The toolbar menu must not offer a bare "Reset".
    ///
    /// It used to sit beside Device Key and About and silently restored every
    /// app setting — including the hostname and port, which could point the app
    /// at a different server with no visible sign. Next to the destructive
    /// "Reset Local Data" on the same screen it read as the sign-out reset, so
    /// it was removed rather than renamed.
    func testToolbarMenuHasNoBareReset() throws {
        let app = openSettings()

        let menu = app.navigationBars["Settings"].buttons.firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "Settings toolbar menu button not found")
        menu.tap()

        // Assert the menu actually opened before asserting on an absence, or
        // this passes for the wrong reason.
        XCTAssertTrue(app.buttons["About"].waitForExistence(timeout: 5),
                      "Toolbar menu did not open — About not present")
        XCTAssertTrue(app.buttons["Device Key"].exists, "Toolbar menu is missing Device Key")

        XCTAssertFalse(app.buttons["Reset"].exists,
                       "Toolbar menu still offers a bare \"Reset\"")
    }
}

private extension XCUIApplication {
    var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }
}
