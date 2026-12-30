import AppKit
import ApplicationServices
import Carbon
import Foundation

enum PasteManager {
    enum PasteOutcome {
        case pasted
        case copiedOnlyNeedsAccessibility
    }

    static func hasAccessibilityPermission(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func resetAccessibilityAndPrompt() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "com.local.rill"]
        try? task.run()
        task.waitUntilExit()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            _ = hasAccessibilityPermission(prompt: true)
            openAccessibilitySettings()
        }
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Reads currently highlighted text in the frontmost app via Accessibility (no screenshots, 100% local).
    static func readSelectedText() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
              let focused = focusedObj else {
            return nil
        }

        var selectedObj: CFTypeRef?
        let axElement = focused as! AXUIElement
        guard AXUIElementCopyAttributeValue(axElement, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
              let text = selectedObj as? String else {
            return nil
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    static func pasteAtCursor(_ text: String, keepInClipboard: Bool) -> PasteOutcome {
        let pasteboard = NSPasteboard.general

        var savedItems: [[(NSPasteboard.PasteboardType, Data)]] = []
        if !keepInClipboard, let items = pasteboard.pasteboardItems {
            for item in items {
                var entries: [(NSPasteboard.PasteboardType, Data)] = []
                for type in item.types {
                    if let data = item.data(forType: type) {
                        entries.append((type, data))
                    }
                }
                if !entries.isEmpty {
                    savedItems.append(entries)
                }
            }
        }

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let changeCountAfterWrite = pasteboard.changeCount

        guard AXIsProcessTrusted() else {
            return .copiedOnlyNeedsAccessibility
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            sendCommandKey(CGKeyCode(kVK_ANSI_V))

            if !keepInClipboard && !savedItems.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    guard pasteboard.changeCount == changeCountAfterWrite else { return }
                    pasteboard.clearContents()
                    let restored: [NSPasteboardItem] = savedItems.map { entries in
                        let pbItem = NSPasteboardItem()
                        for (type, data) in entries {
                            pbItem.setData(data, forType: type)
                        }
                        return pbItem
                    }
                    pasteboard.writeObjects(restored)
                }
            }
        }

        return .pasted
    }

    /// Undoes the previous paste (Cmd+Z) and pastes the replacement text in place.
    static func replaceLastPaste(with newText: String, keepInClipboard: Bool) {
        guard AXIsProcessTrusted() else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(newText, forType: .string)
            return
        }
        sendCommandKey(CGKeyCode(kVK_ANSI_Z))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            _ = pasteAtCursor(newText, keepInClipboard: keepInClipboard)
        }
    }

    static func sendUndo() {
        guard AXIsProcessTrusted() else { return }
        sendCommandKey(CGKeyCode(kVK_ANSI_Z))
    }

    private static func sendCommandKey(_ keyCode: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyCmd = CGKeyCode(kVK_Command)

        guard let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: keyCmd, keyDown: true),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false),
              let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: keyCmd, keyDown: false) else {
            return
        }

        cmdDown.flags = .maskCommand
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        cmdUp.flags = []

        cmdDown.post(tap: .cghidEventTap)
        usleep(8_000)
        keyDown.post(tap: .cghidEventTap)
        usleep(12_000)
        keyUp.post(tap: .cghidEventTap)
        usleep(8_000)
        cmdUp.post(tap: .cghidEventTap)
    }
}
