import SwiftUI
import UIKit
import Combine

/// Playback screen: video + scrubber (with A/B markers) + transport controls + A/B/C loop buttons.
struct PlayerView: View {
    let video: PickedVideo
    /// Called when playback starts (used to update the recent list).
    var onStart: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = PlayerViewModel()
    @StateObject private var words: WordListStore
    @StateObject private var capture: LoopCaptureModel
    @StateObject private var practice: PracticeTracker
    @State private var showCaptureLanguages = false
    @State private var isFullscreen = false
    @State private var keyboardVisible = false
    @State private var showSpeedOptions = false
    /// Where the scrubber is being dragged to, or nil when it isn't. The thumb
    /// is hidden mid-drag, so this drives the time read-out instead.
    @State private var scrubTime: Double?
    /// Explains why something isn't counted; shown as an alert.
    @State private var infoMessage: String?
    @Environment(\.scenePhase) private var scenePhase

    init(video: PickedVideo, onStart: @escaping () -> Void = {}) {
        self.video = video
        self.onStart = onStart
        _words = StateObject(wrappedValue: WordListStore(videoID: video.id))
        _capture = StateObject(wrappedValue: LoopCaptureModel(
            videoID: video.id,
            scope: TranslationScope.forVideo(video.id)
        ))
        _practice = StateObject(wrappedValue: PracticeTracker(videoID: video.id))
    }

    var body: some View {
        Group {
            if isFullscreen {
                fullscreenLayout
            } else {
                portraitLayout
            }
        }
        // The custom back button replaces the system one in both orientations.
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(isFullscreen)
        .onAppear {
            vm.load(video: video)
            onStart()
        }
        .onDisappear {
            vm.cleanup()
            capture.stop()
            Orientation.set(.portrait) // restore portrait when leaving the player
        }
        // Only used to hide the A-B row while typing; the list handles the
        // keyboard itself, so the height is no longer needed.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboardVisible = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboardVisible = false }
        }
        // Loop capture and check-in: count loops, restart on a new range,
        // add on a shake.
        .onReceive(vm.loopCompleted) {
            capture.loopCompleted()
            practice.loopCompleted()
        }
        .onChange(of: vm.pointA) { _ in loopRangeChanged() }
        .onChange(of: vm.pointB) { _ in loopRangeChanged() }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
            // While typing, a shake belongs to the system's undo.
            guard !keyboardVisible else { return }
            capture.capture(into: words)
        }
        // Posted on whichever thread wrote the setting; the model lives on main.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)) { _ in
            capture.languageMayHaveChanged()
            practice.refresh()
        }
        // The counting hours and a playlist change can pass while the app is away.
        .onChange(of: scenePhase) { phase in
            if phase == .active { practice.refresh() }
        }
        .alert("Check-in", isPresented: Binding(
            get: { infoMessage != nil },
            set: { if !$0 { infoMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoMessage ?? "")
        }
        .sheet(isPresented: $showCaptureLanguages) {
            TranslationSettingsView(scope: TranslationScope.forVideo(video.id))
        }
    }

    // MARK: - Portrait: nav / video / transport / words / capture + status / A-B

    private var portraitLayout: some View {
        // The word list is the root view, so it alone absorbs the keyboard: its
        // content shrinks from the bottom while the header pinned above it — the
        // menu bar and the video — stays exactly where it is. Nesting the video
        // in a VStack instead lets an ancestor's keyboard avoidance shift it.
        WordListEditor(
            store: words,
            scope: TranslationScope.forVideo(video.id),
            compact: true,
            highlighted: capture.justAdded
        )
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    portraitNavBar
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)

                    PlayerLayerView(player: vm.player)
                        .frame(maxWidth: .infinity)
                        .frame(height: UIScreen.main.bounds.width * 9.0 / 16.0) // fixed 16:9 — never resizes with the keyboard
                        .background(Color.black)
                        .clipped()

                    // The transport stays under the picture the whole time, so
                    // pausing is one tap and no subtitle is ever covered. While
                    // typing it folds away to leave the list room.
                    if !keyboardVisible {
                        transportBlock
                            .padding(.horizontal, 19)
                            .padding(.top, 6)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    }
                }
                .background(PlayerPalette.background)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The loop controls stay at the bottom, where they have always
                // been; hidden while typing to free up room.
                if !keyboardVisible {
                    VStack(spacing: 8) {
                        CaptureBar(
                            pending: capture.pending,
                            prompt: capture.prompt,
                            onAdd: { capture.capture(into: words) },
                            onChooseLanguage: { showCaptureLanguages = true }
                        )
                        LoopStatusRow(
                            pointA: vm.pointA,
                            pointB: vm.pointB,
                            practice: practice,
                            onChooseLanguage: { showCaptureLanguages = true },
                            onExplain: { infoMessage = $0 },
                            onResetLoop: { vm.cancelAB() }
                        )
                        SegmentTrack(a: vm.pointA, b: vm.pointB, currentTime: vm.currentTime)
                        LoopButtons(
                            pointA: vm.pointA,
                            pointB: vm.pointB,
                            setA: { vm.setPointA() },
                            setB: { vm.setPointB() },
                            clear: { vm.cancelAB() }
                        )
                    }
                    .padding(.horizontal, 17)
                    .padding(.top, 6)
                    .padding(.bottom, 10)
                    .background(PlayerPalette.background)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .background(PlayerPalette.background.ignoresSafeArea())
    }

    private var portraitNavBar: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back")

            Text(VideoTitleStore.shared.displayName(for: video.id) ?? "Video")
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)

            Button { toggleFullscreen() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Full screen")
        }
        .foregroundStyle(PlayerPalette.text)
    }

    /// Progress, then speed / back 3 / play / forward 3 / languages.
    private var transportBlock: some View {
        VStack(spacing: 4) {
            scrubberBar

            HStack(spacing: 0) {
                speedMenu(portrait: true)
                Spacer(minLength: 4)
                SeekButton(
                    systemImage: "gobackward", badge: "3", label: "Back 3 seconds",
                    onTap: { vm.seekBy(-vm.seekStep) },
                    onHold: { holding in holding ? vm.startScan(forward: false) : vm.stopScan() }
                )
                Button {
                    vm.playPause()
                } label: {
                    Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 48, height: 48)
                        .background(Color.white, in: Circle())
                }
                .padding(.horizontal, 6)
                .accessibilityLabel(vm.isPlaying ? "Pause" : "Play")
                SeekButton(
                    systemImage: "goforward", badge: "3", label: "Forward 3 seconds",
                    onTap: { vm.seekBy(vm.seekStep) },
                    onHold: { holding in holding ? vm.startScan(forward: true) : vm.stopScan() }
                )
                Spacer(minLength: 4)
                Button { showCaptureLanguages = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 20))
                        .foregroundStyle(PlayerPalette.text)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Languages")
            }
        }
    }

    private var scrubberBar: some View {
        VStack(spacing: 0) {
            ABScrubber(
                currentTime: vm.currentTime,
                duration: vm.duration,
                pointA: vm.pointA,
                pointB: vm.pointB,
                onSeek: { vm.seek(to: $0) },
                onScrubbing: { scrubTime = $0 }
            )
            HStack {
                Text(formatTime(scrubTime ?? vm.currentTime))
                    .foregroundStyle(scrubTime == nil ? PlayerPalette.secondary : PlayerPalette.action)
                Spacer()
                if let a = vm.pointA, let b = vm.pointB, b > a {
                    Label(spanText(b - a), systemImage: "repeat")
                        .foregroundStyle(PlayerPalette.secondary)
                }
                Spacer()
                Text(formatTime(vm.duration))
                    .foregroundStyle(PlayerPalette.secondary)
            }
            .font(.caption.monospacedDigit())
        }
    }

    // MARK: - Fullscreen (landscape): immersive video with overlaid controls

    private var fullscreenLayout: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerLayerView(player: vm.player)
                .ignoresSafeArea()

            VStack {
                topMenuBar
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            landscapeControls

            VStack {
                Spacer()
                captureBanner
                    .frame(maxWidth: 440)
                    .padding(.bottom, 70) // clear of the scrubber
            }
        }
    }

    private func loopRangeChanged() {
        capture.loopChanged(a: vm.pointA, b: vm.pointB, asset: vm.player.currentItem?.asset)
        practice.loopChanged(a: vm.pointA, b: vm.pointB)
    }

    private var captureBanner: some View {
        LoopCaptureBanner(
            prompt: capture.prompt,
            onAdd: { capture.capture(into: words) },
            onChooseLanguage: { showCaptureLanguages = true }
        )
        .animation(.easeOut(duration: 0.25), value: capture.prompt)
    }

    private var topMenuBar: some View {
        HStack(spacing: 12) {
            backButton
            speedMenu
            Spacer()
            fullscreenButton
        }
    }

    private var backButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .padding(10)
                .background(Color.black.opacity(0.45), in: Circle())
        }
    }

    /// A confirmation dialog rather than a Menu: the player rebuilds its body
    /// five times a second to move the scrubber, which keeps re-anchoring a
    /// Menu's pop-up and makes its items nearly impossible to hit. A dialog is
    /// driven by state, so it stays put while the body underneath churns.
    private var speedMenu: some View { speedMenu(portrait: false) }

    private func speedMenu(portrait: Bool) -> some View {
        Button {
            showSpeedOptions = true
        } label: {
            Text(rateText(vm.playbackRate))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(portrait
                                 ? PlayerPalette.action
                                 : (vm.playbackRate == 1.0 ? Color.white : Color.accentColor))
                .padding(.horizontal, 12)
                .frame(minHeight: portrait ? 44 : 0)
                .padding(.vertical, portrait ? 0 : 9)
                .background(portrait ? PlayerPalette.action.opacity(0.14) : Color.black.opacity(0.45),
                            in: Capsule())
        }
        .accessibilityLabel("Playback speed \(rateText(vm.playbackRate))")
        .confirmationDialog(
            "Playback speed",
            isPresented: $showSpeedOptions,
            titleVisibility: .visible
        ) {
            ForEach(vm.rateOptions, id: \.self) { rate in
                Button(rate == vm.playbackRate ? "\(rateText(rate))  ✓" : rateText(rate)) {
                    vm.setRate(rate)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func rateText(_ rate: Float) -> String {
        String(format: "%.1f×", rate)
    }

    private var fullscreenButton: some View {
        Button {
            toggleFullscreen()
        } label: {
            Image(systemName: isFullscreen
                  ? "arrow.down.right.and.arrow.up.left"
                  : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .padding(10)
                .background(Color.black.opacity(0.45), in: Circle())
        }
    }

    private func toggleFullscreen() {
        isFullscreen.toggle()
        Orientation.set(isFullscreen ? .landscape : .portrait)
    }

    // MARK: - Landscape layout: scrubber pinned to bottom, controls on the right, video/subtitles in the middle

    private var landscapeControls: some View {
        ZStack {
            // Right-side vertical control panel (vertically centered)
            HStack {
                Spacer()
                VStack(spacing: 12) {
                    if vm.isLooping {
                        Label("A-B Loop", systemImage: "repeat")
                            .font(.caption2)
                            .foregroundStyle(.tint)
                    }

                    HStack(spacing: 12) {
                        SeekButton(
                            systemImage: "backward.fill",
                            compact: true,
                            onTap: { vm.seekBy(-vm.seekStep) },
                            onHold: { holding in holding ? vm.startScan(forward: false) : vm.stopScan() }
                        )
                        Button {
                            vm.playPause()
                        } label: {
                            Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 30))
                                .frame(width: 44, height: 44)
                        }
                        SeekButton(
                            systemImage: "forward.fill",
                            compact: true,
                            onTap: { vm.seekBy(vm.seekStep) },
                            onHold: { holding in holding ? vm.startScan(forward: true) : vm.stopScan() }
                        )
                    }
                    .foregroundStyle(.white)

                    abColumn
                }
                .frame(width: 180)
                .padding(.vertical, 14)
                .padding(.horizontal, 12)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.trailing, 16)

            // Slim scrubber at the bottom
            VStack {
                Spacer()
                VStack(spacing: 4) {
                    ABScrubber(
                        currentTime: vm.currentTime,
                        duration: vm.duration,
                        pointA: vm.pointA,
                        pointB: vm.pointB,
                        onSeek: { vm.seek(to: $0) }
                    )
                    HStack {
                        Text(formatTime(vm.currentTime))
                        Spacer()
                        Text(formatTime(vm.duration))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
    }

    /// Landscape: three buttons in a column (right-side panel).
    private var abColumn: some View {
        VStack(spacing: 10) { abButtons }
    }

    @ViewBuilder
    private var abButtons: some View {
        ABButton(
            title: "Set A",
            systemImage: "a.circle.fill",
            tint: .green,
            isActive: vm.pointA != nil
        ) {
            vm.setPointA()
        }

        ABButton(
            title: "Set B",
            systemImage: "b.circle.fill",
            tint: .orange,
            isActive: vm.pointB != nil,
            isDisabled: vm.pointA == nil
        ) {
            vm.setPointB()
        }

        ABButton(
            title: "Cancel",
            systemImage: "xmark.circle.fill",
            tint: .red,
            isActive: false,
            isDisabled: vm.pointA == nil && vm.pointB == nil
        ) {
            vm.cancelAB()
        }
    }
}

/// Seek button: tap jumps 3 seconds, press-and-hold scans continuously, release stops.
private struct SeekButton: View {
    let systemImage: String
    var compact: Bool = false
    /// A small number drawn inside the icon, such as the 3 of "back 3 seconds".
    var badge: String? = nil
    var label: String = ""
    let onTap: () -> Void
    /// Hold state change: true = start scanning, false = stop.
    let onHold: (Bool) -> Void

    @State private var isPressing = false
    @State private var didHold = false
    @State private var holdWork: DispatchWorkItem?

    private let holdDelay = 0.35

    var body: some View {
        Group {
            if let badge {
                ZStack {
                    Image(systemName: systemImage)
                        .font(.system(size: 30))
                    Text(badge)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .offset(y: 1)
                }
            } else {
                VStack(spacing: 3) {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 22 : 28))
                    if !compact {
                        Text("3s")
                            .font(.system(size: 10, weight: .semibold))
                            .opacity(0.7)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .scaleEffect(isPressing ? 1.15 : 1)
        .animation(.easeOut(duration: 0.12), value: isPressing)
        .contentShape(Rectangle())
        .frame(width: compact || badge != nil ? 44 : 60, height: compact || badge != nil ? 44 : 56)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressing else { return }
                    isPressing = true
                    didHold = false
                    let work = DispatchWorkItem {
                        didHold = true
                        onHold(true)
                    }
                    holdWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + holdDelay, execute: work)
                }
                .onEnded { _ in
                    isPressing = false
                    holdWork?.cancel()
                    if didHold {
                        onHold(false)
                    } else {
                        onTap()
                    }
                }
        )
    }
}

/// A / B / C button style.
private struct ABButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let isActive: Bool
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 22))
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isActive ? tint.opacity(0.9) : Color.white.opacity(0.12))
            )
            .foregroundStyle(isActive ? Color.white : tint)
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1)
    }
}
