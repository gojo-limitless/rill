import AppKit
import SwiftUI

@main
struct RillLauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private let snippetsDraft = SnippetsDraft()
    private let logModel = LogViewerModel()
    private let onboardingModel = OnboardingModel()
    private let recorder = AudioRecorder()
    private let backend = BackendManager()
    private let hotkeys = HotkeyManager()
    private var overlay: OverlayPanelController!

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var dictionaryWindow: NSWindow?
    private var logsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var hideOverlayWorkItem: DispatchWorkItem?
    private var permissionPollTimer: Timer?

    // Per-dictation captured context (used silently for tone & speak-to-edit)
    private var activeAppName: String = "Mac"
    private var activeAppContext: AppContextKind = .general
    private var activeSelectedText: String = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        AudioRecorder.cleanupOrphanedRecordings()
        overlay = OverlayPanelController(state: state)
        setupMenuBar()
        setupCallbacks()
        refreshPermissions(promptAccessibility: false)

        AudioRecorder.requestPermission { [weak self] granted in
            self?.state.hasMicrophonePermission = granted
        }

        backend.start(initialLLMTier: state.writingEngine.rawValue)
        hotkeys.start()
        startPermissionPolling()

        if !state.hasCompletedOnboarding {
            openOnboardingWindow(resetStep: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionPollTimer?.invalidate()
        hotkeys.stop()
        if let rec = recorder.stop() {
            try? FileManager.default.removeItem(at: rec.url)
        }
        backend.stop()
    }

    private lazy var startCueSound: NSSound? = {
        if let url = Bundle.main.url(forResource: "stark_start", withExtension: "wav"),
           let s = NSSound(contentsOf: url, byReference: true) {
            s.volume = 0.55
            return s
        }
        return NSSound(named: NSSound.Name("Tink"))
    }()

    private lazy var stopCueSound: NSSound? = {
        if let url = Bundle.main.url(forResource: "stark_stop", withExtension: "wav"),
           let s = NSSound(contentsOf: url, byReference: true) {
            s.volume = 0.45
            return s
        }
        return nil
    }()

    private func playCue(_ sound: NSSound?) {
        guard let sound = sound else { return }
        sound.stop()
        sound.play()
    }

    private lazy var idleMenuBarImage: NSImage? = {
        if let path = Bundle.main.path(forResource: "MenuBarIcon@2x", ofType: "png"),
           let img = NSImage(contentsOfFile: path) {
            img.size = NSSize(width: 18, height: 18)
            img.isTemplate = true
            return img
        }
        return NSImage(systemSymbolName: "water.waves", accessibilityDescription: "Rill")
    }()

    private var didSyncInitialEngine = false

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = idleMenuBarImage
            button.action = #selector(togglePopover)
            button.target = self
        }

        let hosting = NSHostingController(
            rootView: MenuBarPopoverView(
                state: state,
                onSelectLanguage: { [weak self] lang in
                    self?.backend.switchTinyASRPack(lang.tinyASRPack)
                },
                onSelectWritingEngine: { [weak self] tier in
                    self?.backend.switchWritingEngine(tier)
                },
                onDeleteEnhancedAddon: { [weak self] in
                    self?.handleDeleteEnhancedAddon()
                },
                onPolishHistoryItem: { [weak self] item in
                    self?.handlePolishHistoryItem(item)
                },
                onRefreshPermissions: { [weak self] in
                    self?.refreshPermissions(promptAccessibility: false)
                },
                onResetAccessibility: { [weak self] in
                    self?.handleResetAccessibility()
                },
                onOpenDictionary: { [weak self] in
                    self?.openDictionaryWindow()
                },
                onOpenOnboarding: { [weak self] in
                    self?.openOnboardingWindow(resetStep: true)
                },
                onOpenLogs: { [weak self] in
                    self?.openLogsWindow()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        hosting.sizingOptions = [.preferredContentSize]

        popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = hosting
    }

    private func openDictionaryWindow() {
        popover.performClose(nil)
        if let win = dictionaryWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: SnippetsAndVocabView(state: state, draft: snippetsDraft))
        let win = NSWindow(contentViewController: hosting)
        win.title = "Rill — Dictionary & Snippets"
        win.styleMask = [.titled, .closable]
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.dictionaryWindow = win
    }

    private func openLogsWindow() {
        popover.performClose(nil)
        logModel.refresh()
        if let win = logsWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingController(rootView: LogsView(state: state, model: logModel))
        let win = NSWindow(contentViewController: hosting)
        win.title = "Rill — Logs"
        win.styleMask = [.titled, .closable, .resizable]
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.logsWindow = win
    }

    private func openOnboardingWindow(resetStep: Bool) {
        popover.performClose(nil)
        if resetStep {
            onboardingModel.step = 0
            onboardingModel.tryItText = ""
        }
        if let win = onboardingWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = OnboardingView(
            state: state,
            model: onboardingModel,
            onRetrySetup: { [weak self] in
                self?.backend.retry()
            },
            onRequestMicrophone: { [weak self] in
                AudioRecorder.requestPermission { granted in
                    self?.state.hasMicrophonePermission = granted
                    if !granted {
                        PasteManager.openMicrophoneSettings()
                    }
                }
            },
            onFinish: { [weak self] in
                self?.state.hasCompletedOnboarding = true
                self?.onboardingWindow?.close()
            }
        )
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Welcome to Rill"
        win.styleMask = [.titled, .closable]
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.onboardingWindow = win
    }

    private func setupCallbacks() {
        backend.onAddonInfoChange = { [weak self] activeTier, downloaded, sizeMB in
            guard let self = self else { return }
            self.state.enhancedDownloaded = downloaded
            self.state.enhancedSizeMB = sizeMB
            if let parsed = WritingEngineTier(rawValue: activeTier), self.state.writingEngine != parsed {
                self.state.writingEngine = parsed
            }
        }

        backend.onStatusChange = { [weak self] status in
            guard let self = self else { return }
            self.state.engineStatus = status
            self.updateMenuBarIcon()
            if case .ready = status, !self.didSyncInitialEngine {
                self.didSyncInitialEngine = true
                let targetPack = self.state.languageStyle.tinyASRPack
                if targetPack != "en-es-it-pt" {
                    self.backend.switchTinyASRPack(targetPack)
                }
            }
        }

        recorder.onLevelUpdate = { [weak self] level in
            DispatchQueue.main.async {
                self?.state.audioLevel = level
            }
        }

        hotkeys.onStartRecording = { [weak self] in
            self?.beginDictation()
        }

        hotkeys.onStopRecording = { [weak self] in
            self?.finishDictation()
        }

        hotkeys.onCancelRecording = { [weak self] in
            self?.cancelDictation()
        }
    }

    private func startPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let mic = AudioRecorder.isAuthorized
                let ax = PasteManager.hasAccessibilityPermission(prompt: false)
                if self.state.hasMicrophonePermission != mic {
                    self.state.hasMicrophonePermission = mic
                }
                if self.state.hasAccessibilityPermission != ax {
                    self.state.hasAccessibilityPermission = ax
                }
                if mic && ax {
                    self.permissionPollTimer?.invalidate()
                    self.permissionPollTimer = nil
                }
            }
        }
    }

    @objc private func togglePopover() {
        refreshPermissions(promptAccessibility: false)
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            if let hosting = popover.contentViewController as? NSHostingController<MenuBarPopoverView> {
                let fitting = hosting.sizeThatFits(in: CGSize(width: 310, height: 720))
                popover.contentSize = fitting
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func handlePolishHistoryItem(_ item: DictationHistoryItem) {
        guard state.engineStatus.isReady, state.polishingItemId == nil else { return }
        state.polishingItemId = item.id
        let vocab = state.vocabulary
        let sourceText = item.rawText.isEmpty ? item.formattedText : item.rawText
        Task {
            defer {
                Task { @MainActor in
                    self.state.polishingItemId = nil
                }
            }
            do {
                let res = try await backend.reformat(
                    rawText: sourceText,
                    mode: .polish,
                    appContext: .email,
                    vocabulary: vocab
                )
                let polished = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !polished.isEmpty else { return }
                await MainActor.run {
                    if let idx = self.state.history.firstIndex(where: { $0.id == item.id }) {
                        self.state.history[idx].formattedText = polished
                        self.state.history[idx].mode = "polish"
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(polished, forType: .string)
                }
            } catch {
                // Keep original item intact if polish fails
            }
        }
    }

    private func handleDeleteEnhancedAddon() {
        state.writingEngine = .standard
        state.enhancedDownloaded = false
        state.enhancedSizeMB = 0
        backend.deleteEnhancedAddon()
    }

    private func handleResetAccessibility() {
        popover.performClose(nil)
        state.hasAccessibilityPermission = false
        startPermissionPolling()
        setPhase(.error("Drag Rill into Accessibility & toggle ON"), autoHideAfter: 4.5)
        PasteManager.resetAccessibilityAndPrompt { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshPermissions(promptAccessibility: false)
            }
        }
    }

    private func refreshPermissions(promptAccessibility: Bool) {
        state.hasMicrophonePermission = AudioRecorder.isAuthorized
        state.hasAccessibilityPermission = PasteManager.hasAccessibilityPermission(prompt: promptAccessibility)
    }

    private func setPhase(_ phase: DictationPhase, autoHideAfter: TimeInterval? = nil) {
        hideOverlayWorkItem?.cancel()
        state.phase = phase
        overlay.updateVisibility()
        updateMenuBarIcon()

        if let delay = autoHideAfter {
            let work = DispatchWorkItem { [weak self] in
                self?.state.phase = .idle
                self?.overlay.updateVisibility()
                self?.updateMenuBarIcon()
            }
            hideOverlayWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem.button else { return }
        switch state.phase {
        case .recording:
            button.image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Rill Recording")
        case .processing:
            button.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Rill Processing")
        default:
            if state.engineStatus.isReady {
                button.image = idleMenuBarImage
            } else {
                button.image = NSImage(systemSymbolName: "exclamationmark.circle", accessibilityDescription: "Rill Loading")
            }
        }
    }

    private func beginDictation() {
        let canStart: Bool
        switch state.phase {
        case .idle, .pasted, .error:
            canStart = true
        case .recording, .processing:
            canStart = false
        }
        guard canStart else { return }

        guard state.engineStatus.isReady else {
            setPhase(.error(state.engineStatus.label), autoHideAfter: 2.2)
            hotkeys.resetState()
            return
        }

        guard AudioRecorder.isAuthorized else {
            setPhase(.error("Microphone permission required"), autoHideAfter: 2.5)
            hotkeys.resetState()
            return
        }

        let detected = AppContextKind.detectFrontmost()
        activeAppName = detected.appName
        activeAppContext = state.appAwareTone ? detected.context : .general
        activeSelectedText = state.speakToEditEnabled ? (PasteManager.readSelectedText() ?? "") : ""

        let isEditMode = !activeSelectedText.isEmpty

        do {
            _ = try recorder.start()
            playCue(startCueSound)
            setPhase(.recording(isEditMode: isEditMode))
        } catch {
            setPhase(.error(error.localizedDescription), autoHideAfter: 2.5)
            hotkeys.resetState()
        }
    }

    private func cancelDictation() {
        if let rec = recorder.stop() {
            try? FileManager.default.removeItem(at: rec.url)
        }
        setPhase(.idle)
    }

    private func finishDictation() {
        guard case .recording(let isEditMode) = state.phase else { return }
        guard let rec = recorder.stop() else {
            setPhase(.idle)
            return
        }

        if rec.duration < 0.35 || rec.peakLevel < 0.015 {
            try? FileManager.default.removeItem(at: rec.url)
            setPhase(.error("Not enough voice input"), autoHideAfter: 1.8)
            return
        }

        playCue(stopCueSound)
        setPhase(.processing(isEditMode: isEditMode))

        let appContext = activeAppContext
        let appName = activeAppName
        let selectedText = activeSelectedText
        let vocabulary = state.vocabulary
        let snippets = state.snippetDictionary()
        let keepInClipboard = state.keepInClipboard
        let languageStyle = state.languageStyle
        let dictationMode: DictationMode = state.professionalPolish ? .polish : .auto

        Task {
            defer { try? FileManager.default.removeItem(at: rec.url) }
            do {
                let result = try await backend.transcribe(
                    wavURL: rec.url,
                    mode: dictationMode,
                    appContext: appContext,
                    selectedText: selectedText,
                    vocabulary: vocabulary,
                    snippets: snippets,
                    languageStyle: languageStyle
                )
                let cleaned = result.text.trimmingCharacters(in: .whitespacesAndNewlines)

                if result.too_short == true || cleaned.isEmpty {
                    setPhase(.error("Not enough voice input"), autoHideAfter: 1.8)
                    return
                }

                let wasEdit = result.was_edit ?? isEditMode

                state.recordHistory(
                    DictationHistoryItem(
                        rawText: result.raw_text,
                        formattedText: cleaned,
                        mode: dictationMode.rawValue,
                        appName: appName,
                        sttMs: result.stt_ms,
                        cleanupMs: result.cleanup_ms,
                        wasEdit: wasEdit
                    )
                )

                let outcome = PasteManager.pasteAtCursor(cleaned, keepInClipboard: keepInClipboard)
                switch outcome {
                case .pasted:
                    setPhase(.pasted(""), autoHideAfter: 1.2)
                case .copiedOnlyNeedsAccessibility:
                    state.hasAccessibilityPermission = false
                    setPhase(.error("Copied · Enable Accessibility to paste"), autoHideAfter: 2.8)
                }
            } catch {
                setPhase(.error("Not enough voice input — try again"), autoHideAfter: 2.2)
            }
        }
    }
}
