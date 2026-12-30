import AppKit
import SwiftUI

/// Native macOS frosted-glass vibrancy backdrop for the floating HUD.
struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

struct OverlayPillView: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 12) {
            switch state.phase {
            case .recording(let isEditMode):
                // Glowing mic orb
                ZStack {
                    Circle()
                        .fill((isEditMode ? Color.purple : Color(red: 1.0, green: 0.36, blue: 0.34)).opacity(0.28))
                        .frame(width: 24, height: 24)
                        .scaleEffect(1.0 + CGFloat(state.audioLevel) * 0.45)
                        .animation(.easeOut(duration: 0.08), value: state.audioLevel)
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: isEditMode
                                    ? [Color(red: 0.78, green: 0.52, blue: 1.0), Color(red: 0.54, green: 0.32, blue: 0.96)]
                                    : [Color(red: 1.0, green: 0.46, blue: 0.40), Color(red: 0.95, green: 0.24, blue: 0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 11, height: 11)
                        .shadow(color: (isEditMode ? Color.purple : Color.red).opacity(0.8), radius: 6)
                }

                EqualizerWaveform(level: state.audioLevel, isEditMode: isEditMode)

                Text(isEditMode ? "Edit Selection" : "Listening")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.95))

            case .processing(let isEditMode):
                ProgressView()
                    .controlSize(.small)
                    .tint(.white)
                Text(isEditMode ? "Editing..." : "Cleaning...")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.92))

            case .pasted:
                ZStack {
                    Circle()
                        .fill(Color(red: 0.20, green: 0.85, blue: 0.48).opacity(0.22))
                        .frame(width: 22, height: 22)
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(red: 0.30, green: 0.92, blue: 0.56))
                }
                Text("Pasted")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.95))

            case .error(let msg):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.25))
                    .font(.system(size: 14))
                Text(msg)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)

            case .idle:
                EmptyView()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.07, green: 0.08, blue: 0.11).opacity(0.58)
            }
            .clipShape(Capsule())
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.32),
                            Color.white.opacity(0.10),
                            Color.white.opacity(0.05)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 8)
        .padding(14) // Room for outer drop shadow so it never clips
        .fixedSize()
    }
}

struct EqualizerWaveform: View {
    let level: Float
    let isEditMode: Bool

    // Symmetrical 11-bar envelope for a smooth, organic Apple-style voice wave
    private let envelope: [CGFloat] = [0.28, 0.48, 0.72, 0.90, 1.0, 0.94, 1.0, 0.88, 0.68, 0.46, 0.28]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<envelope.count, id: \.self) { idx in
                let amp = CGFloat(level)
                let baseHeight: CGFloat = 4.0 + envelope[idx] * 2.5
                let dynamicHeight: CGFloat = amp * 20.0 * envelope[idx]
                let h = max(4, min(22, baseHeight + dynamicHeight))

                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        LinearGradient(
                            colors: isEditMode
                                ? [Color(red: 0.84, green: 0.68, blue: 1.0), Color.white.opacity(0.85)]
                                : [Color(red: 0.30, green: 0.92, blue: 0.56), Color.white.opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 3, height: h)
                    .animation(.interpolatingSpring(stiffness: 260, damping: 20), value: level)
            }
        }
        .frame(height: 22)
    }
}

@MainActor
final class OverlayPanelController {
    private var panel: NSPanel?
    private let state: AppState

    init(state: AppState) {
        self.state = state
    }

    func updateVisibility() {
        if state.phase == .idle {
            panel?.orderOut(nil)
            return
        }

        if panel == nil {
            createPanel()
        }

        positionBottomCenter()
        panel?.orderFrontRegardless()
    }

    private func createPanel() {
        let hostingView = NSHostingView(rootView: OverlayPillView(state: state))
        hostingView.sizingOptions = .intrinsicContentSize

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 74),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = hostingView
        self.panel = panel
    }

    private func positionBottomCenter() {
        guard let panel = panel else { return }
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }

        panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.contentView?.fittingSize ?? NSSize(width: 240, height: 72)
        let width = max(size.width, 180)
        let height = max(size.height, 68)

        let x = frame.midX - width / 2
        let y = frame.minY + 34
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }
}
