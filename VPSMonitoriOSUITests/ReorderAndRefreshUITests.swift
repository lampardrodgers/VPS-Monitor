import XCTest

final class ReorderAndRefreshUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLongPressDragReorderAndPullToRefresh() throws {
        let app = XCUIApplication()
        app.launch()

        let collection = app.collectionViews["serverCollectionView"]
        XCTAssertTrue(collection.waitForExistence(timeout: 8), "Main serverCollectionView must exist")

        let candidates = ["BandwagonHost", "66ATT", "1313SanJose"]
        for name in candidates {
            XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 6), "\(name) card must be visible")
        }

        // Sort the top 3 visible cards by vertical Y so the test works from any initial persisted order
        let ordered = candidates.sorted {
            app.staticTexts[$0].firstMatch.frame.minY < app.staticTexts[$1].firstMatch.frame.minY
        }
        let firstName = ordered[0]
        let secondName = ordered[1]
        let thirdName = ordered[2]
        let firstCard = app.staticTexts[firstName].firstMatch
        let thirdCard = app.staticTexts[thirdName].firstMatch
        print("INITIAL ORDER: \(ordered.map { "\($0)=\(Int(app.staticTexts[$0].firstMatch.frame.minY))" }.joined(separator: ", "))")

        // Resting positions at launch. Dragging near the bottom edge auto-scrolls the list, so positions measured
        // after the drag are not a valid baseline for "returned to the top".
        let topBeforeRefresh = collection.cells.element(boundBy: 0).frame.minY
        let firstCardBeforeRefresh = firstCard.frame.minY

        // 1. Test real long-press drag reorder directly on the main screen (hold 0.50s, drag top card down past 3rd card)
        let startCoord = firstCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let endCoord = thirdCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        startCoord.press(forDuration: 0.50, thenDragTo: endCoord, withVelocity: .slow, thenHoldForDuration: 0.20)

        sleep(1)
        let afterDragFirstY = app.staticTexts[firstName].firstMatch.frame.minY
        let afterDragSecondY = app.staticTexts[secondName].firstMatch.frame.minY
        print("MAIN DRAG POSITIONS: \(firstName)=\(afterDragFirstY), \(secondName)=\(afterDragSecondY)")
        XCTAssertGreaterThan(afterDragFirstY, afterDragSecondY, "\(firstName) must have moved below \(secondName) after main-screen long-press drag!")

        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/uitest_1_after_main_drag.png"))

        // 2a. Test normal pull-to-refresh smoothness and confirm it does NOT get stuck halfway
        let pullStart = collection.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let pullEnd = collection.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
        pullStart.press(forDuration: 0.05, thenDragTo: pullEnd, withVelocity: .default, thenHoldForDuration: 0.1)
        sleep(2)
        let topAfterRefresh = collection.cells.element(boundBy: 0).frame.minY
        let firstCardAfterRefresh = app.staticTexts[secondName].firstMatch.frame.minY
        print("PULL TO REFRESH Y: cell0 before=\(topBeforeRefresh) after=\(topAfterRefresh); card before=\(firstCardBeforeRefresh) after=\(firstCardAfterRefresh)")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/uitest_2_after_refresh.png"))
        XCTAssertLessThan(abs(topAfterRefresh - topBeforeRefresh), 2.0, "Pull-to-refresh must return cleanly to exact top without sticking halfway!")
        XCTAssertLessThan(abs(firstCardAfterRefresh - firstCardBeforeRefresh), 2.0, "Card Y must return cleanly after pull-to-refresh!")
        XCTAssertTrue(app.textFields["serverSearchField"].exists, "Inline search bar must stay visible and unglitched after pull-to-refresh!")

        // 2b. Test slow held-finger pull-to-refresh (the classic edge case where UIRefreshControl sticks halfway!)
        pullStart.press(forDuration: 0.05, thenDragTo: pullEnd, withVelocity: .slow, thenHoldForDuration: 0.85)
        sleep(2)
        let topAfterHeldRefresh = collection.cells.element(boundBy: 0).frame.minY
        let cardAfterHeldRefresh = app.staticTexts[secondName].firstMatch.frame.minY
        print("HELD PULL TO REFRESH Y: cell0=\(topAfterHeldRefresh) card=\(cardAfterHeldRefresh)")
        XCTAssertLessThan(abs(topAfterHeldRefresh - topBeforeRefresh), 2.0, "Held pull-to-refresh must also return cleanly without sticking!")
        XCTAssertLessThan(abs(cardAfterHeldRefresh - firstCardBeforeRefresh), 2.0, "Card Y must return cleanly after held pull-to-refresh!")

        // 3. Test tapping a card still opens detail view
        app.staticTexts[secondName].firstMatch.tap()
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(backButton.waitForExistence(timeout: 4), "Detail view should push on tap")
        backButton.tap()
        XCTAssertTrue(collection.waitForExistence(timeout: 4), "Should return to server list")

        // 4. Test the '拖动排序' menu item -> compact reorder mode -> drag firstName back to top via right grip handle
        app.navigationBars.buttons["更多"].firstMatch.tap()
        let sortButton = app.buttons["拖动排序"].firstMatch
        XCTAssertTrue(sortButton.waitForExistence(timeout: 4), "拖动排序 menu item must exist")
        sortButton.tap()

        let reorderCollection = app.collectionViews["reorderCollectionView"]
        XCTAssertTrue(reorderCollection.waitForExistence(timeout: 5), "Compact reorderCollectionView must appear")

        let compactFirst = app.staticTexts[firstName].firstMatch
        let compactSecond = app.staticTexts[secondName].firstMatch
        XCTAssertTrue(compactFirst.waitForExistence(timeout: 4))
        XCTAssertTrue(compactSecond.waitForExistence(timeout: 4))
        let compactFirstBefore = compactFirst.frame.minY
        let compactSecondBefore = compactSecond.frame.minY
        print("COMPACT BEFORE: \(firstName)=\(compactFirstBefore) \(secondName)=\(compactSecondBefore)")
        XCTAssertGreaterThan(compactFirstBefore, compactSecondBefore)

        // Test immediate 0.05s grip-handle drag on the right side of the card!
        let cardCell = reorderCollection.cells.containing(.staticText, identifier: firstName).firstMatch
        let gripStart = cardCell.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        let targetTop = compactSecond.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        gripStart.press(forDuration: 0.05, thenDragTo: targetTop, withVelocity: .slow, thenHoldForDuration: 0.2)
        sleep(1)

        let compactFirstAfter = app.staticTexts[firstName].firstMatch.frame.minY
        let compactSecondAfter = app.staticTexts[secondName].firstMatch.frame.minY
        print("COMPACT GRIP DRAG POSITIONS: \(firstName)=\(compactFirstAfter), \(secondName)=\(compactSecondAfter)")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/uitest_3_after_compact_drag.png"))
        XCTAssertLessThan(compactFirstAfter, compactSecondAfter, "\(firstName) must move back above \(secondName) via grip handle drag in compact reorder mode!")

        app.navigationBars.buttons["完成"].firstMatch.tap()
        sleep(1)

        // Verify persisted order & search bar intact back on main screen
        let finalFirstY = app.staticTexts[firstName].firstMatch.frame.minY
        let finalSecondY = app.staticTexts[secondName].firstMatch.frame.minY
        print("FINAL MAIN SCREEN Y: \(firstName)=\(finalFirstY) \(secondName)=\(finalSecondY)")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/uitest_4_final.png"))
        XCTAssertLessThan(finalFirstY, finalSecondY, "Reordered order must persist after tapping 完成!")
        XCTAssertTrue(app.textFields["serverSearchField"].exists, "Inline search bar must stay visible after returning from 排序 mode!")
    }
}
