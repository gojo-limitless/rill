import AppKit
import Carbon
import Foundation

final class HotkeyManager {
    var onStartRecording: (() -> Void)?
    var onStopRecording: (() -> Void)?
    var onCancelRecording: (() -> Void)?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var wakeObservers: [NSObjectProtocol] = []

    private var isHoldingRightOption = false
    private var holdStartedAt: Date?
    private var otherKeyPressedDuringHold = false
    private var isToggleRecording = false

    deinit {
        stop()
    }

    func start() {
        stop()
        installMonitors()
        installWakeObservers()
    }

    private func installMonitors() {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
            return event
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
            return event
        }
    }

    private func installWakeObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        wakeObservers = names.map { name in
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.resetState()
                self.installMonitors()
            }
        }
    }

    func stop() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in wakeObservers {
            nc.removeObserver(obs)
        }
        wakeObservers.removeAll()
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
        globalFlagsMonitor = nil
        localFlagsMonitor = nil
        globalKeyMonitor = nil
        localKeyMonitor = nil
    }

    func resetState() {
        isHoldingRightOption = false
        isToggleRecording = false
        otherKeyPressedDuringHold = false
        holdStartedAt = nil
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        guard event.keyCode == UInt16(kVK_RightOption) else { return }

        let optionDown = event.modifierFlags.contains(.option)
        let otherModifiers = !event.modifierFlags.intersection([.command, .control, .shift]).isEmpty

        if optionDown && !otherModifiers && !isHoldingRightOption && !isToggleRecording {
            isHoldingRightOption = true
            otherKeyPressedDuringHold = false
            holdStartedAt = Date()
            DispatchQueue.main.async {
                self.onStartRecording?()
            }
        } else if !optionDown && isHoldingRightOption {
            isHoldingRightOption = false
            let duration = holdStartedAt.map { Date().timeIntervalSince($0) } ?? 0
            holdStartedAt = nil

            DispatchQueue.main.async {
                if self.otherKeyPressedDuringHold || duration < 0.22 {
                    self.onCancelRecording?()
                } else {
                    self.onStopRecording?()
                }
            }
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        if isHoldingRightOption {
            otherKeyPressedDuringHold = true
            return
        }

        if isToggleRecording && event.keyCode == UInt16(kVK_Escape) {
            isToggleRecording = false
            DispatchQueue.main.async {
                self.onCancelRecording?()
            }
            return
        }

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == UInt16(kVK_Space) && mods == .option {
            isToggleRecording.toggle()
            let shouldStart = isToggleRecording
            DispatchQueue.main.async {
                if shouldStart {
                    self.onStartRecording?()
                } else {
                    self.onStopRecording?()
                }
            }
        }
    }
}
