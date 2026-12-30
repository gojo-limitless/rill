import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var state: AppState
    let onSelectLanguage: (LanguageStyle) -> Void
    let onSelectWritingEngine: (WritingEngineTier) -> Void
    let onDeleteEnhancedAddon: () -> Void
    let onPolishHistoryItem: (DictationHistoryItem) -> Void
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
                Picker(
                    "Language",
                    selection: Binding(
                        get: { state.languageStyle },
                        set: { newLang in
                            state.languageStyle = newLang
                            onSelectLanguage(newLang)
                        }
                    )
                ) {
                    ForEach(LanguageStyle.allCases) { lang in
                        Text(lang.title).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
            }

            // Writing AI Add-on row
            HStack(spacing: 6) {
                Text("Writing AI")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Picker(
                    "Writing AI",
                    selection: Binding(
                        get: { state.writingEngine },
                        set: { newTier in
                            state.writingEngine = newTier
                            onSelectWritingEngine(newTier)
                        }
                    )
                ) {
                    Text("Standard (Light)").tag(WritingEngineTier.standard)
                    Text(state.enhancedDownloaded ? "Enhanced (Gemma 4)" : "Enhanced (Gemma 4 · Add-on)")
                        .tag(WritingEngineTier.enhanced)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)

                if state.enhancedDownloaded {
                    Button(action: onDeleteEnhancedAddon) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(deleteAddonTooltip)
                }
            }

            // Smart Toggles
            VStack(alignment: .leading, spacing: 7) {
                Toggle("Rewrite", isOn: $state.professionalPolish)
                    .font(.caption)
                    .help("Rewrite rough or broken English into clear, professional writing")
                Toggle("Speak-to-edit highlighted text", isOn: $state.speakToEditEnabled)
                    .font(.caption)
                Toggle("Keep dictated text in clipboard", isOn: $state.keepInClipboard)
                    .font(.caption)
            }

            // Lifetime Words & Milestone Card
            let milestone = state.milestoneInfo
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(.green)
                    Text("\(state.lifetimeWordsDictated.formatted()) words")
                        .font(.caption.weight(.semibold).monospacedDigit())
                    Text("all-time")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(milestone.badge)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.green.opacity(0.14)))
                        .foregroundColor(.green)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.16))
                            .frame(height: 3.5)
                        Capsule()
                            .fill(Color.green.opacity(0.85))
                            .frame(width: max(4, geo.size.width * milestone.progress), height: 3.5)
                    }
                }
                .frame(height: 3.5)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(7)
            .help("\(max(0, milestone.nextTarget - state.lifetimeWordsDictated).formatted()) words to \(milestone.nextTarget.formatted()) milestone")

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
                        Button("Clear") {
                            state.history.removeAll()
                        }
                        .font(.caption2)
                        .buttonStyle(.link)
                    }

                    ScrollView(.vertical) {
                        VStack(spacing: 6) {
                            ForEach(state.history) { item in
                                HistoryCardView(
                                    item: item,
                                    isPolishing: state.polishingItemId == item.id,
                                    onPolish: { onPolishHistoryItem(item) }
                                )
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

    private var deleteAddonTooltip: String {
        if state.enhancedSizeMB >= 1000 {
            let gb = Double(state.enhancedSizeMB) / 1024.0
            return String(format: "Remove Gemma 4 add-on (~%.1f GB) & revert to Standard", gb)
        }
        return "Remove Gemma 4 add-on & revert to Standard"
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
    let isPolishing: Bool
    let onPolish: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.formattedText)
                    .font(.caption)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    Text(item.timestamp, style: .relative)
                        .font(.system(size: 9.5))
                        .foregroundColor(.secondary)
                    if item.mode == "polish" {
                        Text("Rewritten")
                            .font(.system(size: 8.5, weight: .medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.green.opacity(0.14)))
                            .foregroundColor(.green)
                    }
                }
            }
            HStack(spacing: 6) {
                if isPolishing {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.7)
                } else {
                    Button(action: onPolish) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Rewrite professionally & copy to clipboard")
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
            }
            .padding(.top, 2)
        }
        .padding(7)
        .background(Color.secondary.opacity(0.09))
        .cornerRadius(7)
    }
}
