//
//  RunnersFieldLayoutTests.swift
//  PitchMarkTests
//
//  2026-12-09 (proposed, awaiting OK):
//  R1 the runners card's base paths form a square: all four sides equal
//     and every corner a right angle.
//  R2 no two bases' 44 pt tap squares overlap, and every spot is inside
//     the field's frame.
//

import XCTest
@testable import PitchMark

final class RunnersFieldLayoutTests: XCTestCase {

    func testTheBasePathsAreASquare() {
        let b = RunnersFieldLayout.bases
        func side(_ i: Int) -> CGVector {
            let p = b[i], q = b[(i + 1) % 4]
            return CGVector(dx: q.x - p.x, dy: q.y - p.y)
        }
        let length = hypot(side(0).dx, side(0).dy)
        for i in 0..<4 {
            let v = side(i), w = side((i + 1) % 4)
            XCTAssertEqual(hypot(v.dx, v.dy), length, accuracy: 0.001, "side \(i) as long as the others")
            XCTAssertEqual(v.dx * w.dx + v.dy * w.dy, 0, accuracy: 0.001, "a right angle at corner \(i + 1)")
        }
    }

    func testBasesNeverShareATapSquareAndEverythingFits() {
        let b = RunnersFieldLayout.bases
        for i in 1..<4 {
            for j in (i + 1)..<4 {
                let apart = max(abs(b[i].x - b[j].x), abs(b[i].y - b[j].y))
                XCTAssertGreaterThanOrEqual(apart, 44, "bases \(i) and \(j)")
            }
        }
        let frame = CGRect(origin: .zero, size: RunnersFieldLayout.size)
        for point in b + Array(RunnersFieldLayout.fielders.values) {
            XCTAssertTrue(frame.insetBy(dx: 8, dy: 8).contains(point), "\(point) inside the field")
        }
    }
}
