import XCTest

final class ReorderAndRefreshUITests: XCTestCase {
    private var app: XCUIApplication!
    private let names = ["1313SanJose", "66ATT", "BandwagonHost"]

    @MainActor
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        try launch(style: "card")
    }

    /// Opens the app in one of the two display styles; nil uses the style saved in the app.
    @MainActor
    private func launch(style: String?) throws {
        app.terminate()
        app.launchArguments = style.map { ["-serverListStyle", $0] } ?? []
        app.launch()
        XCTAssertTrue(app.collectionViews["serverList"].waitForExistence(timeout: 8), "Server list must exist")
        for name in names {
            XCTAssertTrue(row(name).waitForExistence(timeout: 6), "\(name) must be visible")
        }
    }

    @MainActor
    private func row(_ name: String) -> XCUIElement {
        app.collectionViews["serverList"].buttons
            .matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    /// The system drag handle shown in reorder mode.
    @MainActor
    private func handle(_ name: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND (label CONTAINS '重新排序' OR label CONTAINS 'Reorder')", name)
        ).firstMatch
    }

    @MainActor
    private func namesFromTop() -> [String] {
        names.sorted { row($0).frame.minY < row($1).frame.minY }
    }

    @MainActor
    private func drag(from start: XCUICoordinate, to end: XCUICoordinate, hold: TimeInterval) {
        start.press(forDuration: hold, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
    }

    /// Long-press drag works on the list itself, and the order survives a relaunch.
    @MainActor
    func testReorderCards() throws {
        try checkReorder()
    }

    @MainActor
    func testReorderCompactList() throws {
        try launch(style: "compact")
        try checkReorder()
    }

    @MainActor
    func testDisplayStyleIsRemembered() throws {
        let cardHeight = row(names[0]).frame.height
        try launch(style: nil)
        for (style, isCompact) in [("紧凑列表", true), ("卡片", false)] {
            app.navigationBars.buttons["更多"].firstMatch.tap()
            app.buttons[style].firstMatch.tap()
            sleep(1)
            XCTAssertEqual(row(names[0]).frame.height < cardHeight - 20, isCompact)
            try launch(style: nil)
            XCTAssertEqual(row(names[0]).frame.height < cardHeight - 20, isCompact, "\(style) must survive a relaunch")
        }
    }

    @MainActor
    private func checkReorder() throws {
        let before = namesFromTop()
        drag(
            from: row(before[0]).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)),
            to: row(before[2]).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.9)),
            hold: 0.8
        )
        XCTAssertEqual(namesFromTop(), [before[1], before[2], before[0]])

        app.terminate()
        app.launch()
        XCTAssertTrue(row(before[0]).waitForExistence(timeout: 8))
        XCTAssertEqual(namesFromTop(), [before[1], before[2], before[0]], "Order must persist after relaunch")

        // Put it back through the explicit reorder mode and its system drag handles.
        app.navigationBars.buttons["更多"].firstMatch.tap()
        app.buttons["拖动排序"].firstMatch.tap()
        let done = app.navigationBars.buttons["完成"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        drag(
            from: handle(before[0]).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
            to: handle(before[1]).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)),
            hold: 0.2
        )
        XCTAssertEqual(namesFromTop(), before, "Drag handle must move the row back to the top")
        done.tap()
        XCTAssertTrue(app.navigationBars.buttons["更多"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(namesFromTop(), before)
    }

    /// Choosing which VPS count towards the traffic overview applies at once and survives a relaunch.
    @MainActor
    func testTrafficScopeIsRemembered() throws {
        let scope = app.buttons["trafficScope"].firstMatch
        XCTAssertTrue(scope.label.contains("全部"))
        scope.tap()
        app.buttons["全不选"].firstMatch.tap()
        for name in names.prefix(2) {
            app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tap()
        }
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(scope.waitForExistence(timeout: 4))
        XCTAssertTrue(scope.label.contains("已选 2 台"), scope.label)

        try launch(style: "card")
        XCTAssertTrue(scope.label.contains("已选 2 台"), "Selection must survive a relaunch")
        scope.tap()
        app.buttons["全选"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(scope.waitForExistence(timeout: 4))
        XCTAssertTrue(scope.label.contains("全部"))
    }

    @MainActor
    func testPullToRefreshReturnsToTop() throws {
        let first = row(namesFromTop()[0])
        let restingY = first.frame.minY
        let list = app.collectionViews["serverList"]
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        for (velocity, hold) in [(XCUIGestureVelocity.default, 0.1), (.slow, 0.85)] {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: hold)
            sleep(3)
            XCTAssertEqual(first.frame.minY, restingY, accuracy: 1, "List must return to the top after refreshing")
        }
    }

    @MainActor
    func testSearchFilterAndDetail() throws {
        XCTAssertFalse(app.searchFields.firstMatch.isHittable, "Search must stay collapsed until asked for")
        let order = namesFromTop()
        app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["搜索", "Search"])).firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("66ATT")
        XCTAssertTrue(row("1313SanJose").waitForNonExistence(timeout: 4), "Search must filter the list")
        XCTAssertTrue(row("66ATT").exists)
        app.buttons.matching(NSPredicate(format: "label IN %@", ["关闭", "取消", "Close", "Cancel"])).firstMatch.tap()
        XCTAssertTrue(row("1313SanJose").waitForExistence(timeout: 4))

        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "台需关注")).firstMatch.tap()
        let clear = app.buttons["清除筛选"].firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 4))
        XCTAssertFalse(row("66ATT").exists)
        clear.tap()
        XCTAssertTrue(row("66ATT").waitForExistence(timeout: 4))

        row(order[0]).tap()
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(app.navigationBars[order[0]].waitForExistence(timeout: 4), "Tapping a row must open its details")
        back.tap()
        XCTAssertTrue(app.collectionViews["serverList"].waitForExistence(timeout: 4))
        XCTAssertEqual(namesFromTop(), order)
    }
}
