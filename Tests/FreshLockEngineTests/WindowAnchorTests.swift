import CoreGraphics
import Foundation
import Testing
@testable import FreshLockEngine

struct WindowAnchorTests {
    private func row(_ id: Int, pid: pid_t, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
        [
            kCGWindowOwnerPID as String: pid,
            kCGWindowNumber as String: id,
            kCGWindowLayer as String: layer,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: CGRect(x: -650, y: -50, width: 500, height: 300).dictionaryRepresentation
        ]
    }

    @Test func preservesDistinctNumbersAndOrderForOverlappingWindows() {
        let rows = [row(1, pid: 21), row(2, pid: 42), row(3, pid: 21), row(4, pid: 42)]
        let frames = WindowAnchor.targets(in: rows, pid: 42, primaryHeight: 900)
        #expect(frames.map(\.number) == [2, 4])
        #expect(frames.map(\.above) == [1, 3])
        #expect(frames.first?.frame == CGRect(x: -650, y: 650, width: 500, height: 300))
    }

    @Test func ignoresInvisibleAndUnrelatedWindows() {
        let rows = [row(2, pid: 42, layer: 3), row(3, pid: 42, alpha: 0), row(4, pid: 12)]
        #expect(WindowAnchor.targets(in: rows, pid: 42, primaryHeight: 900).isEmpty)
    }
}
