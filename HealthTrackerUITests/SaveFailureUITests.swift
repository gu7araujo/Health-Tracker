//
//  SaveFailureUITests.swift
//  HealthTrackerUITests
//

import XCTest

/// Launches on a store the app can't write (`-uiTestingUnwritableStore`), so every save fails (#256).
final class SaveFailureUITests: HealthTrackerUITestCase {
    override func launchApp() {
        launch(language: "en", locale: "en_GB")
    }

    func testFailedSaveTellsTheUserInEnglishAndPortuguese() {
        XCTContext.runActivity(named: "English") { _ in
            logMoodAndAssertAlert(titled: EnglishLabel.saveFailedTitle)
        }

        XCTContext.runActivity(named: "Portuguese") { _ in
            app.terminate()
            launch(language: "pt-BR", locale: "pt_BR")
            logMoodAndAssertAlert(titled: "Alteração não salva")
        }
    }

    private func launch(language: String, locale: String) {
        app = XCUIApplication()
        app.launchArguments += [
            "-uiTesting", "-uiTestingUnwritableStore", "-AppleLanguages", "(\(language))", "-AppleLocale", locale
        ]
        launchRetryingOnce { app.launch() }
    }

    private func logMoodAndAssertAlert(titled title: String) {
        let good = app.buttons[AccessibilityID.moodButtonGood]
        scrollTo(good)
        assertExists(good).tap()

        let alert = assertExists(app.alerts[title])
        alert.buttons.firstMatch.tap()
        assertNotExists(alert)
    }
}
