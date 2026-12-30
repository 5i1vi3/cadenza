import Foundation

/// Totals for the segments whose length falls in one band.
public struct Tally: Codable, Equatable {
    public var characters = 0
    public var seconds = 0.0
    public var segments = 0
    public var keys = 0
    public var deletions = 0

    public init() {}

    /// Records from before 1.1 have no key counts.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        characters = try box.decode(Int.self, forKey: .characters)
        seconds = try box.decode(Double.self, forKey: .seconds)
        segments = try box.decode(Int.self, forKey: .segments)
        keys = try box.decodeIfPresent(Int.self, forKey: .keys) ?? 0
        deletions = try box.decodeIfPresent(Int.self, forKey: .deletions) ?? 0
    }

    mutating func add(_ s: Segment) {
        characters += s.characters
        seconds = ((seconds + s.seconds) * 1000).rounded() / 1000
        segments += 1
        keys += s.keys
        deletions += s.deletions
    }
}

/// Segments sorted by how long they lasted. Keeping the bands apart means the
/// "only count segments longer than" setting also applies to the past.
public struct Bands: Codable, Equatable {
    /// The lower edge of each band, in seconds.
    public static let edges: [Double] = [0, 1, 2, 3, 5, 10, 20, 30]
    public private(set) var tallies: [Tally]

    public init() { tallies = Self.edges.map { _ in Tally() } }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.singleValueContainer().decode([Tally].self)
        tallies = saved.count == Self.edges.count ? saved : Self.edges.map { _ in Tally() }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(tallies)
    }

    public mutating func add(_ s: Segment) {
        tallies[Self.edges.lastIndex { s.seconds >= $0 } ?? 0].add(s)
    }

    /// All the characters over all the time, so long segments weigh more than short ones.
    public func wpm(atLeast minimum: Double) -> Double? {
        let kept = zip(Self.edges, tallies).filter { $0.0 >= minimum }.map(\.1)
        let time = kept.reduce(0) { $0 + $1.seconds }
        guard time > 0 else { return nil }
        return Double(kept.reduce(0) { $0 + $1.characters }) / 5 / (time / 60)
    }
}

public struct Day: Codable, Equatable {
    public var total = Bands()
    /// Half-hours of the day, 0 to 47. Kept for the current day only.
    public var slots: [String: Bands] = [:]
    public init() {}
}

public struct Baseline: Codable, Equatable {
    public var wpm: Double
    public var date: String
    /// "test" or "entered"
    public var source: String
    public init(wpm: Double, date: String, source: String) {
        self.wpm = wpm; self.date = date; self.source = source
    }
}

public struct Language: Codable, Equatable {
    public var baseline: Baseline?
    public var rhythm = Rhythm()
    public var days: [String: Day] = [:]
    public init() {}
}

/// How the typing test looks, sounds and picks its text. The page gives each value its meaning.
public struct TestOptions: Codable, Equatable {
    public var kind = "sentences", words = "both"
    /// For lists of words: times each is repeated, and the percentage given a capital, a mark, or swapped for a number.
    public var repeats = 1, caps = 0, marks = 0, numbers = 0
    /// For sentences: the percentage of their own capitals and punctuation that stays.
    public var sayCaps = 100, sayMarks = 100
    public var cursor = "block", move = "smooth", face = "sans", spaces = "none"
    public var sounds = "none", tone = "felt", volume = 50
    public init() {}

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            value = try box.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try read(.kind, &kind); try read(.words, &words); try read(.repeats, &repeats)
        try read(.caps, &caps); try read(.marks, &marks); try read(.numbers, &numbers)
        try read(.sayCaps, &sayCaps); try read(.sayMarks, &sayMarks)
        try read(.cursor, &cursor); try read(.move, &move); try read(.face, &face); try read(.spaces, &spaces)
        try read(.sounds, &sounds); try read(.tone, &tone); try read(.volume, &volume)
    }
}

public struct Settings: Codable, Equatable {
    public var learns = true
    /// Used when `learns` is off.
    public var limit = Rhythm.startingLimit
    /// Segments shorter than this are left out. One of `Bands.edges`; 0 counts them all.
    public var minimum = 0.0
    /// "auto", or a language code that all typing is counted as.
    public var language = "auto"
    public var menuBar = true
    public var dock = false
    /// "pace", "today" or "icon"
    public var menuShows = "pace"
    /// "serif" for the window's italic numerals, or "system"
    public var menuFont = "serif"
    /// "facade", "office", "signature", "auto" or "custom"
    public var theme = "signature"
    /// The custom theme: "bg", "ink", "num" and "line" as "#rrggbb".
    public var colors: [String: String] = [:]
    /// The background in use, so the window opens in the right color.
    public var ground = "#05030d"
    public var test = TestOptions()
    public init() {}

    /// Settings added in a later version fall back to their defaults.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            value = try box.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try read(.learns, &learns); try read(.limit, &limit); try read(.minimum, &minimum)
        try read(.language, &language); try read(.menuBar, &menuBar); try read(.dock, &dock)
        try read(.menuShows, &menuShows); try read(.menuFont, &menuFont); try read(.theme, &theme); try read(.colors, &colors)
        try read(.ground, &ground); try read(.test, &test)
    }
}

/// Everything Cadenza keeps. No text, no keys, no app names.
public struct Record: Codable, Equatable {
    public var version = 1
    public var settings = Settings()
    public var languages: [String: Language] = [:]
    public init() {}

    public func limit(for code: String) -> Double {
        settings.learns ? (languages[code]?.rhythm.limit ?? Rhythm.startingLimit) : settings.limit
    }

    public mutating func add(_ s: Segment, language code: String, day: String, slot: Int) {
        var language = languages[code] ?? Language()
        if language.days[day] == nil {
            for key in language.days.keys { language.days[key]?.slots = [:] }
        }
        language.days[day, default: Day()].total.add(s)
        language.days[day, default: Day()].slots[String(slot), default: Bands()].add(s)
        languages[code] = language
    }

    public mutating func learn(_ gap: Double, language code: String) {
        languages[code, default: Language()].rhythm.learn(gap)
    }
}
