import Foundation
import PracticeKit

/// Counts completed loops of the current A-B range and, on the loop that
/// makes it close reading, records the range in the practice log. Counted on
/// its own rather than through `LoopCaptureModel`, which only counts when
/// speech recognition is available.
///
/// It also keeps what the player shows about the check-in: how many loops have
/// been heard, whether the range can count at all, and what happened when it
/// did. Nothing here reads settings on a timer; the player asks for a refresh
/// when something that could change the answer has happened.
@MainActor
final class PracticeTracker: ObservableObject {
    /// What happened on the loop that reached `loopsRequired`.
    enum Outcome: Equatable {
        /// New video time was credited (seconds, after overlap with what the
        /// day already held).
        case counted(seconds: Double)
        /// Valid, but every second of it was already counted today.
        case alreadyCounted
        /// Something stopped it. Fixing that later never credits this range.
        case notCounted(PracticeEligibility)
        /// The log couldn't be written, so nothing was credited.
        case saveFailed
    }

    /// Loops of one range that make it close reading. Separate from the
    /// threshold for offering to add a line, though both start at 3.
    static let loopsRequired = 3

    @Published private(set) var loops = 0
    @Published private(set) var outcome: Outcome?
    /// Whether a loop finished now would count, for the status line.
    @Published private(set) var eligibility: PracticeEligibility = .languageUnset
    /// Seconds already counted today in the video's language, when it has one.
    @Published private(set) var todaySeconds: Double = 0

    /// The current range, once A and B make one.
    private(set) var range: ClosedRange<Double>?

    private let videoID: String
    private let log: PracticeLogStore
    /// A segment whose write failed, kept so Retry doesn't need another loop.
    private var unsaved: PracticeSegment?

    init(videoID: String, log: PracticeLogStore = .shared) {
        self.videoID = videoID
        self.log = log
        refresh()
    }

    /// A or B moved, or the loop was cancelled: a new range starts from zero.
    func loopChanged(a: Double?, b: Double?) {
        loops = 0
        outcome = nil
        unsaved = nil
        if let a, let b, b > a {
            range = a...b
        } else {
            range = nil
        }
        refresh()
    }

    /// Re-reads the playlist, its audio language and the clock. Called when
    /// settings change and when the app returns to the foreground.
    func refresh(now: Date = Date()) {
        // Videos outside any playlist don't count, even if the shared default
        // has a language set.
        eligibility = PracticeRules.eligibility(
            inPlaylist: TranslationScope.isInPlaylist(videoID),
            audioLanguageTag: TranslationScope.forVideo(videoID).audioLanguage?.rawValue,
            now: now
        )
        refreshTotal(now: now)
    }

    func loopCompleted(now: Date = Date()) {
        guard let range else { return }
        loops += 1
        // Exactly once per range: further loops of the same stretch add nothing.
        guard loops == Self.loopsRequired else { return }

        // Judged now, not when the player opened, so choosing a language
        // mid-session still counts this loop.
        refresh(now: now)
        guard case .eligible(let language) = eligibility,
              let day = PracticeRules.countingDay(for: now)
        else {
            outcome = .notCounted(eligibility)
            return
        }

        record(PracticeSegment(
            day: day,
            videoID: videoID,
            language: language,
            start: range.lowerBound,
            end: range.upperBound
        ), now: now)
    }

    /// Tries again to save a range whose write failed. The range keeps the day
    /// it was finished on.
    func retrySave(now: Date = Date()) {
        guard outcome == .saveFailed, let unsaved else { return }
        record(unsaved, now: now)
    }

    private func record(_ segment: PracticeSegment, now: Date) {
        let gain = log.addedSeconds(of: segment)
        guard log.add(segment) else {
            unsaved = segment
            outcome = .saveFailed
            return
        }
        unsaved = nil
        outcome = gain > 0.001 ? .counted(seconds: gain) : .alreadyCounted
        refreshTotal(now: now)
    }

    private func refreshTotal(now: Date) {
        guard case .eligible(let language) = eligibility else {
            todaySeconds = 0
            return
        }
        todaySeconds = log.summary(for: DayKey(now)).seconds(for: language)
    }
}
