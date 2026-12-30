import AppKit
import SwiftUI

@MainActor
final class LogViewerModel: ObservableObject {
    @Published var logText: String = ""
    private let logPath = "/tmp/rill_backend.log"

    func refresh(history: [DictationHistoryItem]) {
        var sections: [String] = []

        if !history.isEmpty {
            let formatter = DateFormatter()
            formatter.timeStyle = .medium
            formatter.dateStyle = .none
            let lines = history.prefix(15).map { item in
                let time = formatter.string(from: item.timestamp)
                let kind = item.wasEdit ? "Edit" : "Dictation"
                return "[\(time)] \(kind) (\(item.appName)): \(item.formattedText)"
            }
            sections.append("=== Recent Activity ===\n" + lines.joined(separator: "\n"))
        }

        if let raw = try? String(contentsOfFile: logPath, encoding: .utf8),
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let tail = raw.split(separator: "\n", omittingEmptySubsequences: false).suffix(80).joined(separator: "\n")
            sections.append("=== Engine Log ===\n" + tail)
        } else {
            sections.append("=== Engine Log ===\nNo engine logs yet.")
        }

        logText = sections.joined(separator: "\n\n")
    }

    func clearEngineLog() {
        try? "".write(toFile: logPath, atomically: true, encoding: .utf8)
        logText = "=== Engine Log ===\nLogs cleared."
    }
}

struct LogsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var model: LogViewerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Activity & Engine Logs")
                    .font(.headline)
                Spacer()
                Button("Refresh") {
                    model.refresh(history: state.history)
                }
                .font(.caption)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.logText, forType: .string)
                }
                .font(.caption)
                Button("Clear") {
                    model.clearEngineLog()
                }
                .font(.caption)
            }

            ScrollView {
                Text(model.logText)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
            }
            .background(Color.secondary.opacity(0.08))
            .cornerRadius(8)
        }
        .padding(14)
        .frame(width: 460, height: 320)
        .onAppear {
            model.refresh(history: state.history)
        }
    }
}
