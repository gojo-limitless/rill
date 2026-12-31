import AppKit
import Foundation
import ServiceManagement
import SwiftUI

enum LanguageStyle: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case hindi = "hindi"
    case hinglishToEnglish = "hinglish_to_english"
    case hinglishRoman = "hinglish_roman"
    case southIndic = "south_indic"
    case eastWestIndic = "east_west_indic"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "English"
        case .hindi: return "Hindi / Marathi / Urdu"
        case .hinglishToEnglish: return "Hindi → English"
        case .hinglishRoman: return "Hinglish (Roman)"
        case .southIndic: return "Tamil / Telugu / Kannada / Malayalam"
        case .eastWestIndic: return "Gujarati / Bengali / Punjabi / Odia"
        }
    }

    var tinyASRPack: String {
        switch self {
        case .auto: return "en-es-it-pt"
        case .hindi, .hinglishToEnglish, .hinglishRoman: return "hi-mr-ur"
        case .southIndic: return "ta-te-kn-ml"
        case .eastWestIndic: return "gu-bn-pa-si-or-as"
        }
    }

    var backendStyle: String {
        switch self {
        case .hinglishToEnglish: return "hinglish_to_english"
        case .hinglishRoman: return "hinglish_roman"
        default: return "auto"
        }
    }
}

enum WritingEngineTier: String, CaseIterable, Identifiable, Codable {
    case lite = "lite"
    case standard = "standard"
    case enhanced = "enhanced"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lite: return "Ultra-Light (TinyASR Only)"
        case .standard: return "Standard (Light)"
        case .enhanced: return "Enhanced (Gemma 4)"
        }
    }
}

enum OverlayStyle: String, CaseIterable, Identifiable, Codable {
    case standard = "standard"
    case compact = "compact"
    case off = "off"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .compact: return "Compact"
        case .off: return "Off"
        }
    }
}

enum DictationMode: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case clean = "clean"
    case bullets = "bullets"
    case raw = "raw"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .clean: return "Clean"
        case .bullets: return "Bullets"
        case .raw: return "Raw"
        }
    }
}

enum AppContextKind: String, Codable {
    case general = "general"
    case chat = "chat"
    case email = "email"
    case code = "code"

    var label: String {
        switch self {
        case .general: return "Auto"
        case .chat: return "Chat"
        case .email: return "Mail"
        case .code: return "Code"
        }
    }

    static func detectFrontmost() -> (appName: String, context: AppContextKind) {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return ("Mac", .general)
        }
        let name = app.localizedName ?? "App"
        let bundle = (app.bundleIdentifier ?? "").lowercased()

        let chatIds = ["slack", "discord", "mobilesms", "whatsapp", "telegram", "messages", "teams", "signal"]
        if chatIds.contains(where: { bundle.contains($0) }) {
            return (name, .chat)
        }

        let emailIds = ["apple.mail", "superhuman", "spark", "mimestream", "outlook", "thunderbird"]
        if emailIds.contains(where: { bundle.contains($0) }) {
            return (name, .email)
        }

        let codeIds = ["cursor", "vscode", "xcode", "terminal", "iterm", "warp", "ghostty", "zed", "jetbrains", "antigravity", "windsurf"]
        if codeIds.contains(where: { bundle.contains($0) }) {
            return (name, .code)
        }

        return (name, .general)
    }
}

struct VoiceSnippet: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var trigger: String
    var expansion: String
}

struct DictationHistoryItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var rawText: String
    var formattedText: String
    var mode: String = "auto"
    var appName: String = "Mac"
    var sttMs: Int = 0
    var cleanupMs: Int = 0
    var wasEdit: Bool = false

    var totalMs: Int { sttMs + cleanupMs }

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        rawText: String,
        formattedText: String,
        mode: String = "auto",
        appName: String = "Mac",
        sttMs: Int = 0,
        cleanupMs: Int = 0,
        wasEdit: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.rawText = rawText
        self.formattedText = formattedText
        self.mode = mode
        self.appName = appName
        self.sttMs = sttMs
        self.cleanupMs = cleanupMs
        self.wasEdit = wasEdit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.timestamp = (try? c.decodeIfPresent(Date.self, forKey: .timestamp)) ?? Date()
        self.formattedText = (try? c.decodeIfPresent(String.self, forKey: .formattedText)) ?? ""
        self.rawText = (try? c.decodeIfPresent(String.self, forKey: .rawText)) ?? self.formattedText
        self.mode = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? "auto"
        self.appName = (try? c.decodeIfPresent(String.self, forKey: .appName)) ?? "Mac"
        self.sttMs = (try? c.decodeIfPresent(Int.self, forKey: .sttMs)) ?? 0
        self.cleanupMs = (try? c.decodeIfPresent(Int.self, forKey: .cleanupMs)) ?? 0
        self.wasEdit = (try? c.decodeIfPresent(Bool.self, forKey: .wasEdit)) ?? false
    }
}

enum DictationPhase: Equatable {
    case idle
    case recording(isEditMode: Bool)
    case processing(isEditMode: Bool)
    case pasted(String)
    case error(String)
}

enum EngineStatus: Equatable {
    case starting
    case loading(String)
    case ready
    case error(String)

    var label: String {
        switch self {
        case .starting: return "Starting Local AI..."
        case .loading(let stage): return stage
        case .ready: return "Local AI · Ready"
        case .error(let msg): return "Error: \(msg)"
        }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var engineStatus: EngineStatus = .starting
    @Published var phase: DictationPhase = .idle
    @Published var audioLevel: Float = 0.0

    @Published var mode: DictationMode = .auto {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "rill.mode") }
    }
    @Published var languageStyle: LanguageStyle = .auto {
        didSet { UserDefaults.standard.set(languageStyle.rawValue, forKey: "rill.languageStyle") }
    }
    @Published var writingEngine: WritingEngineTier = .standard {
        didSet { UserDefaults.standard.set(writingEngine.rawValue, forKey: "rill.writingEngine") }
    }
    @Published var enhancedDownloaded: Bool = false
    @Published var enhancedSizeMB: Int = 0
    @Published var appAwareTone: Bool = true {
        didSet { UserDefaults.standard.set(appAwareTone, forKey: "rill.appAwareTone") }
    }
    @Published var speakToEditEnabled: Bool = true {
        didSet { UserDefaults.standard.set(speakToEditEnabled, forKey: "rill.speakToEdit") }
    }
    @Published var keepInClipboard: Bool = true {
        didSet { UserDefaults.standard.set(keepInClipboard, forKey: "rill.keepInClipboard") }
    }
    @Published var soundEffectsEnabled: Bool = true {
        didSet { UserDefaults.standard.set(soundEffectsEnabled, forKey: "rill.soundEffectsEnabled") }
    }
    @Published var autoSleepAI: Bool = true {
        didSet { UserDefaults.standard.set(autoSleepAI, forKey: "rill.autoSleepAI") }
    }
    @Published var overlayStyle: OverlayStyle = .standard {
        didSet { UserDefaults.standard.set(overlayStyle.rawValue, forKey: "rill.overlayStyle") }
    }
    @Published var launchAtLogin: Bool = false
    @Published var availableUpdate: AvailableUpdate? = nil

    @Published var vocabulary: [String] = [] {
        didSet { saveCodable(vocabulary, key: "rill.vocabulary") }
    }
    @Published var snippets: [VoiceSnippet] = [] {
        didSet { saveCodable(snippets, key: "rill.snippets") }
    }
    @Published var history: [DictationHistoryItem] = [] {
        didSet { saveCodable(history, key: "rill.history") }
    }
    @Published var lifetimeWordsDictated: Int = 0 {
        didSet { UserDefaults.standard.set(lifetimeWordsDictated, forKey: "rill.lifetimeWordsDictated") }
    }

    @Published var hasMicrophonePermission: Bool = false
    @Published var hasAccessibilityPermission: Bool = false
    @Published var hasCompletedOnboarding: Bool = false {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "rill.hasCompletedOnboarding") }
    }

    var totalWordsDictated: Int {
        history.reduce(0) { $0 + $1.formattedText.split(separator: " ").count }
    }

    var milestoneInfo: (badge: String, nextTarget: Int, progress: Double) {
        let count = lifetimeWordsDictated
        let tiers: [(min: Int, next: Int, label: String)] = [
            (0, 100, "First Spark"),
            (100, 500, "In the Flow"),
            (500, 1_000, "Smooth Talker"),
            (1_000, 5_000, "1K Club"),
            (5_000, 10_000, "5K Writer"),
            (10_000, 25_000, "10K Author"),
            (25_000, 50_000, "25K Novelist"),
            (50_000, 100_000, "50K Legend"),
            (100_000, 250_000, "100K Master")
        ]
        for tier in tiers.reversed() {
            if count >= tier.min {
                let span = Double(max(1, tier.next - tier.min))
                let pct = min(1.0, max(0.0, Double(count - tier.min) / span))
                return (tier.label, tier.next, pct)
            }
        }
        return ("First Spark", 100, 0.0)
    }

    var averageLatencyMs: Int? {
        let valid = history.map(\.totalMs).filter { $0 > 0 }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / valid.count
    }

    init() {
        let d = UserDefaults.standard
        if let rawMode = d.string(forKey: "rill.mode"), let m = DictationMode(rawValue: rawMode) {
            self.mode = m
        }
        if let rawLang = d.string(forKey: "rill.languageStyle"), let l = LanguageStyle(rawValue: rawLang) {
            self.languageStyle = l
        }
        if let rawEngine = d.string(forKey: "rill.writingEngine"), let e = WritingEngineTier(rawValue: rawEngine) {
            self.writingEngine = e
        }
        if d.object(forKey: "rill.appAwareTone") != nil {
            self.appAwareTone = d.bool(forKey: "rill.appAwareTone")
        }
        if d.object(forKey: "rill.speakToEdit") != nil {
            self.speakToEditEnabled = d.bool(forKey: "rill.speakToEdit")
        }
        if d.object(forKey: "rill.keepInClipboard") != nil {
            self.keepInClipboard = d.bool(forKey: "rill.keepInClipboard")
        }
        if d.object(forKey: "rill.soundEffectsEnabled") != nil {
            self.soundEffectsEnabled = d.bool(forKey: "rill.soundEffectsEnabled")
        }
        if d.object(forKey: "rill.autoSleepAI") != nil {
            self.autoSleepAI = d.bool(forKey: "rill.autoSleepAI")
        }
        if let rawOverlay = d.string(forKey: "rill.overlayStyle"), let ov = OverlayStyle(rawValue: rawOverlay) {
            self.overlayStyle = ov
        }

        if let savedVocab: [String] = loadCodable(key: "rill.vocabulary") {
            self.vocabulary = savedVocab
        } else {
            self.vocabulary = ["Rill", "MLX", "Parakeet", "Qwen", "GitHub"]
        }

        if let savedSnippets: [VoiceSnippet] = loadCodable(key: "rill.snippets") {
            self.snippets = savedSnippets
        } else {
            self.snippets = [
                VoiceSnippet(trigger: "my github", expansion: "https://github.com/"),
                VoiceSnippet(trigger: "pr checklist", expansion: "- [ ] Tested locally\n- [ ] Updated README\n- [ ] Ready for review")
            ]
        }

        if let savedHistory: [DictationHistoryItem] = loadCodable(key: "rill.history") {
            self.history = savedHistory
        }
        let savedLifetime = d.integer(forKey: "rill.lifetimeWordsDictated")
        let historyWords = self.history.reduce(0) { $0 + $1.formattedText.split(whereSeparator: { $0.isWhitespace }).count }
        self.lifetimeWordsDictated = max(savedLifetime, historyWords)
        self.hasCompletedOnboarding = d.bool(forKey: "rill.hasCompletedOnboarding")
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Keep UI synced with actual system registration state
        }
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func recordHistory(_ item: DictationHistoryItem) {
        let addedWords = item.formattedText.split(whereSeparator: { $0.isWhitespace }).count
        if addedWords > 0 {
            lifetimeWordsDictated += addedWords
        }
        history.insert(item, at: 0)
        if history.count > 25 {
            history = Array(history.prefix(25))
        }
    }

    func snippetDictionary() -> [String: String] {
        var map: [String: String] = [:]
        for s in snippets where !s.trigger.trimmingCharacters(in: .whitespaces).isEmpty {
            map[s.trigger.trimmingCharacters(in: .whitespaces)] = s.expansion
        }
        return map
    }

    private func saveCodable<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func loadCodable<T: Decodable>(key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
