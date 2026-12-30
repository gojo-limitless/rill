import AppKit
import SwiftUI

@MainActor
final class OnboardingModel: ObservableObject {
    @Published var step: Int = 0
    @Published var tryItText: String = ""
}

struct OnboardingView: View {
    @ObservedObject var state: AppState
    @ObservedObject var model: OnboardingModel
    let onRetrySetup: () -> Void
    let onRequestMicrophone: () -> Void
    let onFinish: () -> Void

    private let accentEmerald = Color(red: 0.30, green: 0.92, blue: 0.56)

    var body: some View {
        VStack(spacing: 0) {
            // Top progress dots
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { idx in
                    Capsule()
                        .fill(idx <= model.step ? accentEmerald : Color.secondary.opacity(0.25))
                        .frame(width: idx == model.step ? 26 : 8, height: 6)
                        .animation(.easeInOut(duration: 0.2), value: model.step)
                }
            }
            .padding(.top, 20)
            .padding(.bottom, 12)

            // Main step content
            Group {
                switch model.step {
                case 0:
                    welcomeStep
                case 1:
                    setupModelsStep
                case 2:
                    permissionsStep
                default:
                    tryItStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 28)

            Divider()

            // Bottom navigation bar
            HStack {
                if model.step > 0 {
                    Button("Back") {
                        model.step -= 1
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                } else {
                    Text("100% On-Device · No CLI needed")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if model.step == 0 {
                    primaryButton("Get Started") {
                        model.step = 1
                    }
                } else if model.step == 1 {
                    if !state.engineStatus.isReady {
                        Button("Skip for now") {
                            model.step = 2
                        }
                        .font(.caption)
                        .buttonStyle(.link)
                        .padding(.trailing, 8)
                    }
                    primaryButton("Continue", disabled: !state.engineStatus.isReady) {
                        model.step = 2
                    }
                } else if model.step == 2 {
                    if !(state.hasMicrophonePermission && state.hasAccessibilityPermission) {
                        Button("Skip for now") {
                            model.step = 3
                        }
                        .font(.caption)
                        .buttonStyle(.link)
                        .padding(.trailing, 8)
                    }
                    primaryButton(
                        "Continue",
                        disabled: !(state.hasMicrophonePermission && state.hasAccessibilityPermission)
                    ) {
                        model.step = 3
                    }
                } else {
                    primaryButton("Start Using Rill") {
                        onFinish()
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 520, height: 470)
    }

    // MARK: - Step 0: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 4)
            if let path = Bundle.main.path(forResource: "rill-logo", ofType: "png"),
               let nsImg = NSImage(contentsOfFile: path) {
                Image(nsImage: nsImg)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 68, height: 68)
                    .cornerRadius(16)
                    .shadow(color: accentEmerald.opacity(0.25), radius: 14, y: 4)
            }

            Text("Welcome to Rill")
                .font(.system(size: 24, weight: .bold, design: .rounded))

            Text("Fast, private voice dictation for your Mac. Speak naturally and Rill cleans up punctuation, grammar, and lists — then pastes straight at your cursor.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 11) {
                featureRow(icon: "cpu", title: "100% On-Device AI", subtitle: "Everything runs locally on Apple Silicon. Zero cloud uploads.")
                featureRow(icon: "sparkles", title: "Automatic Cleanup & Lists", subtitle: "Removes filler words and formats spoken lists into clean bullets.")
                featureRow(icon: "wand.and.stars", title: "Speak-to-Edit Anywhere", subtitle: "Highlight any text and speak an edit to rewrite it in-place.")
            }
            .padding(14)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(12)

            Spacer(minLength: 4)
        }
    }

    // MARK: - Step 1: Local AI Setup

    private var setupModelsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Setting Up Local AI")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Rill automatically downloads its lightweight on-device voice & writing models once (~910 MB total). After this, it works completely offline.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 12) {
                setupStageRow(
                    title: "Prepare local AI runtime",
                    subtitle: "Automatic background setup — no Terminal needed",
                    state: runtimeStageState
                )
                setupStageRow(
                    title: "Voice recognition model (TinyASR · ~32 MB)",
                    subtitle: "Telegram TinyASR · ultra-fast on-device speech engine",
                    state: voiceModelStageState
                )
                setupStageRow(
                    title: "Writing & cleanup assistant",
                    subtitle: "Fixes punctuation, grammar, filler words & lists",
                    state: writingModelStageState
                )
            }
            .padding(14)
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(12)

            // Live status banner
            HStack(spacing: 10) {
                switch state.engineStatus {
                case .ready:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(accentEmerald)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Local AI is ready!")
                            .font(.subheadline.weight(.semibold))
                        Text("Click Continue to grant Microphone & Accessibility permissions.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                case .error(let msg):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Setup paused")
                            .font(.subheadline.weight(.semibold))
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button("Retry") {
                        onRetrySetup()
                    }
                    .font(.caption.weight(.semibold))
                default:
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.engineStatus.label)
                            .font(.subheadline.weight(.medium))
                        Text("First-time download takes ~1–2 minutes depending on your internet.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                (state.engineStatus.isReady ? accentEmerald : Color.secondary).opacity(0.10)
            )
            .cornerRadius(10)

            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Step 2: Permissions

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Allow Two Mac Permissions")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Rill never uploads your audio or screen. These permissions stay 100% on your Mac.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Microphone Card
            permissionCard(
                icon: "mic.fill",
                title: "Microphone Access",
                description: "Lets Rill hear your voice while you hold your shortcut.",
                granted: state.hasMicrophonePermission,
                buttonTitle: "Allow Microphone"
            ) {
                onRequestMicrophone()
            }

            // Accessibility Card
            permissionCard(
                icon: "cursorarrow.click.2",
                title: "Accessibility Access",
                description: "Lets Rill listen for Right ⌥ and paste cleaned text at your cursor.",
                granted: state.hasAccessibilityPermission,
                buttonTitle: "Open Accessibility"
            ) {
                _ = PasteManager.hasAccessibilityPermission(prompt: true)
                PasteManager.openAccessibilitySettings()
            }

            if !state.hasAccessibilityPermission {
                Text("Tip: In the Settings window that opens, toggle **Rill** ON (or click + and choose Rill from Applications). This page updates automatically.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)
            }

            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Step 3: Try It Live

    private var tryItStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Try Your First Dictation")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Click inside the box below, hold **Right Option (⌥)**, speak naturally, and release.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                shortcutBadge(keys: "Hold Right ⌥", desc: "Push-to-talk")
                shortcutBadge(keys: "⌥ + Space", desc: "Tap to start / stop")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Try saying:")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Text("“Um, I want to get three things done today: finish the slides, call Alex, and send the email.”")
                    .font(.caption)
                    .italic()
                    .foregroundColor(accentEmerald)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(accentEmerald.opacity(0.08))
            .cornerRadius(8)

            TextEditor(text: $model.tryItText)
                .font(.system(size: 13.5))
                .padding(6)
                .frame(height: 118)
                .background(Color(NSColor.textBackgroundColor))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.28), lineWidth: 1)
                )

            Text("Rill lives quietly in your top menu bar — click its icon anytime for History, Dictionary, or Voice Snippets.")
                .font(.caption)
                .foregroundColor(.secondary)

            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Helpers

    private enum StageProgress { case pending, active, done }

    private var runtimeStageState: StageProgress {
        switch state.engineStatus {
        case .ready: return .done
        case .loading(let s):
            if s.lowercased().contains("setting up") || s.lowercased().contains("installing") || s.lowercased().contains("starting") {
                return .active
            }
            return .done
        case .starting: return .active
        case .error: return .pending
        }
    }

    private var voiceModelStageState: StageProgress {
        switch state.engineStatus {
        case .ready: return .done
        case .loading(let s):
            let l = s.lowercased()
            if l.contains("voice") { return .active }
            if l.contains("writing") || l.contains("almost") { return .done }
            return .pending
        default: return .pending
        }
    }

    private var writingModelStageState: StageProgress {
        switch state.engineStatus {
        case .ready: return .done
        case .loading(let s):
            let l = s.lowercased()
            if l.contains("writing") || l.contains("almost") { return .active }
            return .pending
        default: return .pending
        }
    }

    private func setupStageRow(title: String, subtitle: String, state: StageProgress) -> some View {
        HStack(spacing: 12) {
            Group {
                switch state {
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(accentEmerald)
                        .font(.system(size: 17))
                case .active:
                    ProgressView()
                        .controlSize(.small)
                case .pending:
                    Image(systemName: "circle")
                        .foregroundColor(.secondary.opacity(0.45))
                        .font(.system(size: 16))
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
    }

    private func featureRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(accentEmerald)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func permissionCard(
        icon: String,
        title: String,
        description: String,
        granted: Bool,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(granted ? accentEmerald : .accentColor)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(accentEmerald)
            } else {
                Button(buttonTitle, action: action)
                    .controlSize(.small)
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.09))
        .cornerRadius(11)
    }

    private func shortcutBadge(keys: String, desc: String) -> some View {
        HStack(spacing: 6) {
            Text(keys)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.16))
                .cornerRadius(5)
            Text(desc)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func primaryButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(disabled ? .secondary : .black)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(disabled ? Color.secondary.opacity(0.22) : accentEmerald)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
