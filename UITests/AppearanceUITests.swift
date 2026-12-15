import XCTest

@MainActor
final class AppearanceUITests: XCTestCase {
    private func capture(_ theme: String, landscape: Bool, player: Bool) {
        continueAfterFailure = false
        executionTimeAllowance = 300
        let app = XCUIApplication()
        let orientation = landscape ? "landscape" : "portrait"
        app.launchArguments = ["--ui-" + theme]
        if player { app.launchArguments.append("--ui-long-cues") }
        app.launch()
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        func save(_ name: String, _ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 12))
            let rect = app.windows.firstMatch.frame
            XCTAssertEqual(rect.width > rect.height, landscape)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = ["Screen", theme, orientation, name].joined(separator: "-")
            shot.lifetime = .keepAlways
            add(shot)
        }

        if player {
            save("song", app.buttons["karaoke.open"])
            let cue = app.staticTexts["Текущая строка. Test cue A"]
            XCTAssertTrue(cue.waitForExistence(timeout: 10))
            XCTAssertTrue(app.windows.firstMatch.frame.contains(cue.frame))
            app.buttons["karaoke.open"].tap()
            save("karaoke", app.staticTexts["karaoke.current"])
            XCTAssertFalse(app.staticTexts["karaoke.metrics"].exists)
            app.buttons["Закрыть караоке"].tap()
            let output = app.buttons["Текст на внешнем экране"]
            if !output.isHittable { app.swipeUp() }
            output.tap()
            let start = app.buttons["Начать показ"]
            save("display", start)
            XCTAssertTrue(start.isEnabled)
            XCTAssertFalse(app.switches["Парковка"].exists)
        } else {
            save("connect", app.staticTexts["Подключите Яндекс Музыку"])
            app.buttons["Настройки"].tap()
            save("settings", app.secureTextFields.firstMatch)
            app.buttons["Готово"].tap()
            app.buttons["Вручную"].tap()
            save("manual", app.buttons["Найти текст"])
            app.buttons["Найти текст"].tap()
            save("search", app.navigationBars["Поиск песни"])
            app.buttons["Закрыть"].tap()
            let upload = app.buttons["Загрузить текст"]
            if !upload.isHittable { app.swipeUp() }
            upload.tap()
            save("import", app.textViews.firstMatch)
            app.buttons["Отмена"].tap()
            app.buttons["Демо"].tap()
            save("demo", app.staticTexts["Синий фонарь"])
        }
    }

    func testLightPortraitLibrary() {
        capture("light", landscape: false, player: false)
    }

    func testLightPortraitPlayer() {
        capture("light", landscape: false, player: true)
    }

    func testLightLandscapeLibrary() {
        capture("light", landscape: true, player: false)
    }

    func testLightLandscapePlayer() {
        capture("light", landscape: true, player: true)
    }

    func testDarkPortraitLibrary() {
        capture("dark", landscape: false, player: false)
    }

    func testDarkPortraitPlayer() {
        capture("dark", landscape: false, player: true)
    }

    func testDarkLandscapeLibrary() {
        capture("dark", landscape: true, player: false)
    }

    func testDarkLandscapePlayer() {
        capture("dark", landscape: true, player: true)
    }
}
