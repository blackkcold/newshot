import CaptureCore
import CoreGraphics
import SharedKit
import SwiftUI
import Testing

@testable import SurfaceKit

@Suite("Surface shape")
struct SurfaceShapeTests {
    @Test func topPathFillsItsRect() {
        let rect = CGRect(x: 0, y: 0, width: 209, height: 19.2)
        let path = SurfaceShape(tongue: .collapsed).path(in: rect)
        expectRect(path.boundingRect, equals: rect)
    }

    @Test func leadingPathFillsTheRotatedRect() {
        let rect = CGRect(x: 0, y: 0, width: 19.2, height: 209)
        let path = SurfaceShape(tongue: .collapsed, edge: .leading).path(in: rect)
        expectRect(path.boundingRect, equals: rect)
    }

    @Test func trailingPathFillsTheRotatedRect() {
        let rect = CGRect(x: 0, y: 0, width: 19.2, height: 209)
        let path = SurfaceShape(tongue: .collapsed, edge: .trailing).path(in: rect)
        expectRect(path.boundingRect, equals: rect)
    }

    @Test func insetMovesTheOutlineInward() {
        let rect = CGRect(x: 0, y: 0, width: 209, height: 19.2)
        let path = SurfaceShape(tongue: .collapsed)
            .inset(by: 2)
            .path(in: rect)
        expectRect(path.boundingRect, equals: rect.insetBy(dx: 2, dy: 2))
    }

    private func expectRect(_ actual: CGRect, equals expected: CGRect) {
        #expect(abs(actual.minX - expected.minX) < 0.001)
        #expect(abs(actual.minY - expected.minY) < 0.001)
        #expect(abs(actual.width - expected.width) < 0.001)
        #expect(abs(actual.height - expected.height) < 0.001)
    }
}
