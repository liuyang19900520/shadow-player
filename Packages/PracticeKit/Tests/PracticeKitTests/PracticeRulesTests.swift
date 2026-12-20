import XCTest
@testable import PracticeKit

private let today = DayKey(year: 2026, month: 10, day: 19)

private func segment(_ start: Double, _ end: Double, video: String = "v1",
                     _ language: PracticeLanguage = .english, day: DayKey = today) -> PracticeSegment {
    PracticeSegment(day: day, videoID: video, language: language, start: start, end: end)
}

final class PracticeRulesTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    private func date(hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: hour, minute: minute))!
    }

    // MARK: - Covered time

    func testOverlappingLoopsCountOnce() {
        // 3:30–3:45, 3:45–4:10, then 3:40–3:50 again: 3:30–4:10 = 40s.
        let segments = [segment(210, 225), segment(225, 250), segment(220, 230)]
        XCTAssertEqual(PracticeRules.coveredSeconds(segments), 40, accuracy: 0.001)
    }

    func testGapsAreNotFilled() {
        let segments = [segment(210, 225), segment(230, 245)]
        XCTAssertEqual(PracticeRules.coveredSeconds(segments), 30, accuracy: 0.001)
    }

    func testDifferentVideosDoNotOverlap() {
        let segments = [segment(0, 60, video: "a"), segment(0, 60, video: "b")]
        XCTAssertEqual(PracticeRules.coveredSeconds(segments), 120, accuracy: 0.001)
    }

    func testContainedLoopAddsNothing() {
        let segments = [segment(100, 200), segment(120, 150)]
        XCTAssertEqual(PracticeRules.coveredSeconds(segments), 100, accuracy: 0.001)
    }

    func testEmptyOrBackwardsSegmentsCountZero() {
        XCTAssertEqual(PracticeRules.coveredSeconds([]), 0)
        XCTAssertEqual(PracticeRules.coveredSeconds([segment(50, 40)]), 0)
    }

    // MARK: - Days

    func testEachDayStandsAlone() {
        let yesterday = today.adding(days: -1, calendar: calendar)
        let summaries = PracticeRules.summaries([
            segment(0, 600, day: yesterday),
            segment(0, 600, day: today),
            segment(0, 300, video: "j", .japanese, day: today),
        ])
        XCTAssertEqual(summaries[yesterday], DaySummary(english: 600))
        XCTAssertEqual(summaries[today], DaySummary(english: 600, japanese: 300))
    }

    func testFiveMinutesCompletesALanguage() {
        XCTAssertTrue(DaySummary(english: 300).isComplete(.english))
        XCTAssertFalse(DaySummary(english: 299).isComplete(.english))
        XCTAssertFalse(DaySummary(english: 300).isComplete(.japanese))
    }

    func testCountingHours() {
        XCTAssertNil(PracticeRules.countingDay(for: date(hour: 4, minute: 59), calendar: calendar))
        XCTAssertEqual(PracticeRules.countingDay(for: date(hour: 5), calendar: calendar), today)
        XCTAssertEqual(PracticeRules.countingDay(for: date(hour: 22, minute: 59), calendar: calendar), today)
        XCTAssertNil(PracticeRules.countingDay(for: date(hour: 23), calendar: calendar))
    }

    func testDayKeyArithmeticCrossesMonths() {
        let oct1 = DayKey(year: 2026, month: 10, day: 1)
        XCTAssertEqual(oct1.adding(days: -1, calendar: calendar), DayKey(year: 2026, month: 9, day: 30))
        XCTAssertLessThan(DayKey(year: 2026, month: 9, day: 30), oct1)
        XCTAssertEqual(oct1.description, "2026-10-01")
    }

    func testDayKeyCodableRoundTrips() throws {
        let day = DayKey(year: 2026, month: 1, day: 9)
        let data = try JSONEncoder().encode(day)
        XCTAssertEqual(try JSONDecoder().decode(DayKey.self, from: data), day)
    }

    // MARK: - Marks

    func testMarks() {
        let since = DayKey(year: 2026, month: 10, day: 5)
        let past = DayKey(year: 2026, month: 10, day: 10)
        func mark(_ day: DayKey, _ summary: DaySummary?) -> DayMark {
            PracticeRules.mark(for: day, today: today, trackingSince: since, summary: summary)
        }

        XCTAssertEqual(mark(DayKey(year: 2026, month: 10, day: 4), nil), .blank)
        XCTAssertEqual(mark(DayKey(year: 2026, month: 10, day: 20), nil), .upcoming)
        XCTAssertEqual(mark(past, nil), .missed)
        XCTAssertEqual(mark(past, DaySummary(english: 299, japanese: 299)), .missed)
        XCTAssertEqual(mark(past, DaySummary(english: 300)), .progress(english: true, japanese: false))
        XCTAssertEqual(mark(past, DaySummary(english: 300, japanese: 300)), .progress(english: true, japanese: true))
        // Today is never missed while it is still going.
        XCTAssertEqual(mark(today, nil), .progress(english: false, japanese: false))
        // The tracking-since day itself is included, not blank.
        XCTAssertEqual(mark(since, nil), .missed)
    }

    // MARK: - Languages

    func testLanguagesOnTheSameVideoDoNotMix() {
        // Shouldn't happen in the app (one video has one tracked language),
        // but the rule itself must still keep each language's union separate.
        let segments = [
            segment(0, 60, video: "v1", .english),
            segment(30, 90, video: "v1", .japanese),
        ]
        let summary = PracticeRules.summaries(segments)[today]
        XCTAssertEqual(summary, DaySummary(english: 60, japanese: 60))
    }

    func testDaysWithNoSegmentsHaveNoSummary() {
        XCTAssertTrue(PracticeRules.summaries([]).isEmpty)
        XCTAssertNil(PracticeRules.summaries([segment(0, 10)])[today.adding(days: 1)])
    }
}

// MARK: - Eligibility and net gain

final class EligibilityTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    private func date(hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: hour, minute: minute))!
    }

    private func eligibility(inPlaylist: Bool = true, tag: String? = "ja", hour: Int = 12, minute: Int = 0) -> PracticeEligibility {
        PracticeRules.eligibility(inPlaylist: inPlaylist, audioLanguageTag: tag,
                                  now: date(hour: hour, minute: minute), calendar: calendar)
    }

    func testEligibleWhenEverythingIsInPlace() {
        XCTAssertEqual(eligibility(), .eligible(.japanese))
        XCTAssertEqual(eligibility(tag: "en"), .eligible(.english))
    }

    func testFirstProblemIsReportedInOrder() {
        // Everything wrong at once: playlist first, then language, then hours.
        XCTAssertEqual(eligibility(inPlaylist: false, tag: nil, hour: 3), .notInPlaylist)
        XCTAssertEqual(eligibility(tag: nil, hour: 3), .languageUnset)
        XCTAssertEqual(eligibility(tag: "ko", hour: 3), .languageNotTracked)
        XCTAssertEqual(eligibility(hour: 3), .outsideHours)
    }

    func testEmptyTagCountsAsUnset() {
        XCTAssertEqual(eligibility(tag: ""), .languageUnset)
    }

    func testCountingHourBoundaries() {
        XCTAssertEqual(eligibility(hour: 4, minute: 59), .outsideHours)
        XCTAssertEqual(eligibility(hour: 5, minute: 0), .eligible(.japanese))
        XCTAssertEqual(eligibility(hour: 22, minute: 59), .eligible(.japanese))
        XCTAssertEqual(eligibility(hour: 23, minute: 0), .outsideHours)
    }

    // MARK: Net gain

    func testRepeatingACoveredStretchAddsNothing() {
        let existing = [segment(42, 46)]
        XCTAssertEqual(PracticeRules.addedSeconds(of: segment(42, 46), to: existing), 0)
        XCTAssertEqual(PracticeRules.addedSeconds(of: segment(43, 45), to: existing), 0)
    }

    func testPartialOverlapAddsOnlyTheNewPart() {
        // The design's example: [42,46] already counted, new [44,48] adds 2s.
        XCTAssertEqual(PracticeRules.addedSeconds(of: segment(44, 48), to: [segment(42, 46)]), 2)
    }

    func testFreshStretchAddsItsFullLength() {
        XCTAssertEqual(PracticeRules.addedSeconds(of: segment(42, 46), to: []), 4)
    }

    func testGainIsPerVideoDayAndLanguage() {
        let existing = [
            segment(42, 46, video: "other"),
            segment(42, 46, .japanese),
            segment(42, 46, day: today.adding(days: -1)),
        ]
        XCTAssertEqual(PracticeRules.addedSeconds(of: segment(42, 46), to: existing), 4)
    }
}
