import AppKit
import SwiftUI

/// Live 60fps glowing fluid sine-wave ribbon driven by microphone amplitude.
struct FluidWaveRibbon: View {
    let level: Float
    let isEditMode: Bool

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let midY = size.height / 2
                let width = size.width
                // Smooth organic amplitude: gentle breathing ripple when quiet, lively wave when speaking
                let amp = max(2.2, min(11.5, 2.4 + CGFloat(level) * 11.5))

                var path = Path()
                let steps = 80
                for s in 0...steps {
                    let u = CGFloat(s) / CGFloat(steps)
                    let x = u * width
                    // Smooth Hanning-style taper to 0 at both ends
                    let taper = sin(u * .pi)
                    let primary = sin(u * .pi * 5.0 - CGFloat(t * 7.5))
                    let harmonic = 0.35 * sin(u * .pi * 8.5 + CGFloat(t * 4.8))
                    let y = midY + (primary + harmonic) * amp * taper
                    if s == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }

                let glowColor = isEditMode
                    ? Color(red: 0.78, green: 0.52, blue: 1.0).opacity(0.32)
                    : Color(red: 0.30, green: 0.92, blue: 0.56).opacity(0.30)

                let strokeGradient = GraphicsContext.Shading.linearGradient(
                    Gradient(
                        colors: isEditMode
                            ? [
                                Color(red: 0.78, green: 0.52, blue: 1.0).opacity(0.55),
                                Color(red: 0.90, green: 0.78, blue: 1.0),
                                Color(red: 0.78, green: 0.52, blue: 1.0).opacity(0.55)
                            ]
                            : [
                                Color(red: 0.30, green: 0.92, blue: 0.56).opacity(0.55),
                                Color(red: 0.58, green: 0.98, blue: 0.76),
                                Color(red: 0.30, green: 0.92, blue: 0.56).opacity(0.55)
                            ]
                    ),
                    startPoint: CGPoint(x: 0, y: midY),
                    endPoint: CGPoint(x: width, y: midY)
                )

                // Soft outer glow stroke
                context.stroke(
                    path,
                    with: .color(glowColor),
                    style: StrokeStyle(lineWidth: 6.5, lineCap: .round, lineJoin: .round)
                )
                // Crisp luminous core ribbon
                context.stroke(
                    path,
                    with: strokeGradient,
                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .frame(width: 196, height: 24)
    }
}

struct OverlayPillView: View {
    @ObservedObject var state: AppState

    var body: some View {
        HStack(spacing: 11) {
            switch state.phase {
            case .recording(let isEditMode):
                Circle()
                    .fill(
                        isEditMode
                            ? Color(red: 0.78, green: 0.52, blue: 1.0)
                            : Color(red: 0.98, green: 0.35, blue: 0.33)
                    )
                    .frame(width: 8.5, height: 8.5)
                    .shadow(
                        color: (isEditMode ? Color.purple : Color(red: 1.0, green: 0.35, blue: 0.33)).opacity(0.75),
                        radius: 4
                    )

                FluidWaveRibbon(level: state.audioLevel, isEditMode: isEditMode)

                if isEditMode {
                    Text("Edit")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(red: 0.88, green: 0.76, blue: 1.0))
                }

            case .processing(let isEditMode):
                ProgressView()
                    .controlSize(.small)
                    .tint(Color(red: 0.30, green: 0.92, blue: 0.56))
                Text(isEditMode ? "Editing..." : "Cleaning...")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.92))

            case .pasted:
                ZStack {
                    Circle()
                        .fill(Color(red: 0.20, green: 0.85, blue: 0.48).opacity(0.20))
                        .frame(width: 20, height: 20)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(red: 0.30, green: 0.92, blue: 0.56))
                }
                Text("Pasted")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.95))

            case .error(let msg):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.78, blue: 0.25))
                    .font(.system(size: 13))
                Text(msg)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)

            case .idle:
                EmptyView()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .background(
            Capsule()
                .fill(Color(red: 0.07, green: 0.08, blue: 0.11).opacity(0.90))
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.24),
                            Color.white.opacity(0.08),
                            Color.white.opacity(0.05)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.9
                )
        )
        // Wide, feathered shadow with generous transparent margin so it never clips into a box
        .shadow(color: Color.black.opacity(0.42), radius: 16, x: 0, y: 6)
        .padding(36)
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
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 110),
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
        let size = panel.contentView?.fittingSize ?? NSSize(width: 310, height: 110)
        let width = max(size.width, 180)
        let height = max(size.height, 110)

        let x = frame.midX - width / 2
        // Account for 36pt invisible shadow margin so the pill sits cleanly ~36pt above the dock/bottom edge
        let y = frame.minY + 4
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }
}
