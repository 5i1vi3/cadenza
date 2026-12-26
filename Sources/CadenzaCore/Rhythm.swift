import Foundation

/// Learns how long your own between-key gaps run, and from that where fluent typing
/// ends and thinking begins.
///
/// Gaps are kept only as a histogram on a log scale: counts, with no order and no keys.
///
/// Gaps in fluent typing are roughly log-normal. Thinking pauses contaminate the long
/// side only, so the spread is measured on the short side (median down to the 16th
/// percentile, one standard deviation) and mirrored. The limit is two of those
/// deviations above the median, which keeps about 98% of fluent gaps.
public struct Rhythm: Codable, Equatable {
    /// 500 ms: the pause threshold in Chukharev-Hudilainen (2014),
    /// doi.org/10.17239/jowr-2014.06.01.3
    public static let startingLimit = 0.5
    public static let range = 0.25...1.2

    static let bins = 64
    static let shortest = 0.02, longest = 5.0
    /// How many gaps the starting limit is worth. After this many of yours, both weigh the same.
    static let priorWeight = 1000.0
    /// Above this the counts are halved, so recent typing outweighs last year's.
    static let memory = 20000.0

    public private(set) var counts: [Double]

    public init() { counts = Array(repeating: 0, count: Self.bins) }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.singleValueContainer().decode([Double].self)
        counts = saved.count == Self.bins ? saved : Array(repeating: 0, count: Self.bins)
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(counts)
    }

    public var total: Double { counts.reduce(0, +) }

    public mutating func learn(_ gap: Double) {
        guard gap >= Self.shortest, gap < Self.longest else { return }
        let place = log(gap / Self.shortest) / log(Self.longest / Self.shortest)
        counts[min(Self.bins - 1, Int(place * Double(Self.bins)))] += 1
        if total > Self.memory { counts = counts.map { ($0 / 2 * 10).rounded() / 10 } }
    }

    /// The pause limit for this typist, in seconds.
    public var limit: Double {
        let n = total
        guard n > 0 else { return Self.startingLimit }
        let median = quantile(0.5), low = quantile(0.16)
        let own = median + 2 * (median - low)
        let mixed = (log(Self.startingLimit) * Self.priorWeight + own * n) / (Self.priorWeight + n)
        return min(Self.range.upperBound, max(Self.range.lowerBound, exp(mixed)))
    }

    /// The log of the gap below which a share `q` of gaps fall.
    private func quantile(_ q: Double) -> Double {
        let target = q * total, step = log(Self.longest / Self.shortest) / Double(Self.bins)
        var seen = 0.0
        for (i, count) in counts.enumerated() where count > 0 {
            if seen + count >= target {
                return log(Self.shortest) + (Double(i) + (target - seen) / count) * step
            }
            seen += count
        }
        return log(Self.longest)
    }
}
