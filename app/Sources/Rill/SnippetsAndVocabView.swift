import SwiftUI

@MainActor
final class SnippetsDraft: ObservableObject {
    @Published var newWord: String = ""
    @Published var newTrigger: String = ""
    @Published var newExpansion: String = ""
}

struct SnippetsAndVocabView: View {
    @ObservedObject var state: AppState
    @ObservedObject var draft: SnippetsDraft

    var body: some View {
        TabView {
            // Custom Vocabulary tab
            VStack(alignment: .leading, spacing: 12) {
                Text("Custom Vocabulary")
                    .font(.headline)
                Text("Add names, brands, or words you use often so Rill spells them accurately every time.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack {
                    TextField("e.g. Kubernetes, Sarvam, Ananya", text: $draft.newWord)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addWord() }
                    Button("Add") { addWord() }
                        .disabled(draft.newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                List {
                    ForEach(state.vocabulary, id: \.self) { word in
                        HStack {
                            Text(word)
                                .font(.system(.body, design: .monospaced))
                            Spacer()
                            Button(role: .destructive) {
                                state.vocabulary.removeAll { $0 == word }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .listStyle(.inset)
            }
            .padding(16)
            .tabItem { Label("Dictionary", systemImage: "text.book.closed") }

            // Voice Snippets tab
            VStack(alignment: .leading, spacing: 12) {
                Text("Voice Snippets")
                    .font(.headline)
                Text("Say a short trigger phrase to expand it instantly into links, templates, or emails.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                VStack(spacing: 6) {
                    TextField("Spoken trigger (e.g. my calendly)", text: $draft.newTrigger)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField("Expanded text", text: $draft.newExpansion)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addSnippet() }
                        Button("Add") { addSnippet() }
                            .disabled(
                                draft.newTrigger.trimmingCharacters(in: .whitespaces).isEmpty ||
                                draft.newExpansion.trimmingCharacters(in: .whitespaces).isEmpty
                            )
                    }
                }

                List {
                    ForEach(state.snippets) { snippet in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\"\(snippet.trigger)\"")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.accentColor)
                                Text(snippet.expansion)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                state.snippets.removeAll { $0.id == snippet.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .listStyle(.inset)
            }
            .padding(16)
            .tabItem { Label("Snippets", systemImage: "bolt.fill") }
        }
        .frame(width: 420, height: 360)
    }

    private func addWord() {
        let trimmed = draft.newWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !state.vocabulary.contains(trimmed) {
            state.vocabulary.append(trimmed)
        }
        draft.newWord = ""
    }

    private func addSnippet() {
        let trig = draft.newTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let exp = draft.newExpansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trig.isEmpty, !exp.isEmpty else { return }
        state.snippets.append(VoiceSnippet(trigger: trig, expansion: exp))
        draft.newTrigger = ""
        draft.newExpansion = ""
    }
}
