import Foundation

/// Whether a loop finished now would count toward the check-in, and if not,
/// the first thing in the way. Shown before the third loop so the user can fix
/// it in time, and used again when the third loop finishes.
public enum PracticeEligibility: Equatable, Sendable {
    case eligible(PracticeLanguage)
    /// The video isn't in a playlist, so it has no language to count under.
    case notInPlaylist
    /// Its playlist has no audio language yet.
    case languageUnset
    /// The audio language is one the check-in doesn't track.
    case languageNotTracked
    /// Outside the counting hours.
    case outsideHours

    public var isEligible: Bool {
        if case .eligible = self { return true }
        return false
    }
}

extension PracticeRules {
    /// The first problem, in the order the user can act on it: playlist, then
    /// audio language, then time of day.
    /// - Parameter audioLanguageTag: The playlist's audio language as a BCP-47
    ///   tag, or nil when none has been chosen.
    public static func eligibility(
        inPlaylist: Bool,
        audioLanguageTag: String?,
        now: Date,
        calendar: Calendar = .current
    ) -> PracticeEligibility {
        guard inPlaylist else { return .notInPlaylist }
        guard let tag = audioLanguageTag, !tag.isEmpty else { return .languageUnset }
        guard let language = PracticeLanguage(rawValue: tag) else { return .languageNotTracked }
        guard countingDay(for: now, calendar: calendar) != nil else { return .outsideHours }
        return .eligible(language)
    }

    /// Seconds a new segment adds to its day and language: the covered total
    /// with it, minus the total without it. A stretch already covered adds 0;
    /// one that half overlaps adds only the new half.
    public static func addedSeconds(of segment: PracticeSegment, to existing: [PracticeSegment]) -> Double {
        let sameDay = existing.filter { $0.day == segment.day && $0.language == segment.language }
        return coveredSeconds(sameDay + [segment]) - coveredSeconds(sameDay)
    }
}
