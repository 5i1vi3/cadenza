import Foundation
import XCTest
@testable import CadenzaCore

final class CoreTests: XCTestCase {
    /// Presses `count` text keys `gap` apart, starting at `time`; returns the last press time.
    private func type(_ count: Int, every gap: Double, from time: Double, into e: inout Engine,
                      ended: inout [Segment]) -> Double {
        for i in 0..<count {
            if let s = e.press(.text, at: time + Double(i) * gap).ended { ended.append(s) }
        }
        return time + Double(count - 1) * gap
    }

    func testIdleTimeIsLeftOut() {
        var e = Engine(), done: [Segment] = []
        var t = type(16, every: 0.2, from: 0, into: &e, ended: &done)       // 3 s of typing
        t = type(16, every: 0.2, from: t + 60, into: &e, ended: &done)      // a minute away
        done.append(e.close()!)
        XCTAssertEqual(done.count, 2)
        XCTAssertEqual(done.map(\.characters), [15, 15])
        XCTAssertEqual(done.reduce(0) { $0 + $1.seconds }, 6, accuracy: 1e-9)
        XCTAssertEqual(done[0].wpm, 60, accuracy: 1e-6)
    }

    func testDisjointedTypingSplits() {
        // One word, 0.6 s rest, two words, 1 s rest, one word.
        var e = Engine(), done: [Segment] = []
        var t = type(5, every: 0.1, from: 0, into: &e, ended: &done)
        t = type(11, every: 0.1, from: t + 0.6, into: &e, ended: &done)
        _ = type(5, every: 0.1, from: t + 1, into: &e, ended: &done)
        done.append(e.close()!)
        XCTAssertEqual(done.map(\.characters), [4, 10, 4])
    }

    func testPauseAtTheLimitStillCounts() {
        var e = Engine()
        _ = e.press(.text, at: 0)
        XCTAssertNil(e.press(.text, at: 0.5).ended)
        XCTAssertEqual(e.close()?.characters, 1)
    }

    func testCorrectionsCostTimeAndCharacters() {
        var e = Engine(), done: [Segment] = []
        let t = type(11, every: 0.1, from: 0, into: &e, ended: &done)
        _ = e.press(.deletion, at: t + 0.1)
        let s = e.close()!
        XCTAssertEqual(s.characters, 9)
        XCTAssertEqual(s.seconds, 1.1, accuracy: 1e-9)
        XCTAssertEqual(s.keys, 11)
        XCTAssertEqual(s.deletions, 1)
    }

    func testShortcutEndsSegmentAndSingleKeysAreNothing() {
        var e = Engine(), done: [Segment] = []
        _ = type(3, every: 0.1, from: 0, into: &e, ended: &done)
        XCTAssertEqual(e.press(.boundary, at: 0.3).ended?.characters, 2)
        XCTAssertNil(e.press(.text, at: 0.4).ended)
        XCTAssertNil(e.close())
    }

    func testTextExpanderIsIgnored() {
        var e = Engine(), done: [Segment] = []
        _ = type(200, every: 0.002, from: 0, into: &e, ended: &done)
        XCTAssertNil(e.close())
    }

    func testSettleClosesOnceAndStillReportsTheGap() {
        var e = Engine(), done: [Segment] = []
        let t = type(5, every: 0.1, from: 0, into: &e, ended: &done)
        XCTAssertNil(e.settle(at: t + 0.4))
        XCTAssertEqual(e.settle(at: t + 0.6)?.characters, 4)
        XCTAssertNil(e.settle(at: t + 5))
        XCTAssertEqual(e.press(.text, at: t + 2).gap!, 2, accuracy: 1e-9)
    }

    /// Log-normal fluent gaps, with a share of thinking pauses mixed in.
    private func learned(median: Double, spread: Double, thinking: Double) -> Double {
        var r = Rhythm(), seed: UInt64 = 42
        func uniform() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(UInt64(1) << 53)
        }
        for _ in 0..<15000 {
            let z = (-2 * log(max(uniform(), 1e-12))).squareRoot() * cos(2 * .pi * uniform())
            r.learn(uniform() < thinking ? 0.8 + 3 * uniform() : median * exp(spread * z))
        }
        return r.limit
    }

    func testLimitStartsAtHalfASecondAndLearns() {
        XCTAssertEqual(Rhythm().limit, 0.5)
        let fast = learned(median: 0.12, spread: 0.4, thinking: 0.05)
        let slow = learned(median: 0.28, spread: 0.4, thinking: 0.05)
        XCTAssertLessThan(fast, 0.35)
        XCTAssertGreaterThan(slow, 0.58)
    }

    func testThinkingMoreBarelyMovesTheLimit() {
        let some = learned(median: 0.16, spread: 0.4, thinking: 0.02)
        let lots = learned(median: 0.16, spread: 0.4, thinking: 0.12)
        XCTAssertEqual(lots / some, 1, accuracy: 0.2)
    }

    func testMinimumLengthAppliesToThePast() {
        var r = Record()
        r.add(Segment(characters: 10, seconds: 2), language: "en", day: "2026-12-26", slot: 30)
        r.add(Segment(characters: 60, seconds: 6), language: "en", day: "2026-12-26", slot: 30)
        let total = r.languages["en"]!.days["2026-12-26"]!.total
        XCTAssertEqual(total.wpm(atLeast: 0)!, 105, accuracy: 1e-6)
        XCTAssertEqual(total.wpm(atLeast: 5)!, 120, accuracy: 1e-6)
        XCTAssertNil(total.wpm(atLeast: 10))
    }

    func testOlderSettingsStillLoad() throws {
        let old = Data(#"{"learns":false,"limit":0.7}"#.utf8)
        let settings = try JSONDecoder().decode(Settings.self, from: old)
        XCTAssertFalse(settings.learns)
        XCTAssertEqual(settings.limit, 0.7)
        XCTAssertEqual(settings.theme, "signature")
    }

    func testOlderTalliesStillLoad() throws {
        let old = Data(#"{"characters":9,"seconds":2,"segments":1}"#.utf8)
        let tally = try JSONDecoder().decode(Tally.self, from: old)
        XCTAssertEqual(tally.characters, 9)
        XCTAssertEqual(tally.keys, 0)
    }

    func testRecordSurvivesSavingAndDropsOldSlots() throws {
        var r = Record()
        r.add(Segment(characters: 10, seconds: 2), language: "en", day: "2026-12-25", slot: 1)
        r.add(Segment(characters: 10, seconds: 2), language: "en", day: "2026-12-26", slot: 2)
        r.learn(0.2, language: "en")
        XCTAssertTrue(r.languages["en"]!.days["2026-12-25"]!.slots.isEmpty)
        let back = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r)
    }

    func testOptionsSurviveOlderRecordsAndPartialOnes() throws {
        let older = try JSONDecoder().decode(Settings.self, from: Data(#"{"theme":"office"}"#.utf8))
        XCTAssertEqual(older.test, TestOptions())
        let partial = try JSONDecoder().decode(Settings.self, from: Data(#"{"test":{"kind":"words","caps":40}}"#.utf8))
        XCTAssertEqual(partial.test.kind, "words")
        XCTAssertEqual(partial.test.caps, 40)
        XCTAssertEqual(partial.test.cursor, "block")
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(partial)), partial)
    }
}
