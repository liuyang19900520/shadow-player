import Foundation
import PracticeKit

/// Every close-reading segment ever recorded, persisted as one JSON file in
/// Application Support. Shared, so the player writes to the same log the home
/// screen and calendar read.
final class PracticeLogStore: ObservableObject {
    static let shared = PracticeLogStore()

    @Published private(set) var segments: [PracticeSegment] = []
    /// Each day's totals, rebuilt whenever a segment is added.
    @Published private(set) var summaries: [DayKey: DaySummary] = [:]

    /// The first day the check-in existed on this phone. Earlier days are
    /// left blank rather than marked missed.
    let trackingSince: DayKey

    private static let trackingSinceKey = "practiceTrackingSince"

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("practice-log.json")
    }()

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.trackingSinceKey),
           let stored = try? JSONDecoder().decode(DayKey.self, from: data) {
            trackingSince = stored
        } else {
            trackingSince = DayKey(Date())
            defaults.set(try? JSONEncoder().encode(trackingSince), forKey: Self.trackingSinceKey)
        }

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([PracticeSegment].self, from: data) {
            segments = decoded
        }
        summaries = PracticeRules.summaries(segments)
    }

    /// Records a segment. The log is written to disk first and published only
    /// once that worked, so the screen never shows credit that a relaunch would
    /// lose. Returns false, and changes nothing, when the write fails.
    @discardableResult
    func add(_ segment: PracticeSegment) -> Bool {
        let updated = segments + [segment]
        guard let data = try? JSONEncoder().encode(updated),
              (try? data.write(to: fileURL, options: .atomic)) != nil else { return false }
        segments = updated
        summaries = PracticeRules.summaries(updated)
        return true
    }

    /// Seconds `segment` would add to its day and language right now.
    func addedSeconds(of segment: PracticeSegment) -> Double {
        PracticeRules.addedSeconds(of: segment, to: segments)
    }

    func summary(for day: DayKey) -> DaySummary {
        summaries[day] ?? DaySummary()
    }

    func mark(for day: DayKey, today: DayKey = DayKey(Date())) -> DayMark {
        PracticeRules.mark(for: day, today: today, trackingSince: trackingSince, summary: summaries[day])
    }
}

extension PracticeLanguage {
    /// The check-in language for a playlist's audio language, or nil for the
    /// languages it doesn't track.
    init?(_ language: TranslationLanguage?) {
        switch language {
        case .english: self = .english
        case .japanese: self = .japanese
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .english: return "English"
        case .japanese: return "日本語"
        }
    }
}
