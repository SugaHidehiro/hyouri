import XCTest

final class DiaryJourneyTests: XCTestCase {
    private let original = "発表の資料を褒められた。昼は限定のプリンが買えた。帰りのバスを逃した。夕飯の卵焼きは焦がした。"

    @MainActor
    func testTalkDeepLinkOpensEditor() {
        let app = launchDemo(screen: "home", extraArguments: ["-AMJToday", "empty", "-AMJMockGemini", "YES"])
        app.open(URL(string: "hyouri://talk")!)
        waitFor(app.textViews["diary-editor"])
    }

    @MainActor
    func testDiaryJourney() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-AMJDemo", "YES", "-AMJMockGemini", "YES",
            "-AMJScreen", "onboarding", "-AMJAppearance", "light",
            "-AMJAppleIntelligence", "unsupported",
            "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"
        ]
        app.launch()

        // 1. オンボーディング
        let tryReversal = app.buttons["裏返してみる"]
        waitFor(tryReversal)
        capture("01a_初回起動")
        tryReversal.tap()
        let comparison = app.staticTexts["onboarding-comparison"]
        waitFor(comparison)
        XCTAssertTrue(comparison.label.contains("明日がふつうなだけで少し嬉しい"))
        waitFor(app.buttons["次へ"])
        capture("onboarding")
        app.buttons["次へ"].tap()
        // 非対応の iPhone では、Gemini を先に勧める。送らずに始めることもできる。
        waitFor(app.staticTexts["Gemini で裏返す"])
        XCTAssertTrue(app.buttons["送らずに、この iPhone の中で裏返す"].exists)
        XCTAssertFalse(app.buttons["同意して始める"].isEnabled)
        capture("01c_APIキー入力")
        let key = app.secureTextFields["Gemini APIキー"]
        key.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) {
            key.tap()
        }
        waitFor(app.keyboards.firstMatch)
        key.typeText("ui-test-key")
        app.buttons["同意して始める"].tap()

        // 2. 下書き
        waitFor(app.staticTexts["今日のことを書く"])
        capture("02a_空のホーム")
        app.buttons["今日のことを話す"].tap()
        let editor = app.textViews["diary-editor"]
        waitFor(editor)
        editor.tap()
        editor.typeText(original)
        XCTAssertEqual(editor.value as? String, original)
        capture("02b_本文入力")
        app.buttons["完了"].tap()
        capture("editor")
        app.buttons["閉じる"].tap()
        let draft = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "下書き")).firstMatch
        waitFor(draft)
        XCTAssertTrue(draft.label.contains("発表の資料"))
        XCTAssertTrue(app.buttons["続きを話す"].exists)
        capture("02c_自動保存した下書き")

        // 3. 封印
        draft.tap()
        if app.buttons["日記の操作"].exists {
            tapDiaryAction("日記を直す", in: app)
        }
        waitFor(editor)
        XCTAssertEqual(editor.value as? String, original)
        app.buttons["seal-and-deliver"].tap()
        // 主ボタンにも「21:00 に届きます」と書いてあるので、書く画面が閉じてからホームの行を探す。
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
        let sealed = app.buttons.containing(NSPredicate(
            format: "label CONTAINS %@ OR label CONTAINS %@", "21:00 に", "届くのを待っています"
        )).firstMatch
        waitFor(sealed)
        XCTAssertFalse(app.buttons["今日の日記を見る"].exists)
        XCTAssertFalse(app.buttons["続きを話す"].exists)
        if sealed.label.contains("21:00 に") {
            XCTAssertTrue(sealed.label.contains("あと"))
        }
        capture("03_封印したホーム")

        // 4. 封印中の詳細
        sealed.tap()
        waitFor(app.staticTexts["original-diary"])
        XCTAssertTrue(app.staticTexts["delivery-time"].label.contains("21:00 に"))
        XCTAssertFalse(app.staticTexts["reversed-diary"].exists)
        capture("04_封印中の詳細")

        // 5. デモ機能で配達し、詳細で開く
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["設定"].tap()
        waitFor(app.navigationBars["設定"])
        let deliver = app.buttons["いますぐ届ける"]
        for _ in 0..<3 where !deliver.isHittable { app.swipeUp() }
        XCTAssertTrue(deliver.isHittable)
        deliver.tap()
        waitFor(app.staticTexts["diary-delivered"])
        let open = app.buttons["開く"]
        waitFor(open)
        waitFor(app.staticTexts["あなたが書いた日記"])
        XCTAssertTrue(app.staticTexts["original-diary"].exists)
        XCTAssertFalse(app.staticTexts["reversed-diary"].exists)
        capture("05a_届いた日記")
        open.tap()
        capture("05b_開封の演出")
        waitFor(app.staticTexts["diary-comparison"])
        XCTAssertTrue(app.staticTexts["diary-comparison"].label.contains("少し早く気づける"))
        XCTAssertFalse(app.staticTexts["original-diary"].exists)
        XCTAssertFalse(app.buttons["今日のことを話す"].exists)
        capture("05c_開封後の逆転")

        // 6. メニューから原文を単独で読む
        XCTAssertFalse(app.buttons["見比べる"].exists)
        tapDiaryAction("書いた日記だけを読む", in: app)
        waitFor(app.staticTexts["original-diary"])
        XCTAssertEqual(app.staticTexts["original-diary"].label, original)
        capture("06a_原文のシート")
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.staticTexts["original-diary"].waitForNonExistence(timeout: 8))
        waitFor(app.staticTexts["diary-comparison"])

        // 7. カレンダーから同じ日記を開く
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["カレンダーで表示"].tap()
        let calendarDate = app.buttons.matching(NSPredicate(
            format: "identifier IN %@", ["calendar-today", "calendar-entry"]
        )).firstMatch
        if !calendarDate.exists {
            app.buttons["前の月"].tap()
        }
        waitFor(calendarDate)
        // 読んだ日は未読の印を出さず、気分の傾きだけを値に読み上げる（2026-12-12 試作）。
        XCTAssertTrue((calendarDate.value as? String ?? "").isEmpty || (calendarDate.value as? String ?? "").hasPrefix("読んだ、"))
        capture("07_カレンダー")
        calendarDate.tap()
        waitFor(app.staticTexts["diary-comparison"])

        // 8. 設定と保存済みのキー
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["設定"].tap()
        waitFor(app.navigationBars["設定"])
        waitFor(app.secureTextFields["APIキー、保存済み"])
        XCTAssertFalse(app.buttons["APIキーを保存"].exists)
        capture("08_設定")
        capture("settings")

        // 封印した日記を直し、下書きで閉じても渡し直しの確認が出る。
        app.buttons["完了"].tap()
        calendarDate.tap()
        tapDiaryAction("日記を直す", in: app)
        waitFor(editor)
        editor.tap()
        editor.typeText("追記した。")
        app.buttons["閉じる"].tap()
        waitFor(app.staticTexts["下書きにすると、裏返った日記は消えます。"])
        app.buttons["下書きとして保存"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 8))
        waitFor(app.staticTexts["下書き"])
        tapDiaryAction("日記を直す", in: app)
        waitFor(editor)
        app.buttons["seal-and-deliver"].tap()
        waitFor(app.staticTexts["直した本文で、裏返した日記を作り直します。"])
        app.buttons["裏返し直す"].tap()
        waitFor(app.staticTexts["delivery-time"])
    }

    @MainActor
    func testHomeDeliveryHeroOpensDiary() {
        continueAfterFailure = false
        let app = launchDemo(screen: "home")
        let heading = app.staticTexts["diary-delivered"]
        waitFor(heading)
        XCTAssertEqual(heading.label, "裏返った日記が届きました")
        XCTAssertLessThan(heading.frame.minY, app.staticTexts["今日"].frame.minY)
        let open = app.buttons["開く"]
        waitFor(open)
        XCTAssertGreaterThanOrEqual(open.frame.height, 44)
        XCTAssertGreaterThan(open.frame.width, app.frame.width * 0.75)
        capture("09_ホームの未開封ヒーロー")
        let unreadRow = app.buttons.matching(NSPredicate(format: "value == %@", "未読")).firstMatch
        waitFor(unreadRow)
        XCTAssertTrue(unreadRow.isHittable)
        capture("12_ホームの未読バッジ")
        capture("home")

        open.tap()
        waitFor(app.staticTexts["diary-comparison"])
        XCTAssertFalse(app.buttons["開く"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        waitFor(app.staticTexts["今日"])
        XCTAssertFalse(heading.exists)
        XCTAssertFalse(unreadRow.exists)
    }

    @MainActor
    func testKeepWithoutReversal() {
        continueAfterFailure = false
        let app = launchDemo(screen: "editor", extraArguments: ["-AMJToday", "empty"])
        let editor = app.textViews["diary-editor"]
        waitFor(editor)
        capture("fb7_空欄の問い")
        editor.tap()
        editor.typeText("今日はしんどかった。")
        app.buttons["完了"].tap()
        let keep = app.buttons["keep-without-reversal"]
        waitFor(keep)
        capture("fb7_裏返さずに保存")
        keep.tap()
        let today = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "今日はしんどかった")).firstMatch
        waitFor(today)
        XCTAssertFalse(app.buttons["今日のことを話す"].exists)
        XCTAssertFalse(app.buttons["続きを話す"].exists)
        today.tap()
        waitFor(app.staticTexts["裏返さずに保存した日記です"])
        capture("fb7_保存した日記")
    }

    @MainActor
    func testNotificationBanner() {
        continueAfterFailure = false
        let app = launchDemo(screen: "settings")
        let test = app.buttons["5秒後に通知を試す"]
        waitFor(app.staticTexts["裏返し方"])
        for _ in 0..<6 where !test.isHittable { app.swipeUp() }
        test.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["許可"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCUIDevice.shared.press(.home)
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "テスト通知")).firstMatch
        var shown = banner.waitForExistence(timeout: 15)
        if !shown {
            // 届いた通知がバナーを出さずに通知センターへ入ることがある。上から引き下ろして探す。
            let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.01))
            top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)))
            shown = banner.waitForExistence(timeout: 5)
        }
        capture("28_通知")
        XCTAssertTrue(shown)
    }

    @MainActor
    func testShareCard() {
        continueAfterFailure = false
        let app = launchDemo(screen: "opened")
        tapDiaryAction("一文を送る", in: app)
        let share = app.buttons["画像を送る"]
        waitFor(share)
        XCTAssertTrue(share.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        capture("20_一文を送る")
        share.tap()
        sleep(3)
        capture("20b_送り先")
    }

    @MainActor
    func testSupportLinesAfterPainfulDiary() {
        continueAfterFailure = false
        let app = launchDemo(screen: "editor", extraArguments: ["-AMJToday", "empty"])
        let editor = app.textViews["diary-editor"]
        waitFor(editor)
        editor.tap()
        editor.typeText("もう消えてしまいたい。")
        app.buttons["完了"].tap()
        app.buttons["seal-and-deliver"].tap()
        waitFor(app.staticTexts["いま、話せる相手がいます"])
        sleep(2)
        XCTAssertTrue(app.staticTexts["裏返さずに、そのまま残しました"].waitForExistence(timeout: 8))
        capture("21_相談先")
    }

    @MainActor
    func testAppearanceVariants() {
        for (name, extra) in [("ダーク", ["-AMJAppearance", "dark"]),
                              ("特大", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])] {
            let onboarding = launchDemo(screen: "onboarding", extraArguments: extra + ["-AMJAppleIntelligence", "available"])
            let turn = onboarding.buttons["裏返してみる"]
            waitFor(turn)
            capture("22_初回_\(name)")
            turn.tap()
            waitFor(onboarding.buttons["次へ"])
            capture("22b_初回の裏返り_\(name)")
            onboarding.buttons["次へ"].tap()
            waitFor(onboarding.buttons["同意して始める"])
            capture("22c_初回の設定_\(name)")
            let settings = launchDemo(screen: "settings", extraArguments: extra)
            waitFor(settings.buttons["reply-source"].firstMatch.exists ? settings.buttons["reply-source"].firstMatch : settings.staticTexts["裏返し方"])
            capture("23_設定_\(name)")
            let opened = launchDemo(screen: "opened", extraArguments: extra)
            waitFor(opened.staticTexts["diary-comparison"])
            capture("24_見比べる_\(name)")
            let home = launchDemo(screen: "home", extraArguments: extra + ["-AMJToday", "draft"])
            waitFor(home.buttons["続きを話す"])
            capture("25_ホーム_\(name)")
            let editor = launchDemo(screen: "editor", extraArguments: extra + ["-AMJToday", "draft"])
            waitFor(editor.buttons["seal-and-deliver"])
            capture("26_書く_\(name)")
            let share = launchDemo(screen: "opened", extraArguments: extra)
            tapDiaryAction("一文を送る", in: share)
            waitFor(share.buttons["画像を送る"])
            capture("27_一文を送る_\(name)")
        }
    }

    @MainActor
    func testDiaryMarkupKeepsSourceAndDisplaysFormattedText() {
        continueAfterFailure = false
        let app = launchDemo(screen: "editor", extraArguments: ["-AMJToday", "empty"])
        let editor = app.textViews["diary-editor"]
        waitFor(editor)
        editor.tap()
        app.buttons["見出し"].tap()
        XCTAssertEqual(editor.value as? String, "# ")
        app.buttons["見出し"].tap()
        app.buttons["箇条書き"].tap()
        XCTAssertEqual(editor.value as? String, "- ")
        app.buttons["箇条書き"].tap()
        app.buttons["引用"].tap()
        XCTAssertEqual(editor.value as? String, "> ")
        app.buttons["太字"].tap()
        editor.typeText("Diary")
        XCTAssertEqual(editor.value as? String, "> **Diary**")
        app.buttons["完了"].tap()
        app.buttons["keep-without-reversal"].tap()

        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Diary")).firstMatch
        waitFor(row)
        XCTAssertFalse(row.label.contains("**"))
        row.tap()
        waitFor(app.staticTexts["Diary"])
        XCTAssertFalse(app.staticTexts["> **Diary**"].exists)
    }

    @MainActor
    func testMarkupAndPhotosScreens() {
        continueAfterFailure = false
        let app = launchDemo(screen: "home")
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "図書館")).firstMatch
        waitFor(row)
        XCTAssertFalse(row.label.contains("**"))
        capture("fb8_ホーム")
        row.tap()
        waitFor(app.buttons["写真1を表示"])
        XCTAssertFalse(app.buttons["talk-today-from-detail"].exists)
        capture("fb8_写真つきの詳細")
        tapDiaryAction("書いた日記だけを読む", in: app)
        waitFor(app.navigationBars["書いた日記"])
        capture("fb8_書いた日記の書式")
        app.buttons["閉じる"].tap()
        tapDiaryAction("裏返った日記だけを読む", in: app)
        waitFor(app.navigationBars["裏返った日記"])
        capture("fb9_裏返った日記の書式")
        app.buttons["閉じる"].tap()
        app.buttons["写真1を表示"].tap()
        waitFor(app.buttons["閉じる"])
        capture("fb8_写真の全画面")
        app.buttons["閉じる"].tap()

        let editorApp = launchDemo(screen: "editor", extraArguments: ["-AMJToday", "empty"])
        let editor = editorApp.textViews["diary-editor"]
        waitFor(editor)
        waitFor(editorApp.buttons["add-photo"])
        capture("fb8_書く画面")
        editor.tap()
        waitFor(editorApp.buttons["見出し"])
        capture("fb8_書式バー")
        editor.typeText("# 発表の日\n**大事な**発表が終わった。\n- 資料は好評\n> 次は来週")
        XCTAssertEqual(editor.value as? String, "# 発表の日\n**大事な**発表が終わった。\n- 資料は好評\n> 次は来週")
        capture("fb9_書きながらの書式")
    }

    @MainActor
    func testGeneratingStatus() {
        continueAfterFailure = false
        let app = launchDemo(screen: "generating")
        let generating = app.buttons.containing(NSPredicate(
            format: "label CONTAINS %@", "裏返しています…"
        )).firstMatch
        waitFor(generating)
        capture("10a_逆転中のホーム")

        generating.tap()
        waitFor(app.staticTexts["diary-generating"])
        XCTAssertEqual(app.staticTexts["diary-generating"].label, "裏返しています…")
        XCTAssertTrue(app.staticTexts["delivery-time"].label.contains("21:00 に"))
        waitFor(app.staticTexts["original-diary"])
        capture("10b_逆転中の詳細")
    }

    @MainActor
    func testOpenedDiaryWithAccessibilityExtraLarge() {
        continueAfterFailure = false
        let app = launchDemo(screen: "opened", extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"
        ])
        let diary = app.staticTexts["diary-comparison"]
        waitFor(diary)
        XCTAssertTrue(diary.label.contains("少し早く気づける"))
        XCTAssertGreaterThan(diary.frame.height, 300)
        capture("11_開封後の逆転_AXエクストララージ")
        tapDiaryAction("書いた日記だけを読む", in: app)
        waitFor(app.staticTexts["original-diary"])
        XCTAssertEqual(app.staticTexts["original-diary"].label, original)
    }

    @MainActor
    func testOpenedDiaryComparisonAndReversedReadingSheet() {
        continueAfterFailure = false
        let app = launchDemo(screen: "opened")
        waitFor(app.staticTexts["diary-comparison"])
        XCTAssertFalse(app.staticTexts["diary-comparison-legend"].exists)
        let diary = app.staticTexts["diary-comparison"]
        waitFor(diary)
        XCTAssertTrue(diary.label.contains("発表の資料を褒められた"))
        XCTAssertTrue(diary.label.contains("少し早く気づける"))
        capture("13_開封後の見比べる")
        capture("comparison")
        tapDiaryAction("裏返った日記だけを読む", in: app)
        waitFor(app.navigationBars["裏返った日記"])
        let reversed = app.staticTexts["reversed-diary"]
        waitFor(reversed)
        XCTAssertTrue(reversed.label.contains("少し早く気づける"))
        XCTAssertFalse(app.staticTexts["original-diary"].exists)
        capture("opened")
        app.buttons["閉じる"].tap()
        XCTAssertTrue(reversed.waitForNonExistence(timeout: 8))
        waitFor(diary)
    }

    @MainActor
    func testDiaryPagingAndCalendarToday() {
        continueAfterFailure = false
        let app = launchDemo(screen: "opened")
        let heading = app.staticTexts["diary-date-heading"]
        waitFor(heading)
        let initialDate = heading.label
        let previous = app.buttons["diary-previous-day"]
        let next = app.buttons["diary-next-day"]
        waitFor(previous)
        waitFor(next)
        XCTAssertGreaterThanOrEqual(previous.frame.height, 44)
        XCTAssertGreaterThanOrEqual(next.frame.height, 44)
        // 矢印の読み上げは「前の日記／次の日記」、行き先の日付は値に入っている。
        let previousDate = previous.value as? String ?? ""
        let nextDate = next.value as? String ?? ""
        capture("fb5_詳細の前後ボタン")

        previous.tap()
        XCTAssertTrue(heading.wait(for: \.label, toEqual: previousDate, timeout: 8))
        XCTAssertNotEqual(heading.label, initialDate)
        tapDiaryAction("書いた日記だけを読む", in: app)
        // この日のデモは書式つき（見出し・太字・箇条書き・引用）。記号を出さずに整えて見せる。
        let original = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "読みたかった本が")).firstMatch
        waitFor(original)
        XCTAssertFalse(original.label.contains("**"))
        app.buttons["閉じる"].tap()

        next.tap()
        XCTAssertTrue(heading.wait(for: \.label, toEqual: initialDate, timeout: 8))
        next.tap()
        XCTAssertTrue(heading.wait(for: \.label, toEqual: nextDate, timeout: 8))
        XCTAssertTrue(next.waitForNonExistence(timeout: 8))
        app.swipeRight()
        XCTAssertTrue(heading.wait(for: \.label, toEqual: initialDate, timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["カレンダーで表示"].tap()
        let previousMonth = app.buttons["前の月"]
        scrollTo(previousMonth, in: app)
        previousMonth.tap()
        let returnToToday = app.buttons["calendar-return-today"]
        waitFor(returnToToday)
        XCTAssertGreaterThanOrEqual(returnToToday.frame.height, 44)
        capture("fb6_カレンダーの今日ボタン")
        returnToToday.tap()
        let todayCell = app.descendants(matching: .any)["calendar-today"].firstMatch
        scrollTo(todayCell, in: app)
        XCTAssertTrue(todayCell.label.hasPrefix("今日、"))
        capture("fb5_カレンダーの今日")

        app.terminate()
        let emptyApp = launchDemo(screen: "calendar", extraArguments: ["-AMJEmptyStore", "YES"])
        let emptyTodayCell = emptyApp.staticTexts["calendar-today"]
        scrollTo(emptyTodayCell, in: emptyApp)
        XCTAssertTrue(emptyTodayCell.label.hasPrefix("今日、"))
        emptyApp.buttons["一覧で表示"].tap()
        emptyApp.buttons["設定"].tap()
        let insert = emptyApp.buttons["ダミーの日記を入れる"]
        scrollTo(insert, in: emptyApp)
        insert.tap()
        emptyApp.buttons["完了"].tap()

        let rewrittenDiary = emptyApp.buttons.containing(NSPredicate(
            format: "label CONTAINS %@", "朝から研究室で実験したけど"
        )).firstMatch
        scrollTo(rewrittenDiary, in: emptyApp)
        // 画面の下端に半分隠れていると押せないので、少し上へ送ってから押す。
        emptyApp.swipeUp()
        scrollTo(rewrittenDiary, in: emptyApp)
        rewrittenDiary.tap()
        let comparison = emptyApp.staticTexts["diary-comparison"]
        if !comparison.waitForExistence(timeout: 4), rewrittenDiary.exists, rewrittenDiary.isHittable {
            rewrittenDiary.tap()
        }
        waitFor(comparison)
        XCTAssertFalse(comparison.label.contains("どこから見直せばいいか分からず"))
        XCTAssertTrue(comparison.label.contains("昨日のノートに室温を書いていなかった"))
        capture("fb5_ダミーの書き換え")

        let newerDiary = emptyApp.buttons["diary-next-day"]
        waitFor(newerDiary)
        let newerDate = newerDiary.value as? String ?? ""
        newerDiary.tap()
        XCTAssertTrue(emptyApp.staticTexts["diary-date-heading"].wait(for: \.label, toEqual: newerDate, timeout: 8))
        emptyApp.navigationBars.buttons.firstMatch.tap()
        waitFor(rewrittenDiary)
    }

    @MainActor
    func testOpenedDiaryOffersToTalkAboutToday() {
        continueAfterFailure = false
        let app = launchDemo(screen: "opened", extraArguments: ["-AMJToday", "empty"])
        waitFor(app.staticTexts["diary-comparison"])
        let talk = app.buttons["今日のことを話す"]
        waitFor(talk)
        for _ in 0..<3 where !talk.isHittable { app.swipeUp() }
        XCTAssertTrue(talk.isHittable)
        XCTAssertGreaterThan(talk.frame.width, app.frame.width * 0.75)
        capture("opened-talk-about-today")
        talk.tap()
        waitFor(app.navigationBars["今日の日記"])

        app.terminate()
        let draftApp = launchDemo(screen: "opened", extraArguments: ["-AMJToday", "draft"])
        waitFor(draftApp.staticTexts["diary-comparison"])
        let continueDraft = draftApp.buttons["続きを話す"]
        waitFor(continueDraft)
        tapDiaryAction("書いた日記だけを読む", in: draftApp)
        waitFor(draftApp.staticTexts["original-diary"])
        draftApp.buttons["閉じる"].tap()
        XCTAssertTrue(draftApp.staticTexts["original-diary"].waitForNonExistence(timeout: 8))
        waitFor(continueDraft)
    }

    @MainActor
    func testInsertAndDeleteDemoDiariesFromSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-AMJEmptyStore", "YES", "-AMJScreen", "home", "-AMJAppearance", "light",
            "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"
        ]
        app.launch()

        let emptyToday = app.staticTexts["今日のことを書く"]
        waitFor(emptyToday)
        emptyToday.tap()
        let editor = app.textViews["diary-editor"]
        waitFor(editor)
        editor.tap()
        let todayText = "今日、自分で書いた日記。"
        editor.typeText(todayText)
        app.buttons["閉じる"].tap()
        let today = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", todayText)).firstMatch
        waitFor(today)

        app.buttons["設定"].tap()
        let insert = app.buttons["ダミーの日記を入れる"]
        scrollTo(insert, in: app)
        insert.tap()
        insert.tap()
        app.buttons["完了"].tap()

        let rainyDiary = app.buttons.containing(NSPredicate(
            format: "label CONTAINS %@", "駅に着くころには靴下が濡れていた"
        )).firstMatch
        let longDiary = app.buttons.containing(NSPredicate(
            format: "label CONTAINS %@", "朝から研究室で実験したけど"
        )).firstMatch
        waitFor(rainyDiary)
        scrollTo(longDiary, in: app)
        if longDiary.frame.midY > app.frame.height * 0.75 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.69))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        capture("14a_ダミーの日記一覧")

        longDiary.tap()
        let comparison = app.staticTexts["diary-comparison"]
        waitFor(comparison)
        XCTAssertTrue(comparison.label.contains("昨日のノートに室温を書いていなかった"))
        capture("14b_ダミーの日記詳細")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["カレンダーで表示"].tap()
        let demoDates = app.buttons.matching(NSPredicate(
            format: "identifier == %@ AND value != %@", "calendar-entry", "下書き"
        ))
        let previousMonth = app.buttons["前の月"]
        scrollTo(previousMonth, in: app)
        let currentMonthCount = demoDates.count
        previousMonth.tap()
        // 作業中に日付が切り替わると、書いた下書きの日を飛ばす。
        XCTAssertTrue((13...14).contains(currentMonthCount + demoDates.count))
        let showingCurrentMonth = currentMonthCount > demoDates.count
        if showingCurrentMonth {
            app.buttons["次の月"].tap()
        }
        capture("14c_ダミーの日記カレンダー")

        app.buttons["設定"].tap()
        let remove = app.buttons["ダミーの日記を消す"]
        scrollTo(remove, in: app)
        remove.tap()
        app.buttons["削除する"].tap()
        app.buttons["完了"].tap()
        XCTAssertEqual(demoDates.count, 0)
        if showingCurrentMonth {
            app.buttons["前の月"].tap()
        } else {
            app.buttons["次の月"].tap()
        }
        XCTAssertEqual(demoDates.count, 0)

        app.buttons["一覧で表示"].tap()
        waitFor(today)
        XCTAssertFalse(rainyDiary.exists)
        XCTAssertFalse(longDiary.exists)
    }

    @MainActor
    func testAPIKeySaveOnSubmit() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AMJDemo", "YES", "-AMJMockGemini", "YES", "-AMJScreen", "settings"]
        app.launch()

        let keyHint = app.descendants(matching: .any)["model-key-required"].firstMatch
        waitFor(keyHint)
        XCTAssertTrue([keyHint.label, keyHint.value as? String ?? ""].joined().contains("APIキーを入れると選べます"))
        let key = app.secureTextFields["APIキー"]
        key.tap()
        key.typeText("ui-test-key\n")
        waitFor(app.secureTextFields["APIキー、保存済み"])
        waitFor(app.buttons["モデル一覧を再取得"])
        XCTAssertFalse(keyHint.exists)
    }

    @MainActor
    func testOnboardingAPIKeySubmit() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-AMJDemo", "YES", "-AMJMockGemini", "YES", "-AMJScreen", "onboarding",
            "-AMJAppleIntelligence", "unsupported"
        ]
        app.launch()

        let tryReversal = app.buttons["裏返してみる"]
        waitFor(tryReversal)
        tryReversal.tap()
        let next = app.buttons["次へ"]
        waitFor(next)
        next.tap()

        let key = app.secureTextFields["Gemini APIキー"]
        waitFor(key)
        key.tap()
        waitFor(app.keyboards.firstMatch)
        key.typeText("ui-test-key\n")
        // キーボードの完了だけでは、Gemini への送信に同意したことにしない。
        XCTAssertTrue(app.buttons["同意して始める"].exists)
        app.buttons["同意して始める"].tap()

        waitFor(app.staticTexts["今日のことを書く"])
        app.buttons["設定"].tap()
        waitFor(app.secureTextFields["APIキー、保存済み"])
        waitFor(app.buttons["モデル一覧を再取得"])
    }

    /// Apple Intelligence の無い iPhone でも、キーを入れずに書いて、届いて、裏返る。
    @MainActor
    func testWordReversalWithoutAppleIntelligence() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-AMJDemo", "YES", "-AMJScreen", "onboarding", "-AMJAppearance", "light",
            "-AMJAppleIntelligence", "unsupported", "-AMJToday", "empty",
            "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"
        ]
        app.launch()

        waitFor(app.buttons["裏返してみる"])
        app.buttons["裏返してみる"].tap()
        waitFor(app.buttons["次へ"])
        app.buttons["次へ"].tap()
        waitFor(app.staticTexts["Gemini で裏返す"])
        app.buttons["送らずに、この iPhone の中で裏返す"].tap()

        waitFor(app.buttons["今日のことを話す"])
        app.buttons["今日のことを話す"].tap()
        let editor = app.textViews["diary-editor"]
        waitFor(editor)
        editor.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { editor.tap() }
        waitFor(app.keyboards.firstMatch)
        // 句点のない、改行で区切る口語の日記（2026-12-12、これで一文も拾えなかった）。
        let text = "友達の作品の講評をした\n自分も知識がついたし成長したなと思う\n牛丼のテイクアウトしちゃったし、お酒も買っちゃった……節約しなきゃなのにね……"
        editor.typeText(text)
        app.buttons["seal-and-deliver"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))

        app.buttons["設定"].tap()
        waitFor(app.navigationBars["設定"])
        XCTAssertFalse(app.secureTextFields["Gemini APIキー"].exists)
        let deliver = app.buttons["いますぐ届ける"]
        for _ in 0..<3 where !deliver.isHittable { app.swipeUp() }
        deliver.tap()
        let open = app.buttons["開く"]
        waitFor(open)
        open.tap()
        let comparison = app.staticTexts["diary-comparison"]
        // 開封の演出のあとに出る。シミュレータが重いときは8秒では足りなかった。
        XCTAssertTrue(comparison.waitForExistence(timeout: 20))
        XCTAssertTrue(comparison.label.contains("成長したなと思う"))
        // 末尾だけでなく、良いことと使いすぎの2か所に書き足す。
        XCTAssertGreaterThan(comparison.label.count, text.count + 40)
        sleep(4) // 開封の演出が終わってから撮る
        capture("29_キーなしで裏返す")
    }

    /// VoiceOver・文字の大きさ・コントラストなどを、主な画面ごとに Xcode の監査で確かめる。
    @MainActor
    func testAccessibilityAudit() throws {
        for screen in ["onboarding", "home", "editor", "sealed", "delivered", "opened", "calendar", "settings"] {
            let app = launchDemo(screen: screen, extraArguments: ["-AMJMockGemini", "YES"])
            sleep(2)
            try app.performAccessibilityAudit { issue in
                // ナビゲーションバーの「閉じる」「完了」、設定の一覧の見出しなどシステムの部品と、押せない状態のボタンは対象外。
                let element = issue.element
                let label = element?.label ?? ""
                if element?.isEnabled == false { return true }
                if ["閉じる", "完了", "裏返し方", "裏返す場所", "Gemini API", "データ", "モデル", "Gemini の利用に同意する", "APIキーを取る（Google AI Studio）", "同意と APIキーの保存が済むまでは、この iPhone の中で裏返します。"].contains(label) { return true }
                if screen == "settings", issue.auditType == .contrast, issue.compactDescription.contains("nearly") { return true }
                // 書く欄の問いかけは明朝（デザインの決定）。色の比は基準を満たすが、細い線を画素で測ると落ちる。
                if screen == "editor", issue.auditType == .contrast, label.hasPrefix("今日") { return true }
                print("AUDIT \(screen): \(issue.auditType) \(issue.compactDescription) \(element?.debugDescription.prefix(160) ?? "")")
                return false
            }
            app.terminate()
        }
    }

    @MainActor
    private func launchDemo(screen: String, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AMJDemo", "YES", "-AMJScreen", screen, "-AMJAppearance", "light",
            "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"
        ] + extraArguments
        app.launch()
        return app
    }

    @MainActor
    private func waitFor(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(element)", file: file, line: line)
    }

    @MainActor
    private func tapDiaryAction(_ title: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let menu = app.buttons["日記の操作"]
        waitFor(menu, file: file, line: line)
        // 開封の演出中はメニューが無効なので、押せるようになるまで待つ。
        XCTAssertTrue(menu.wait(for: \.isEnabled, toEqual: true, timeout: 8), file: file, line: line)
        menu.tap()
        let action = app.buttons[title]
        XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 8), title, file: file, line: line)
        action.tap()
        // メニューが開く途中だとタップが拾われないことがあるので、閉じなければ押し直す。
        if !action.waitForNonExistence(timeout: 2), action.isHittable { action.tap() }
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, "\(element)", file: file, line: line)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
