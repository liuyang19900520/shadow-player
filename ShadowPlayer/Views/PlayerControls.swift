import SwiftUI
import PracticeKit

/// Colours of the portrait player, shared by its pieces.
enum PlayerPalette {
    static let background = Color(red: 0.043, green: 0.051, blue: 0.067)   // #0B0D11
    static let card = Color(red: 0.098, green: 0.110, blue: 0.133)         // #191C22
    static let text = Color(red: 0.965, green: 0.969, blue: 0.984)         // #F6F7FB
    static let secondary = Color(red: 0.647, green: 0.671, blue: 0.714)    // #A5ABB6
    static let divider = Color(red: 0.161, green: 0.173, blue: 0.200)      // #292C33
    static let action = Color(red: 0.486, green: 0.718, blue: 1.0)         // #7CB7FF
    static let a = ABScrubber.aColor                                       // #6CE0C2
    static let b = ABScrubber.bColor                                       // #FFBD78
}

// MARK: - Time text

/// "m:ss" for an A or B point. Two points in the same second get a decimal so
/// they can be told apart.
func endpointText(_ time: Double, near other: Double) -> String {
    let plain = formatTime(time)
    guard plain == formatTime(other) else { return plain }
    return plain + String(format: ".%d", Int((time - time.rounded(.down)) * 10))
}

/// Length of a stretch: "4s" under a minute, "m:ss" above. Sub-second stretches
/// show milliseconds rather than a misleading "0s".
func spanText(_ seconds: Double) -> String {
    if seconds < 1 { return "\(Int((seconds * 1000).rounded())) ms" }
    if seconds < 60 { return "\(Int(seconds.rounded()))s" }
    return formatTime(seconds)
}

// MARK: - Loop status

/// One line under the word list: how the loop is going on the left, and on the
/// right either the language and today's total or what is stopping the loop
/// from counting.
struct LoopStatusRow: View {
    let pointA: Double?
    let pointB: Double?
    @ObservedObject var practice: PracticeTracker
    let onChooseLanguage: () -> Void
    let onExplain: (String) -> Void
    let onResetLoop: () -> Void

    private var isLooping: Bool { pointA != nil && pointB != nil }

    var body: some View {
        HStack(spacing: 10) {
            leading
            Spacer(minLength: 8)
            trailing
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 34)
    }

    // MARK: Left

    @ViewBuilder
    private var leading: some View {
        if pointA == nil {
            plain("Set A to start")
        } else if pointB == nil {
            plain("Set B after A")
        } else if let outcome = practice.outcome {
            switch outcome {
            case .counted(let seconds):
                result("checkmark.circle.fill", PlayerPalette.a,
                       seconds < 1 ? "+<1s today" : "+\(Int(seconds.rounded()))s today")
            case .alreadyCounted:
                result("checkmark.circle", PlayerPalette.secondary, "Already counted")
            case .notCounted:
                result("exclamationmark.circle", PlayerPalette.b, "Not counted")
            case .saveFailed:
                result("exclamationmark.triangle.fill", PlayerPalette.b, "Couldn’t save")
            }
        } else {
            let done = min(practice.loops, PracticeTracker.loopsRequired)
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<PracticeTracker.loopsRequired, id: \.self) { i in
                        Circle()
                            .fill(i < done ? PlayerPalette.a : PlayerPalette.divider)
                            .frame(width: 7, height: 7)
                    }
                }
                .accessibilityHidden(true)
                Text("\(done) of \(PracticeTracker.loopsRequired) loops")
                    .foregroundStyle(PlayerPalette.text)
                if let a = pointA, let b = pointB, b > a {
                    Text("· \(spanText(b - a))")
                        .foregroundStyle(PlayerPalette.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Completed \(done) of \(PracticeTracker.loopsRequired) loops")
        }
    }

    private func plain(_ text: String) -> some View {
        Label(text, systemImage: "repeat")
            .foregroundStyle(PlayerPalette.text)
    }

    private func result(_ icon: String, _ tint: Color, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .foregroundStyle(tint)
    }

    // MARK: Right

    @ViewBuilder
    private var trailing: some View {
        switch practice.outcome {
        case .some(.saveFailed):
            action("Retry") { practice.retrySave() }
        case .some(.notCounted):
            // It can't be credited afterwards, so the way forward is a new range.
            action("Reset A–B", systemImage: "arrow.counterclockwise", onResetLoop)
        default:
            eligibilityView
        }
    }

    @ViewBuilder
    private var eligibilityView: some View {
        switch practice.eligibility {
        case .eligible(let language):
            Button(action: onChooseLanguage) {
                HStack(spacing: 4) {
                    Text("\(language.label) · \(formatTime(practice.todaySeconds))")
                        .monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                }
                .foregroundStyle(PlayerPalette.secondary)
            }
            .accessibilityLabel("\(language.label), \(formatTime(practice.todaySeconds)) practised today. Languages")
        case .notInPlaylist:
            action("Add to playlist") {
                onExplain("Only videos in a playlist count toward the check-in. Add this video to a playlist from the home screen, then set the playlist's audio language to English or 日本語. You can still add lines to your words either way.")
            }
        case .languageUnset:
            action("Set audio language", onChooseLanguage)
        case .languageNotTracked:
            action("Language not tracked") {
                onExplain("The check-in tracks English and 日本語 only. You can still loop this video and add lines to your words.")
            }
        case .outsideHours:
            action("Outside hours") {
                onExplain("A loop counts toward the check-in when its third play finishes between 5:00 and 23:00 on your clock. Looping and adding words work at any hour.")
            }
        }
    }

    private func action(_ title: String, systemImage: String? = nil, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
                Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }
            .foregroundStyle(PlayerPalette.action)
        }
    }
}

// MARK: - Capture bar

/// Offers to add what was heard in the loop. It has its own place above the
/// loop status instead of floating over the word list, and it stays for as
/// long as the shake does: leaving it to fade made the button vanish while
/// the gesture still worked.
struct CaptureBar: View {
    let pending: LoopCaptureModel.Pending
    let prompt: LoopCaptureModel.Prompt
    let onAdd: () -> Void
    let onChooseLanguage: () -> Void

    @State private var expanded = false

    private var added: Bool {
        if case .added = prompt { return true }
        return false
    }

    var body: some View {
        Group {
            if added {
                bar {
                    Label(addedText, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PlayerPalette.a)
                    Spacer()
                }
            } else {
                switch pending {
                case .none:
                    EmptyView()
                case .needsLanguage:
                    bar {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Choose the audio language")
                                .font(.subheadline.weight(.semibold))
                            Text("Needed to add looped lines to your words")
                                .font(.caption)
                                .foregroundStyle(PlayerPalette.secondary)
                        }
                        Spacer(minLength: 8)
                        addButton("Choose", onChooseLanguage)
                    }
                case .ready(let lines):
                    bar {
                        VStack(alignment: .leading, spacing: 4) {
                            if expanded {
                                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                    Text(line).font(.subheadline.weight(.semibold))
                                }
                            } else {
                                Text(lines.joined(separator: "  "))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                            }
                            Label("Shake to add", systemImage: "iphone.radiowaves.left.and.right")
                                .font(.caption)
                                .foregroundStyle(PlayerPalette.action)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } }
                        .accessibilityHint(expanded ? "Collapse" : "Show the whole line")
                        Spacer(minLength: 8)
                        addButton(lines.count > 1 ? "Add \(lines.count)" : "Add", onAdd, systemImage: "plus")
                    }
                    .onChange(of: lines) { _ in expanded = false }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: pending)
    }

    private var addedText: String {
        if case .added(let count) = prompt, count > 1 { return "Added \(count) lines to your words" }
        return "Added to your words"
    }

    private func bar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10, content: content)
            .foregroundStyle(PlayerPalette.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 70)
            .background(Color(red: 0.086, green: 0.137, blue: 0.220),
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .accessibilityElement(children: .contain)
    }

    private func addButton(_ title: String, _ run: @escaping () -> Void, systemImage: String? = nil) -> some View {
        Button(action: run) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage).font(.subheadline.weight(.bold)) }
                Text(title).font(.headline)
            }
            .foregroundStyle(Color(red: 0.043, green: 0.051, blue: 0.067))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(PlayerPalette.action, in: Capsule())
        }
    }
}
