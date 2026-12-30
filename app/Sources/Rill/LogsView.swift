import AppKit
import SwiftUI

@MainActor
final class LogViewerModel: ObservableObject {
    @Published var engineLogText: String = ""
    private var logPath: String { BackendManager.privateLogFileURL.path }

    func refresh() {
        if let raw = try? String(contentsOfFile: logPath, encoding: .utf8),
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let tail = raw.split(separator: "\n", omittingEmptySubsequences: false).suffix(100).joined(separator: "\n")
            engineLogText = tail
        } else {
            engineLogText = "No engine logs yet."
        }
    }

    func clearEngineLog() {
        try? "".write(toFile: logPath, atomically: true, encoding: .utf8)
        engineLogText = "Logs cleared."
    }
}

struct LogsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var model: LogViewerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Engine Logs")
                        .font(.headline)
                    Text("Technical diagnostics only — your dictations are never included when copying logs.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Refresh") {
                    model.refresh()
                }
                .font(.caption)
                Button("Copy Engine Log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.engineLogText, forType: .string)
                }
                .font(.caption)
                Button("Clear") {
                    model.clearEngineLog()
                }
                .font(.caption)
            }

            ScrollView {
                Text(model.engineLogText)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
            }
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(8)
        }
        .padding(14)
        .frame(width: 480, height: 320)
        .onAppear {
            model.refresh()
        }
    }
}
