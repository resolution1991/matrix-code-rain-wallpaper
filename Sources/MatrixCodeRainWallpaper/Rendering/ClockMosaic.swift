import Foundation

/// One clock timeline for all display sizes. Each renderer reads the same snapshot and
/// keeps its own layout and GPU target. A disconnected monitor has no special role.
final class ClockMosaic {
    static let rows = 5
    static let columns = 17  // 4 three-column digits, a colon and four spaces
    static let glyphsPerSide = 3

    struct Glyph: Equatable {
        let glyphIndex: Int
        let whiteness: Float
        let nextMutation: TimeInterval
    }

    struct Snapshot {
        let revision: UInt64
        let cells: [[Glyph]]
    }

    private static let patterns: [Character: [String]] = [
        "0": ["111", "101", "101", "101", "111"],
        "1": ["010", "110", "010", "010", "111"],
        "2": ["111", "001", "111", "100", "111"],
        "3": ["111", "001", "111", "001", "111"],
        "4": ["101", "101", "111", "001", "001"],
        "5": ["111", "100", "111", "001", "111"],
        "6": ["111", "100", "111", "101", "111"],
        "7": ["111", "001", "010", "010", "010"],
        "8": ["111", "101", "111", "101", "111"],
        "9": ["111", "101", "111", "001", "111"],
        ":": ["0", "1", "0", "1", "0"]
    ]

    private let lock = NSLock()
    private var random = RainRandom()
    private var cells = Array(repeating: [Glyph](), count: rows * columns)
    private var revision: UInt64 = 0
    private var minuteKey = -1
    private var nextTimeCheck: TimeInterval = 0
    private var nextMutation: TimeInterval = .greatestFiniteMagnitude

    func invalidateWallTime() {
        lock.lock()
        nextTimeCheck = 0
        lock.unlock()
    }

    func snapshot(at now: TimeInterval, wallTime: () -> Date = Date.init) -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        var changed = false

        if now >= nextTimeCheck {
            let date = wallTime()
            let time = Calendar.current.dateComponents([.hour, .minute], from: date)
            let hour = time.hour ?? 0
            let minute = time.minute ?? 0
            if hour * 60 + minute != minuteKey {
                minuteKey = hour * 60 + minute
                setTime(String(format: "%02d:%02d", hour, minute), now: now)
                nextMutation = now
                changed = true
            }
            let elapsed = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
            nextTimeCheck = now + max(0.2, 60 - elapsed + 0.05)
        }

        if now >= nextMutation {
            var earliest = TimeInterval.greatestFiniteMagnitude
            for i in cells.indices where !cells[i].isEmpty {
                for j in cells[i].indices {
                    if cells[i][j].nextMutation <= now {
                        cells[i][j] = newGlyph(now: now)
                        changed = true
                    }
                    earliest = min(earliest, cells[i][j].nextMutation)
                }
            }
            nextMutation = max(now + 0.25, earliest)
        }
        if changed { revision &+= 1 }
        return Snapshot(revision: revision, cells: cells)
    }

    private func setTime(_ text: String, now: TimeInterval) {
        var x = 0
        for character in text {
            guard let pattern = Self.patterns[character] else { continue }
            for (row, line) in pattern.enumerated() {
                for (column, value) in line.enumerated() {
                    let index = row * Self.columns + x + column
                    if value == "1" {
                        if cells[index].isEmpty {
                            cells[index] = (0..<(Self.glyphsPerSide * Self.glyphsPerSide)).map { _ in newGlyph(now: now) }
                        }
                    } else {
                        cells[index].removeAll(keepingCapacity: false)
                    }
                }
            }
            x += (character == ":" ? 1 : 3) + 1
        }
    }

    private func newGlyph(now: TimeInterval) -> Glyph {
        Glyph(glyphIndex: random.nextIndex(count: PixelGlyphFont.symbols.count),
              whiteness: random.nextFloat(),
              nextMutation: now + 2 + TimeInterval(random.nextFloat(in: 0...6)))
    }
}
