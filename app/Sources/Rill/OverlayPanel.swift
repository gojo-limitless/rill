import AppKit
import SwiftUI

struct ObsidianEqualizer: View {
    let level: Float
    let isEditMode: Bool

    private let envelope: [CGFloat] = [0.28, 0.50, 0.76, 0.92, 1.0, 0.88, 1.0, 0.90, 0.74, 0.48, 0.28]

    var body: some View {
        HStack(spacing: 3.2) {
            ForEach(0..<envelope.count, id: \.self) { idx in
                let amp = CGFloat(level)
                let baseH: CGFloat = 4.5 + envelope[idx] * 2.5
                let dynH: CGFloat = amp * 19.0 * envelope[idx]
                let h = max(4.5, min(22, baseH + dynH))

                RoundedRectangle(cornerRadius: 1.8)
                    .fill(
                        isEditMode
                            ? Color(red: 0.78, green: 0.52, blue: 1.0)
                            : Color(red: 0.30, green: 0.92, blue: 0.56)
                    )
                    .frame(width: 3.2, height: h)
                    .animation(.interpolatingSpring(stiffness: 270, damping: 20), value: level)
            }
        }
        .frame(height: 22)
    }
}

struct OverlayPillView: View {
    @ObservedObject var state: AppState

    private var accentColor: Color {
        switch state.phase {
        case .recording(let isEditMode), .processing(let isEditMode):
            return isEditMode
                ? Color(red: 0.78, green: 0.52, blue: 1.0)
                : Color(red: 0.30, green: 0.92, blue: 0.56)
        case .error:
            return Color(red: 1.0, green: 0.78, blue: 0.25)
        default:
            return Color(red: 0.30, green: 0.92, blue: 0.56)
        }
    }

    var body: some View {
        ZStack {
            // Soft diffused ambient emerald/violet under-glow
            Ellipse()
                .fill(accentColor.opacity(0.24))
                .frame(width: 170, height: 34)
                .blur(radius: 18)
                .offset(y: 12)

            HStack(spacing: 12) {
                switch state.phase {
                case .recording(let isEditMode):
                    ObsidianEqualizer(level: state.audioLevel, isEditMode: isEditMode)
                    Text(isEditMode ? "Edit Selection" : "Listening")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.96))

                case .processing(let isEditMode):
                    ProgressView()
                        .controlSize(.small)
                        .tint(accentColor)
                    Text(isEditMode ? "Editing..." : "Cleaning...")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.94))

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
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.96))

                case .error(let msg):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.25))
                        .font(.system(size: 13.5))
                    Text(msg)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(1)
                        .truncationMode(.tail)

                case .idle:
                    EmptyView()
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 46)
            .background(
                Capsule()
                    .fill(Color(red: 0.03, green: 0.035, blue: 0.045).opacity(0.97))
            )
            .overlay(
                Capsule()
                    .strokeBorder(accentColor.opacity(0.32), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.55), radius: 16, x: 0, y: 7)
        }
        // Generous invisible margin so both the ambient glow and drop shadow fade seamlessly to 0%
        .padding(40)
        .fixedSize()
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
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 126),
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
        let size = panel.contentView?.fittingSize ?? NSSize(width: 280, height: 126)
        let width = max(size.width, 180)
        let height = max(size.height, 126)

        let x = frame.midX - width / 2
        let y = frame.minY + 2
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }
}
