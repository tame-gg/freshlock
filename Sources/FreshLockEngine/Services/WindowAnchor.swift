import CoreGraphics
import Foundation

/// WindowServer returns front-to-back rows with the origin at the top left
/// of the primary screen. Keep the actual number even for identical frames.
struct WindowAnchor: Equatable {
    let number: Int
    let frame: CGRect
    let above: Int?

    static func targets(in rows: [[String: Any]], pid: pid_t, primaryHeight: CGFloat) -> [Self] {
        var previous: Int?
        var result: [Self] = []
        for row in rows {
            guard let number = row[kCGWindowNumber as String] as? Int, number > 0 else { continue }
            defer { previous = number }
            guard row[kCGWindowOwnerPID as String] as? pid_t == pid,
                  row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 80, rect.height >= 80 else { continue }
            let frame = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
            result.append(Self(number: number, frame: frame, above: previous))
        }
        return result
    }
}
