import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var state: AppState
    let onToggleMultiIndic: (Bool) -> Void
    let onRefreshPermissions: () -> Void
    let onResetAccessibility: () -> Void
    let onOpenDictionary: () -> Void
    let onOpenOnboarding: () -> Void
    let onOpenLogs: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header
            HStack(alignment: .center) {
                HStack(spacing: 9) {
                    if let path = Bundle.main.path(forResource: "rill-logo", ofType: "png"),
                       let nsImg = NSImage(contentsOfFile: path) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 28, height: 28)
                            .cornerRadius(7)
                    } else {
                        Image(systemName: "water.waves")
                            .font(.title2)
                            .foregroundColor(.accentColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rill")
                            .font(.headline)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 6.5, height: 6.5)
                            Text(state.engineStatus.label)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer()
                Text("On-Device")
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.green.opacity(0.14)))
                    .foregroundColor(.green)
            }

            Divider()

            // Language Style row
            HStack {
                Text("Language")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Picker("Language", selection: $state.languageStyle) {
                    ForEach(LanguageStyle.allCases) { lang in
                        Text(lang.title).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
            }

            // Smart Toggles
            VStack(alignment: .leading, spacing: 7) {
                Toggle("Smart tone (adapts to Mail, Chat & Notes)", isOn: $state.appAwareTone)
                    .font(.caption)
                Toggle("Speak-to-edit highlighted text", isOn: $state.speakToEditEnabled)
                    .font(.caption)
                Toggle("Keep dictated text in clipboard", isOn: $state.keepInClipboard)
                    .font(.caption)
                Toggle(
                    "All Indian languages (Tamil, Telugu, Bengali…)",
                    isOn: Binding(
                        get: { state.multiIndicEnabled },
                        set: { newVal in
                            state.multiIndicEnabled = newVal
                            onToggleMultiIndic(newVal)
                        }
                    )
                )
                .font(.caption)
            }

            // Dictionary & Snippets row
            Button(action: onOpenDictionary) {
                HStack {
                    Image(systemName: "text.book.closed")
                        .foregroundColor(.accentColor)
                    Text("Dictionary & Voice Snippets")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(state.vocabulary.count) · \(state.snippets.count)")
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.10))
                .cornerRadius(7)
            }
            .buttonStyle(.plain)

            // Permissions warning if missing
            if !state.hasMicrophonePermission || !state.hasAccessibilityPermission {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Permissions Required")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.orange)

                    if !state.hasMicrophonePermission {
                        Button("Grant Microphone Access") {
                            PasteManager.openMicrophoneSettings()
                        }
                        .font(.caption)
                    }
                    if !state.hasAccessibilityPermission {
                        Button("Grant Accessibility (for Paste & Hotkeys)") {
                            _ = PasteManager.hasAccessibilityPermission(prompt: true)
                            PasteManager.openAccessibilitySettings()
                        }
                        .font(.caption)

                        Button("Reset & Re-request Accessibility") {
                            onResetAccessibility()
                        }
                        .font(.caption)
                    }
                    Button("Re-check Permissions") {
                        onRefreshPermissions()
                    }
                    .font(.caption2)
                    .buttonStyle(.link)
                }
            }

            // Recent Dictations
            if !state.history.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Recent Dictations")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(state.totalWordsDictated) words")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Button("Clear") {
                            state.history.removeAll()
                        }
                        .font(.caption2)
                        .buttonStyle(.link)
                    }

                    ScrollView(.vertical) {
                        VStack(spacing: 6) {
                            ForEach(state.history) { item in
                                HistoryCardView(item: item)
                            }
                        }
                        .padding(.trailing, 2)
                    }
                    .scrollIndicators(.visible)
                    .frame(height: min(CGFloat(state.history.count) * 58, 185))
                }
            }

            Divider()

            // Footer with shortcuts, tiny Logs icon, and Quit
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text("Hold Right ⌥")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .cornerRadius(4)
                    Text("⌥ Space")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .cornerRadius(4)
                }
                Spacer()
                Button(action: onResetAccessibility) {
                    Image(systemName: "lock.rotation")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Reset Accessibility Permission")

                Button(action: onOpenOnboarding) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Setup Walkthrough")

                Button(action: onOpenLogs) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("View Logs")

                Button("Quit") {
                    onQuit()
                }
                .font(.caption)
                .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 310)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var statusColor: Color {
        switch state.engineStatus {
        case .ready: return .green
        case .starting, .loading: return .orange
        case .error: return .red
        }
    }
}

struct HistoryCardView: View {
    let item: DictationHistoryItem

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.formattedText)
                    .font(.caption)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(item.timestamp, style: .relative)
                    .font(.system(size: 9.5))
                    .foregroundColor(.secondary)
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.formattedText, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("Copy text")
            .padding(.top, 2)
        }
        .padding(7)
        .background(Color.secondary.opacity(0.09))
        .cornerRadius(7)
    }
}
