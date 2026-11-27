import Foundation

struct RainRandom {
    private var state: UInt64

    init(seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }

    mutating func nextFloat() -> Float {
        Float(Double(nextUInt64() >> 11) * (1.0 / 9_007_199_254_740_992.0))
    }

    mutating func nextFloat(in range: ClosedRange<Float>) -> Float {
        range.lowerBound + nextFloat() * (range.upperBound - range.lowerBound)
    }

    mutating func nextInt(in range: ClosedRange<Int>) -> Int {
        let count = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(nextUInt64() % count)
    }

    mutating func nextIndex(count: Int) -> Int {
        guard count > 1 else {
            return 0
        }

        return Int(nextUInt64() % UInt64(count))
    }

    mutating func skipCount(untilChance probability: Float) -> Int {
        guard probability > 0 else {
            return Int.max
        }

        guard probability < 1 else {
            return 0
        }

        let sample = max(Float.leastNonzeroMagnitude, nextFloat())
        return Int(floor(log(sample) / log1p(-probability)))
    }
}
