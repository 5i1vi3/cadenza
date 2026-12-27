/// What a key press means for speed. The engine never sees which key it was.
public enum Stroke: Equatable {
    /// A key that produces text, including space and return.
    case text
    /// One press of delete.
    case deletion
    /// Anything that isn't composing text: shortcuts, arrows, tab, held keys.
    case boundary
}

/// A run of typing with no pause longer than the limit.
///
/// Its speed is raw: nothing here knows whether the text was right.
public struct Segment: Equatable {
    public var characters: Int
    public var seconds: Double
    /// Presses that made text, and presses of delete. Characters are the first minus the second,
    /// apart from the press that opened the segment.
    public var keys: Int
    public var deletions: Int

    public init(characters: Int, seconds: Double, keys: Int = 0, deletions: Int = 0) {
        self.characters = characters
        self.seconds = seconds
        self.keys = keys
        self.deletions = deletions
    }

    /// Five characters to a word, as in standard typing tests.
    public var wpm: Double { seconds > 0 ? Double(characters) / 5 / (seconds / 60) : 0 }
}

/// Splits a stream of key presses into continuous segments.
///
/// A segment of n presses holds n-1 intervals, so it is credited with n-1 characters.
/// Counting the first press would credit a character that took no measured time.
public struct Engine {
    /// The longest pause, in seconds, that still counts as continuous typing.
    public var limit: Double
    /// Faster than this is a text expander or a paste tool, not hands.
    public static let ceiling = 300.0

    private var last: Double?
    private var lastWasText = false
    private var characters = 0
    private var seconds = 0.0
    private var keys = 0
    private var deletions = 0

    public init(limit: Double = Rhythm.startingLimit) { self.limit = limit }

    /// Feeds one press. Returns the segment it ended, if any, and the gap since the
    /// previous text press, which is what `Rhythm` learns from.
    public mutating func press(_ stroke: Stroke, at time: Double) -> (ended: Segment?, gap: Double?) {
        guard stroke != .boundary else { return (close(), nil) }

        var ended: Segment?
        var gap: Double?
        if let last {
            let pause = time - last
            if stroke == .text, lastWasText { gap = pause }
            if pause >= 0, pause <= limit {
                seconds += pause
                characters += stroke == .text ? 1 : -1
            } else {
                ended = close()
            }
        }
        if stroke == .text { keys += 1 } else { deletions += 1 }
        last = time
        lastWasText = stroke == .text
        return (ended, gap)
    }

    /// Ends the open segment if the pause has already outlasted the limit.
    public mutating func settle(at time: Double) -> Segment? {
        guard let last, time - last > limit, seconds > 0 else { return nil }
        // Keep `last`, so the gap is still learned from when typing resumes.
        return finish()
    }

    /// Ends the open segment now.
    public mutating func close() -> Segment? {
        last = nil
        lastWasText = false
        return finish()
    }

    /// True while a segment holds unreported typing.
    public var isOpen: Bool { seconds > 0 }

    private mutating func finish() -> Segment? {
        defer { characters = 0; seconds = 0; keys = 0; deletions = 0 }
        guard seconds > 0 else { return nil }
        let segment = Segment(characters: max(0, characters), seconds: seconds, keys: keys, deletions: deletions)
        return segment.wpm <= Self.ceiling ? segment : nil
    }
}
