// MIT License - Copyright (c) fintonlabs.com
import CoreGraphics
import XCTest
@testable import AssembleCore

final class LayoutTests: XCTestCase {
    // A 16:9 monitor's usable area.
    let w = 1920.0, h = 1050.0

    func testGridShapes() {
        XCTAssertEqual(Layout.grid(count: 1, width: w, height: h).cols, 1)
        XCTAssert(Layout.grid(count: 2, width: w, height: h) == (2, 1))
        XCTAssert(Layout.grid(count: 3, width: w, height: h) == (3, 1))
        XCTAssert(Layout.grid(count: 4, width: w, height: h) == (2, 2))
        XCTAssert(Layout.grid(count: 5, width: w, height: h) == (3, 2))
        XCTAssert(Layout.grid(count: 6, width: w, height: h) == (3, 2))
        XCTAssert(Layout.grid(count: 9, width: w, height: h) == (3, 3) || Layout.grid(count: 9, width: w, height: h) == (4, 3))
    }

    func testZeroWindows() {
        XCTAssertTrue(Layout.frames(count: 0, in: CGRect(x: 0, y: 0, width: w, height: h), gap: 8).isEmpty)
    }

    func testFramesStayInsideAreaAndDoNotOverlap() {
        let area = CGRect(x: 1728, y: -200, width: w, height: h) // a secondary screen
        for n in 1...12 {
            let frames = Layout.frames(count: n, in: area, gap: 8)
            XCTAssertEqual(frames.count, n)
            for (i, f) in frames.enumerated() {
                XCTAssertTrue(area.contains(f), "n=\(n) frame \(i) \(f) outside \(area)")
                for g in frames[(i + 1)...] {
                    XCTAssertFalse(f.intersects(g), "n=\(n) overlap \(f) \(g)")
                }
            }
        }
    }

    func testShortLastRowStretches() {
        let frames = Layout.frames(count: 5, in: CGRect(x: 0, y: 0, width: w, height: h), gap: 0)
        XCTAssertEqual(frames[3].width, (w / 2).rounded(.down))
        XCTAssertEqual(frames[0].width, (w / 3).rounded(.down))
    }
}
