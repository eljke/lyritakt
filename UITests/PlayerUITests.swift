import XCTest

final class PlayerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOfflineQueuePrefillsSearchWithoutSubmitting() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-offline-queue"]
        app.launch()
        let queue = app.buttons["Песня из очереди"]
        XCTAssertTrue(queue.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Выбрать iPhone"].exists)
        queue.tap()
        let link = app.textFields.firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertEqual(link.value as? String, "https://music.yandex.ru/track/11")
        XCTAssertTrue(app.buttons["search.submit"].isEnabled)
        app.buttons["Закрыть"].tap()
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
    }

    func testMatchLineStartsTimerAtChosenLyric() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-long-cues"]
        app.launch()
        let match = app.buttons["Синхронизировать по строке"]
        XCTAssertTrue(match.waitForExistence(timeout: 8))
        match.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("cue C")
        XCTAssertTrue(app.buttons["cue.4000"].waitForNonExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Line search"
        attachment.lifetime = .keepAlways
        add(attachment)
        let cue = app.buttons["cue.60000"]
        XCTAssertTrue(cue.waitForExistence(timeout: 5))
        cue.tap()
        XCTAssertTrue(app.staticTexts["Текущая строка. Test cue C"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Пауза"].exists)
    }

    func testShortcutOpensCleanLinkWithoutConsentToSearch() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-shared-song"]
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "https://music.yandex.ru/track/42")
        XCTAssertTrue(app.buttons["search.submit"].isEnabled)
        app.buttons["Закрыть"].tap()
        XCTAssertTrue(app.buttons["Настройки"].waitForExistence(timeout: 5))
    }

    func testManualPreviewWithoutAccount() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-manual"]
        app.launch()
        let preview = app.buttons["Загрузить текст"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("[00:00]First line[ ]")
        app.buttons["Показать"].tap()
        XCTAssertTrue(app.staticTexts["Текущая строка. First line[ ]"].waitForExistence(timeout: 5))
        app.buttons["Демо"].tap()
        XCTAssertTrue(app.staticTexts["Синий фонарь"].waitForExistence(timeout: 5))
        app.buttons["Вручную"].tap()
        XCTAssertTrue(app.staticTexts["Текущая строка. First line[ ]"].waitForExistence(timeout: 5))
    }

    func testSearchAndDiagnosticsNeedNoAccount() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-manual"]
        app.launch()
        let search = app.buttons["Найти текст"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        XCTAssertTrue(app.navigationBars["Поиск песни"].waitForExistence(timeout: 10))
        let lookup = app.buttons["search.submit"]
        XCTAssertTrue(lookup.waitForExistence(timeout: 5))
        XCTAssertEqual(lookup.label, "Найти текст")
        XCTAssertFalse(lookup.isEnabled)
        app.buttons["Закрыть"].tap()
        app.buttons["Настройки"].tap()
        XCTAssertTrue(app.buttons["Диагностика"].waitForExistence(timeout: 5))
        app.buttons["Диагностика"].tap()
        XCTAssertTrue(app.staticTexts["Ynison"].waitForExistence(timeout: 5))
    }

    func testDemoLaunchesAndRespondsToPause() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-demo"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Синий фонарь"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Пример песни"].exists)
        let pause = app.buttons["Пауза"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        let resume = app.buttons["Продолжить"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        // Reset the paused position so simulator startup time cannot consume the remaining cue
        app.sliders["Позиция таймера"].adjust(toNormalizedSliderPosition: 0.01)
        XCTAssertTrue(resume.exists)
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Демо на iPhone"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testActivityWaitsForPlayback() {
        let app = XCUIApplication()
        app.launchArguments += ["--activity-inspector"]
        app.launch()
        let playback = app.staticTexts["lab.activity.playback"]
        XCTAssertTrue(playback.waitForExistence(timeout: 10))
        XCTAssertEqual(playback.label, "none")
        app.buttons["lab.activity.toggle"].tap()
        let appeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "none"), object: playback)
        appeared.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [appeared], timeout: 3), .completed)
    }

    func testLabPublishesRealActivityContent() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-long-cues"]
        app.launchArguments += ["--activity-inspector"]
        app.launch()
        let toggle = app.buttons["lab.activity.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Продолжить"].waitForExistence(timeout: 5))

        let slider = app.sliders["Позиция таймера"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.01)
        toggle.tap()

        let current = app.staticTexts["lab.activity.current"]
        let playback = app.staticTexts["lab.activity.playback"]
        func check(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 10) {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", value), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, "Expected \(value)")
        }
        check(playback, "paused")
        check(current, "Test cue A")
        slider.adjust(toNormalizedSliderPosition: 0.60)
        check(current, "Test cue C")
        slider.adjust(toNormalizedSliderPosition: 0.01)
        check(current, "Test cue A")
        app.buttons["Продолжить"].tap()
        check(playback, "playing")
        check(current, "Test cue B", timeout: 15)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "ActivityKit content inspector on iPhone simulator (not CarPlay)"
        attachment.lifetime = .keepAlways
        add(attachment)

        toggle.tap()
        check(playback, "none")
    }

    func testParkedVideoRendersTimedLyrics() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-long-cues"]
        app.launchArguments += ["--ui-demo"]
        app.launch()
        let link = app.buttons["Текст на внешнем экране"]
        if !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        let start = app.buttons["Начать показ"]
        XCTAssertFalse(app.buttons["Собрать видео"].exists)
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isEnabled)
        XCTAssertFalse(app.switches["video.parked"].exists)
        XCTAssertFalse(app.switches["Парковка"].exists)
        XCTAssertFalse(app.staticTexts["Автомобиль в P, стояночный тормоз включён"].exists)
        start.tap()
        XCTAssertTrue(app.staticTexts["video.ready"].waitForExistence(timeout: 45))
        let first = app.staticTexts["video.cue"]
        XCTAssertEqual(first.label, "Test cue A")
        app.buttons["Запустить таймер"].tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Test cue B"), object: first)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 15), .completed)
        app.buttons["Приостановить таймер"].tap()
        XCTAssertTrue(app.buttons["Запустить таймер"].waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Timed H264 preview on iPhone simulator"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["Синхронизировать по строке"].tap()
        let cue = app.buttons["cue.60000"]
        XCTAssertTrue(cue.waitForExistence(timeout: 5))
        cue.tap()
        let matched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Test cue C"), object: first)
        XCTAssertEqual(XCTWaiter.wait(for: [matched], timeout: 10), .completed)
        let stop = app.buttons["Завершить показ"]
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isEnabled)
        XCTAssertFalse(first.exists)
        start.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["video.ready"].waitForExistence(timeout: 45))
    }

    func testVideoProbePreparesLocalMovie() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-demo"]
        app.launch()
        app.buttons["Настройки"].tap()
        app.buttons["Диагностика"].tap()
        let link = app.buttons["Проверка видеовыхода"]
        if !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        XCTAssertTrue(app.staticTexts["probe.video.ready"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["Воспроизвести"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Local video probe (not external playback)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testMotionProbeIsOffByDefault() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-demo"]
        app.launch()
        app.buttons["Настройки"].tap()
        app.buttons["Диагностика"].tap()
        let link = app.descendants(matching: .any)["motion.open"].firstMatch
        if !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        let status = app.staticTexts["motion.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Не запущен")
        XCTAssertFalse(app.switches["motion.remote"].isEnabled)
        XCTAssertTrue(app.buttons["motion.toggle"].isEnabled)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Motion diagnostic is opt-in (no location request)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCityrayReportDoesNotAssumeVideoSupport() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-demo"]
        app.launch()
        app.buttons["Настройки"].tap()
        app.buttons["Диагностика"].tap()
        let link = app.buttons["cityray.open"]
        XCTAssertTrue(app.navigationBars["Диагностика"].waitForExistence(timeout: 10))
        for _ in 0..<3 {
            if link.exists && link.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        let finding = app.staticTexts["cityray.finding"]
        for _ in 0..<5 {
            if finding.exists && finding.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(finding.waitForExistence(timeout: 10))
        XCTAssertEqual(finding.label, "Видеовыход не проверен")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Cityray report without unverified video claims"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testKaraokePreviewPauseSeekAndMetrics() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-long-cues"]
        app.launchArguments += ["--ui-demo"]
        app.launch()
        let open = app.buttons["karaoke.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let playPause = app.buttons["karaoke.playPause"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 10))
        func checkControl(_ title: String) {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", title), object: playPause)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed, "Expected \(title)")
        }
        if playPause.label.contains("Повторить") {
            playPause.tap()
            checkControl("Пауза")
        }
        if playPause.label.contains("Пауза") {
            playPause.tap()
        }
        checkControl("Продолжить")
        let current = app.staticTexts["karaoke.current"]
        let slider = app.sliders["karaoke.seek"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        func check(_ text: String) {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: current)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed, "Expected \(text)")
        }
        slider.adjust(toNormalizedSliderPosition: 0.01)
        check("Test cue A")
        slider.adjust(toNormalizedSliderPosition: 0.60)
        check("Test cue C")
        slider.adjust(toNormalizedSliderPosition: 0.01)
        check("Test cue A")

        playPause.tap()
        checkControl("Пауза")
        check("Test cue B")
        playPause.tap()
        checkControl("Продолжить")

        XCTAssertFalse(app.buttons["Метрики синхронизации"].exists)
        XCTAssertFalse(app.staticTexts["karaoke.metrics"].exists)
        XCTAssertTrue(app.buttons["Оформление караоке"].exists)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Full-screen iPhone karaoke"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["Закрыть караоке"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        app.buttons["Настройки"].tap()
        app.buttons["Диагностика"].tap()
        app.buttons["Синхронизация"].tap()
        XCTAssertTrue(app.staticTexts["karaoke.metrics"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["karaoke.controlDelay"].exists)
        XCTAssertTrue(app.buttons["karaoke.export"].exists)
    }

    func testAutomaticPaletteKeepsTheSameTimedCue() {
        for theme in ["warm", "cool", "neutral"] {
            let app = XCUIApplication()
            app.launchArguments += ["--ui-long-cues", "--palette-" + theme]
            app.launch()
            let open = app.buttons["karaoke.open"]
            XCTAssertTrue(open.waitForExistence(timeout: 10))
            open.tap()
            let current = app.staticTexts["karaoke.current"]
            XCTAssertTrue(current.waitForExistence(timeout: 10))
            XCTAssertEqual(current.label, "Test cue A")
            XCTAssertTrue(app.buttons["Оформление караоке"].exists)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Palette " + theme
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }

    func testYandexModeShowsAccountSetupWithoutStartingPlayback() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Подключите Яндекс Музыку"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Пауза"].exists)
        app.buttons["Подключить"].tap()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 5))
    }
}
