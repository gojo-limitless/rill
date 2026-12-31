import AppKit
import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case models = "Models & Storage"
    case behavior = "Behavior & Dictionary"
    case privacy = "Privacy & Logs"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .models: return "cpu"
        case .behavior: return "slider.horizontal.3"
        case .privacy: return "lock.shield"
        }
    }
}

@MainActor
final class DashboardModel: ObservableObject {
    @Published var selectedTab: DashboardTab = .overview
}

struct DashboardView: View {
    @ObservedObject var state: AppState
    @ObservedObject var model: DashboardModel
    @ObservedObject var snippetsDraft: SnippetsDraft
    @ObservedObject var logModel: LogViewerModel

    let onSelectWritingEngine: (WritingEngineTier) -> Void
    let onRedownloadWritingEngine: (WritingEngineTier) -> Void
    let onDeleteEnhancedAddon: () -> Void
    let onResetAccessibility: () -> Void
    let onOpenOnboarding: () -> Void

    private let obsidianBg = Color(red: 0.051, green: 0.067, blue: 0.063)
    private let sidebarBg = Color(red: 0.039, green: 0.051, blue: 0.047)
    private let cardBg = Color(red: 0.086, green: 0.114, blue: 0.106)
    private let borderCol = Color(red: 0.141, green: 0.188, blue: 0.173)
    private let emerald = Color(red: 0.298, green: 0.922, blue: 0.561)

    var body: some View {
        HStack(spacing: 0) {
            // Left Sidebar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    if let path = Bundle.main.path(forResource: "rill-logo", ofType: "png"),
                       let nsImg = NSImage(contentsOfFile: path) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 30, height: 30)
                            .cornerRadius(7)
                    } else {
                        Image(systemName: "water.waves")
                            .font(.title2)
                            .foregroundColor(emerald)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Rill")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text("v\(UpdateChecker.currentVersion) · On-Device")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 12)

                ForEach(DashboardTab.allCases) { tab in
                    let isSelected = model.selectedTab == tab
                    Button {
                        model.selectedTab = tab
                        if tab == .privacy {
                            logModel.refresh()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 12.5))
                                .foregroundColor(isSelected ? emerald : .secondary)
                                .frame(width: 18)
                            Text(tab.rawValue)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                .foregroundColor(isSelected ? .white : .secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? emerald.opacity(0.14) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(state.engineStatus.label)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
            .padding(.horizontal, 8)
            .frame(width: 188)
            .frame(maxHeight: .infinity)
            .background(sidebarBg)

            Rectangle()
                .fill(borderCol)
                .frame(width: 1)

            // Main Content Pane
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.selectedTab {
                    case .overview:
                        overviewContent
                    case .models:
                        modelsContent
                    case .behavior:
                        behaviorContent
                    case .privacy:
                        privacyContent
                    }
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(obsidianBg)
        }
        .frame(width: 720, height: 500)
        .preferredColorScheme(.dark)
    }

    // MARK: - Overview Tab
    private var overviewContent: some View {
        let milestone = state.milestoneInfo
        let remaining = max(0, milestone.nextTarget - state.lifetimeWordsDictated)

        return VStack(alignment: .leading, spacing: 14) {
            Text("Overview")
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)

            // Hero Milestone Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(state.lifetimeWordsDictated.formatted())")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundColor(emerald)
                        Text("words dictated all-time")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(milestone.badge)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(emerald.opacity(0.16)))
                        .foregroundColor(emerald)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 6)
                        Capsule()
                            .fill(emerald)
                            .frame(width: max(8, geo.size.width * milestone.progress), height: 6)
                    }
                }
                .frame(height: 6)

                HStack {
                    Text("\(remaining.formatted()) words to \(milestone.nextTarget.formatted()) milestone")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(state.history.count) recent sessions saved")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))

            // Side-by-side Privacy + Active Models Cards
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(emerald)
                        Text("100% On-Device Privacy")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                    }
                    Text("0 bytes sent to the cloud. Audio is transcribed and cleaned locally on Apple Silicon with ephemeral localhost auth.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Read Privacy Policy") {
                        model.selectedTab = .privacy
                        logModel.refresh()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(emerald)
                    .buttonStyle(.plain)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "cpu")
                            .foregroundColor(emerald)
                        Text("Local AI Models")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                    }
                    Text("Voice: TinyASR (\(state.languageStyle.title))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Writing: \(state.writingEngine.title)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer(minLength: 4)
                    Button("Manage & Redownload Models") {
                        model.selectedTab = .models
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(emerald)
                    .buttonStyle(.plain)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))
            }

            // Quick Behavior Strip
            VStack(alignment: .leading, spacing: 8) {
                Text("Quick Behavior")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Toggle("Speak-to-edit highlighted text", isOn: $state.speakToEditEnabled)
                    .font(.caption)
                Toggle("Keep dictated text in clipboard", isOn: $state.keepInClipboard)
                    .font(.caption)
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.setLaunchAtLogin($0) }
                    )
                )
                .font(.caption)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))
        }
    }

    // MARK: - Models & Storage Tab
    private var modelsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Models & Storage")
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)

            // Standard Model Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Standard Writing AI · Qwen 2.5 (1.5B)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text("Lightweight default (~1.4 GB RAM) · Fast punctuation, grammar & smart bullets")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if state.writingEngine == .standard {
                        Text("Active")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(emerald.opacity(0.16)))
                            .foregroundColor(emerald)
                    }
                }
                HStack(spacing: 10) {
                    if state.writingEngine != .standard {
                        Button("Switch to Standard") {
                            state.writingEngine = .standard
                            onSelectWritingEngine(.standard)
                        }
                        .controlSize(.small)
                    }
                    Button("Redownload Standard") {
                        state.writingEngine = .standard
                        onRedownloadWritingEngine(.standard)
                    }
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))

            // Enhanced Gemma 4 Add-On Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enhanced Writing AI · Gemma 4 E2B (Add-On)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text("Stronger filler removal & self-corrections (~3.1 GB disk & RAM · Apache 2.0)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if state.writingEngine == .enhanced {
                        Text("Active")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(emerald.opacity(0.16)))
                            .foregroundColor(emerald)
                    } else if state.enhancedDownloaded {
                        let gb = Double(max(state.enhancedSizeMB, 1)) / 1024.0
                        Text(String(format: "Downloaded · %.1f GB", gb))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    if state.writingEngine != .enhanced {
                        Button(state.enhancedDownloaded ? "Enable Gemma 4" : "Download & Enable Gemma 4") {
                            state.writingEngine = .enhanced
                            onSelectWritingEngine(.enhanced)
                        }
                        .controlSize(.small)
                    }
                    if state.enhancedDownloaded {
                        Button("Redownload") {
                            state.writingEngine = .enhanced
                            onRedownloadWritingEngine(.enhanced)
                        }
                        .controlSize(.small)

                        Button("Delete Add-On") {
                            onDeleteEnhancedAddon()
                        }
                        .controlSize(.small)
                        .foregroundColor(.red)
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))

            // Voice Model Info
            VStack(alignment: .leading, spacing: 6) {
                Text("Voice Recognition · Telegram TinyASR")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text("Active pack: \(state.languageStyle.title) (~30 MB, SHA-256 verified, runs on CPU in ~60 ms). Switch languages anytime from the menu bar.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))
        }
    }

    // MARK: - Behavior & Dictionary Tab
    private var behaviorContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Behavior & Dictionary")
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Speak-to-edit highlighted text", isOn: $state.speakToEditEnabled)
                    .font(.caption)
                Toggle("Keep dictated text in clipboard", isOn: $state.keepInClipboard)
                    .font(.caption)
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.setLaunchAtLogin($0) }
                    )
                )
                .font(.caption)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))

            SnippetsAndVocabView(state: state, draft: snippetsDraft)
                .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))
        }
    }

    // MARK: - Privacy & Logs Tab
    private var privacyContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Privacy & Logs")
                .font(.title3.weight(.semibold))
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 8) {
                Text("Privacy Policy")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text("• 100% On-Device Processing: Your voice and dictated text never leave your Mac. Zero cloud APIs, zero accounts, zero analytics.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("• Hardened Local Engine: Runs strictly on 127.0.0.1 with an ephemeral port, per-session 256-bit Bearer token, CSRF/DNS-rebinding protection, and password-field exclusion.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("• Private Local Storage: Logs are stored locally with 0600 permissions (~/Library/Logs/Rill/backend.log) and temporary WAV clips are deleted immediately after transcription.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(borderCol, lineWidth: 1))

            // Maintenance actions
            HStack(spacing: 10) {
                Button("Reset Accessibility Permission") {
                    onResetAccessibility()
                }
                .controlSize(.small)

                Button("Open Setup Walkthrough") {
                    onOpenOnboarding()
                }
                .controlSize(.small)

                Spacer()

                Button("Refresh Logs") {
                    logModel.refresh()
                }
                .controlSize(.small)
            }

            // Compact inline log viewer
            ScrollView(.vertical) {
                Text(logModel.engineLogText.isEmpty ? "No logs yet." : logModel.engineLogText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(height: 170)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.45)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderCol, lineWidth: 1))
        }
    }

    private var statusColor: Color {
        switch state.engineStatus {
        case .ready: return emerald
        case .starting, .loading: return .orange
        case .error: return .red
        }
    }
}
