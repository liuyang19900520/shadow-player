import SwiftUI
import UIKit

/// Inline word-list editor shown below the video. Each row is a standard
/// two-line cell — the word on top, its meaning underneath — with
/// swipe-to-delete rather than a permanent delete button on every row.
struct WordListEditor: View {
    @ObservedObject var store: WordListStore
    private let scope: TranslationScope
    /// The player's slimmer style: the Meanings switch and the add button sit in
    /// the Words header, and Languages lives with the player's controls.
    private let compact: Bool
    /// Rows just added by capturing a looped line: marked, and scrolled to.
    private let highlighted: [UUID]

    @AppStorage(TranslationDefaults.enabledKey) private var showMeanings = false
    @AppStorage private var sourceRaw: String
    @AppStorage private var target: TranslationLanguage

    @FocusState private var focused: Field?
    @State private var job: TranslationJob?
    @State private var showLanguages = false
    /// The row last edited, so finishing input can return to it instead of
    /// letting the list jump to the top.
    @State private var lastEditedID: UUID?

    /// Anchor at the end of the list, used to park the list at the bottom.
    private let bottomAnchor = "wordListBottom"

    private enum Field: Hashable {
        case word(UUID)
        case meaning(UUID)

        var entryID: UUID {
            switch self {
            case .word(let id), .meaning(let id): return id
            }
        }
    }

    init(store: WordListStore, scope: TranslationScope, compact: Bool = false, highlighted: [UUID] = []) {
        self.store = store
        self.scope = scope
        self.compact = compact
        self.highlighted = highlighted
        _sourceRaw = AppStorage(wrappedValue: TranslationDefaults.unsetSource, scope.sourceKey)
        _target = AppStorage(wrappedValue: .chinese, scope.targetKey)
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if isTranslationAvailable && !compact {
                    Section {
                        translationControls
                    }
                }

                Section {
                    ForEach($store.entries) { $entry in
                        row($entry, proxy)
                    }
                    .onDelete { store.remove(atOffsets: $0) }

                    if compact {
                        Color.clear.frame(height: 1)
                            .listRowBackground(Color.clear)
                            .id(bottomAnchor)
                    } else {
                        addWordRow
                    }
                } header: {
                    if compact { compactHeader(proxy) } else { wordsHeader }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                // Finishing input translates what was just typed and keeps the
                // list where the user was working.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { finishEditing(proxy) }
                }
            }
            .sheet(isPresented: $showLanguages) {
                TranslationSettingsView(scope: scope)
            }
            .translationBackfill(job: job) { results in
                store.applyTranslations(results, for: job?.items ?? [])
                job = nil
                restoreScroll(proxy)
            }
            .onAppear { backfill() }
            .onChange(of: showMeanings) { enabled in
                if enabled { backfill() }
            }
            .onChange(of: sourceRaw) { _ in backfill() }
            .onChange(of: target) { _ in backfill() }
            // Lines added by shaking during a loop arrive without a meaning.
            .onChange(of: store.entries.count) { _ in backfill() }
            .onChange(of: focused) { field in
                if let field { lastEditedID = field.entryID }
            }
            // A captured line lands at the end of the list; show it.
            .onChange(of: highlighted) { ids in
                guard let id = ids.first, focused == nil else { return }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }

    // MARK: - Pieces

    /// The progress spinner lives here rather than in a footer: a footer that
    /// appears and disappears changes the section's height and knocks the list
    /// out of position.
    private var wordsHeader: some View {
        HStack {
            Text("Words")
            Spacer()
            if job != nil {
                ProgressView().controlSize(.mini)
            }
        }
    }

    private func compactHeader(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 10) {
            Text("Words")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Text("\(store.entries.filter { !$0.trimmedText.isEmpty }.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            if job != nil {
                ProgressView().controlSize(.mini)
            }
            Spacer()
            if isTranslationAvailable {
                Toggle("Meanings", isOn: $showMeanings)
                    .font(.subheadline)
                    .fixedSize()
            }
            Button {
                let id = store.addEmpty()
                lastEditedID = id
                focused = .word(id)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .disabled(hasBlankRow)
            .accessibilityLabel("Add word")
        }
        .textCase(nil)
        .padding(.vertical, -4)
    }

    /// Settings-style rows rather than a compact header control: a full-width
    /// row gives the switch a large hit target and reads like the Settings app.
    /// Languages stays visible with meanings off, because adding a looped line
    /// needs the audio language too.
    @ViewBuilder
    private var translationControls: some View {
        Toggle("Show meanings", isOn: $showMeanings)

        Button {
            showLanguages = true
        } label: {
            HStack {
                Text("Languages")
                    .foregroundStyle(.primary)
                Spacer()
                Text(translationPairSummary(sourceRaw: sourceRaw, target: target))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// Both fields wrap, so a long phrase or meaning is shown in full and the
    /// row grows to fit — the way Reminders shows a long title — rather than
    /// being cut off at the edge.
    private func row(_ entry: Binding<WordEntry>, _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Word", text: wrappingLine(
                get: { entry.wrappedValue.text },
                set: { entry.wrappedValue.setText($0) },
                onReturn: { finishEditing(proxy) }
            ), axis: .vertical)
                .font(.body)
                .foregroundStyle(highlighted.contains(entry.wrappedValue.id)
                                 ? Color(red: 0.42, green: 0.88, blue: 0.76) : Color.primary)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused, equals: .word(entry.wrappedValue.id))

            if highlighted.contains(entry.wrappedValue.id) {
                Label("Added", systemImage: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.42, green: 0.88, blue: 0.76))
            }

            if showMeanings && isTranslationAvailable {
                // The placeholder names the language the meaning will be in.
                TextField(target.label, text: wrappingLine(
                    get: { entry.wrappedValue.translation ?? "" },
                    set: { entry.wrappedValue.setMeaning($0) },
                    onReturn: { finishEditing(proxy) }
                ), axis: .vertical)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused, equals: .meaning(entry.wrappedValue.id))
            }
        }
        .padding(.vertical, 2)
    }

    /// Text for a field that wraps onto several lines but holds a single line
    /// of text. A wrapping field turns Return into a line break, so a Return
    /// on its own finishes editing instead — the key is labelled Done — and
    /// line breaks pasted in become spaces.
    private func wrappingLine(
        get: @escaping () -> String,
        set: @escaping (String) -> Void,
        onReturn: @escaping () -> Void
    ) -> Binding<String> {
        Binding(get: get) { newValue in
            guard newValue.contains(where: \.isNewline) else {
                set(newValue)
                return
            }
            if newValue.filter({ !$0.isNewline }) == get() {
                // Only a line break was added: Return was pressed.
                DispatchQueue.main.async(execute: onReturn)
            } else {
                set(newValue.split(whereSeparator: \.isNewline).joined(separator: " "))
            }
        }
    }

    /// One blank row at a time — a second tap would only leave stray empty
    /// entries behind, so the button stays disabled until this one is filled in.
    private var hasBlankRow: Bool {
        store.entries.contains { $0.trimmedText.isEmpty }
    }

    private var addWordRow: some View {
        Button {
            let id = store.addEmpty()
            lastEditedID = id
            focused = .word(id)
        } label: {
            Label("Add word", systemImage: "plus")
        }
        .disabled(hasBlankRow)
        .id(bottomAnchor)
    }

    // MARK: - Editing

    private func finishEditing(_ proxy: ScrollViewProxy) {
        focused = nil
        backfill()
        restoreScroll(proxy)
    }

    /// Put the row the user was editing back in view once the keyboard has gone.
    /// Editing the last row parks the list at the bottom, which is where a
    /// freshly added word lives.
    private func restoreScroll(_ proxy: ScrollViewProxy) {
        guard let id = lastEditedID else { return }
        let editingLast = store.entries.last?.id == id
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.2)) {
                if editingLast {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                } else {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    // MARK: - Translation

    /// Translate every row that has a word but no meaning yet.
    private func backfill() {
        // Deliberately not guarded on "a job is already running": the task can
        // be cancelled when the view updates, and a run that never reports back
        // would then lock out every later attempt. Re-issuing is harmless —
        // meanings are only filled into rows that still lack one.
        guard showMeanings, isTranslationAvailable else { return }
        let items = store.untranslated
        guard !items.isEmpty else { return }
        job = TranslationJob(
            items: items,
            sourceIdentifier: sourceRaw.isEmpty ? nil : sourceRaw,
            targetIdentifier: target.rawValue
        )
    }
}
