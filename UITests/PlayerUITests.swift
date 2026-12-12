import XCTest

final class PlayerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testManualPreviewWithoutAccount() {
        let app = XCUIApplication()
        app.launch()
        let preview = app.buttons["Свой LRC"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("[00:00]First line[ ]")
        app.buttons["Показать"].tap()
        XCTAssertTrue(app.staticTexts["Текущая строка. First line[ ]"].waitForExistence(timeout: 5))
        app.buttons["Вернуть демо"].tap()
        XCTAssertTrue(app.staticTexts["Синий фонарь"].waitForExistence(timeout: 5))
    }

    func testSearchAndDiagnosticsNeedNoAccount() {
        let app = XCUIApplication()
        app.launch()
        let search = app.buttons["Найти текст"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        let lookup = app.buttons["Найти в LRCLIB"]
        XCTAssertTrue(lookup.waitForExistence(timeout: 5))
        XCTAssertFalse(lookup.isEnabled)
        app.buttons["Закрыть"].tap()
        app.buttons["Настройки"].tap()
        XCTAssertTrue(app.buttons["Диагностика"].waitForExistence(timeout: 5))
        app.buttons["Диагностика"].tap()
        XCTAssertTrue(app.staticTexts["Ynison"].waitForExistence(timeout: 5))
    }

    func testDemoLaunchesAndRespondsToPause() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["Синий фонарь"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Синтетический текст"].exists)
        let pause = app.buttons["Пауза"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        let resume = app.buttons["Продолжить"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Демо на iPhone"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testYandexModeShowsAccountSetupWithoutStartingPlayback() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Яндекс Музыка"].tap()
        XCTAssertTrue(app.staticTexts["Подключите аккаунт"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Пауза"].exists)
        app.buttons["Настроить подключение"].tap()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 5))
    }
}
