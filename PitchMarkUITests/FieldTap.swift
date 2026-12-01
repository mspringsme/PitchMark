//
//  FieldTap.swift
//  PitchMarkUITests
//
//  Tapping the result sheet's field at a point (2026-11-29). Scrolling
//  until the field's centre is tappable isn't enough: with Fielded by
//  above the field the point itself can sit under the sticky Safe/Out bar
//  or below the screen. This scrolls until the point is in the clear band
//  of the window, then taps it.
//

import XCTest

extension XCUIElement {
    /// `self` is the field (`result.field`); `scroll` the sheet's scroll view.
    func tapField(at offset: CGVector, scrolling scroll: XCUIElement,
                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 5), "field", file: file, line: line)
        let window = XCUIApplication().windows.firstMatch.frame
        let top = window.minY + 200       // below the sticky Safe/Out bar
        let bottom = window.maxY - 120    // above the tab bar
        for _ in 0..<10 {
            let y = frame.minY + offset.dy * frame.height
            if y < top {
                scroll.swipeDown(velocity: .slow)
            } else if y > bottom {
                scroll.swipeUp(velocity: .slow)
            } else {
                break
            }
        }
        let y = frame.minY + offset.dy * frame.height
        XCTAssertTrue(y >= top && y <= bottom, "field point \(offset) never reached the clear part of the screen (y \(y))",
                      file: file, line: line)
        coordinate(withNormalizedOffset: offset).tap()
    }
}
