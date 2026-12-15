import AVFoundation
import SwiftUI
import MediaPlayer
import NaturalLanguage
import Observation

// Reads the section out loud, sentence by sentence, following along on the page. The system's speech engine and its
// language and sentence recognition do the work; the lock screen and headphones can pause, skip and resume.
@MainActor
@Observable
final class ReadAloud: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var active = false
    private(set) var speaking = false
    private(set) var sentenceIndex = 0
    private(set) var voiceLanguage: String?
    private(set) var missingVoice = false

    private let synth = AVSpeechSynthesizer()
    private var sentences: [Range<Int>] = []
    private var text: [Character] = []
    private var current = 0
    private weak var book: BookModel?
    private var languageBefore: String?
    // the utterance that is being read now, to ignore the end of one that was stopped
    private var generation = 0

    init(book: BookModel) {
        self.book = book
        super.init()
        synth.delegate = self
    }

    var supportedLanguages: [String] { ["ro", "en", "fr", "de", "es", "it", "pt", "nl", "pl", "cs", "sv", "da", "ru", "tr", "hu"] }

    // MARK: control

    func start(from offset: Int = 0) async {
        guard book != nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        active = true
        await load(offset: offset)
        remoteCommands()
        speak(current)
    }

    func stop() {
        generation += 1
        synth.stopSpeaking(at: .immediate)
        active = false
        speaking = false
        book?.setSpeech(nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func toggle() {
        if synth.isPaused { synth.continueSpeaking(); speaking = true }
        else if synth.isSpeaking { synth.pauseSpeaking(at: .word); speaking = false }
        else { speak(current) }
        nowPlaying()
    }

    func skip(_ delta: Int) { speak(min(max(current + delta, 0), max(sentences.count - 1, 0))) }

    // after the book moved to another section while reading: carry on from its start
    func sectionChanged() async {
        guard active else { return }
        generation += 1
        synth.stopSpeaking(at: .immediate)
        await load(offset: 0)
        speak(0)
    }

    private func load(offset: Int) async {
        guard let book else { return }
        let string = book.sectionText()
        text = Array(string)
        sentences = []
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = string
        tokenizer.enumerateTokens(in: string.startIndex..<string.endIndex) { range, _ in
            let a = string.distance(from: string.startIndex, to: range.lowerBound)
            let b = string.distance(from: string.startIndex, to: range.upperBound)
            if !string[range].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sentences.append(a..<b) }
            return true
        }
        current = sentences.firstIndex { $0.upperBound > offset } ?? 0
        voiceLanguage = chooseLanguage(asked: book.settings.ttsLanguage, book: book.language, text: string)
        if let code = voiceLanguage {
            languageBefore = code
            missingVoice = !AVSpeechSynthesisVoice.speechVoices().contains { $0.language.hasPrefix(code) }
        }
    }

    // MARK: speaking

    private func speak(_ index: Int) {
        guard let book, sentences.indices.contains(index) else { finishedSection(); return }
        generation += 1
        let mine = generation
        synth.stopSpeaking(at: .immediate)
        current = index
        sentenceIndex = index
        let range = sentences[index]
        let utterance = AVSpeechUtterance(string: String(text[range]))
        utterance.rate = rate(book.settings.ttsSpeed)
        if let code = voiceLanguage, let voice = bestVoice(code) { utterance.voice = voice }
        utterance.postUtteranceDelay = 0.05
        utteranceGeneration[ObjectIdentifier(utterance)] = mine
        synth.speak(utterance)
        speaking = true
        highlight(range)
        nowPlaying()
    }

    private var utteranceGeneration: [ObjectIdentifier: Int] = [:]

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let gen = utteranceGeneration.removeValue(forKey: id), gen == generation, active else { return }
            speak(current + 1)
        }
    }

    private func finishedSection() {
        guard let book, active else { return }
        if book.settings.ttsAutoNext, book.section < book.sections - 1 {
            book.open(section: book.section + 1, position: .start)
        } else {
            stop()
        }
    }

    private func highlight(_ range: Range<Int>) {
        guard let book else { return }
        let page = book.setSpeech(range)
        if book.settings.ttsFollow, let page, page != book.page { book.goTo(page: page, animated: true) }
    }

    // the voice is picked by the book's language (or the one asked for), and the best quality the phone has for it
    private func bestVoice(_ code: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(code) }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: code)
    }

    // 1.0 is the usual pace of the system voice
    private func rate(_ speed: Double) -> Float {
        let base = AVSpeechUtteranceDefaultSpeechRate
        let scaled = Float(speed) * base
        return min(max(scaled, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
    }

    // what the reader asked for, else what the text is (recognised by the system), else what the book says it is
    private func chooseLanguage(asked: String, book: String, text: String) -> String? {
        if supportedLanguages.contains(asked) { return asked }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = supportedLanguages.map { NLLanguage($0) }
        recognizer.processString(String(text.prefix(24_000)))
        let detected = recognizer.languageHypotheses(withMaximum: 1).first
        let bookCode = book.split(whereSeparator: { "-_".contains($0) }).first.map(String.init)?.lowercased()
        if let d = detected, d.value > 0.6 { return d.key.rawValue }
        return bookCode.flatMap { supportedLanguages.contains($0) ? $0 : nil } ?? languageBefore
    }

    // MARK: lock screen

    private var commandsSet = false

    private func remoteCommands() {
        guard !commandsSet else { return }
        commandsSet = true
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(1) }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-1) }; return .success }
    }

    private func nowPlaying() {
        guard let book else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: book.reader.title,
            MPMediaItemPropertyArtist: book.reader.loaded?.info.seriesName ?? "",
            MPNowPlayingInfoPropertyPlaybackRate: speaking ? 1.0 : 0.0,
        ]
    }
}

// the controls that float over the page while it reads
struct ReadAloudBar: View {
    let aloud: ReadAloud
    let book: BookModel
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 18) {
            Button { aloud.skip(-1) } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous sentence")
            Button { aloud.toggle() } label: { Image(systemName: aloud.speaking ? "pause.fill" : "play.fill").font(.title2) }
                .accessibilityLabel(aloud.speaking ? "Pause" : "Play")
            Button { aloud.skip(1) } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next sentence")
            Menu {
                @Bindable var s = app.settings
                Picker("Speed", selection: $s.v.ttsSpeed) {
                    ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { Text(String(format: "%.2gx", $0)).tag($0) }
                }
                Toggle("Follow along", isOn: $s.v.ttsFollow)
                Toggle("Continue with the next section", isOn: $s.v.ttsAutoNext)
            } label: { Image(systemName: "speedometer") }
            Button { aloud.stop() } label: { Image(systemName: "xmark") }.accessibilityLabel("Stop reading aloud")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .glassSurface(in: .capsule)
        if aloud.missingVoice {
            Text("This phone has no voice for that language yet. Klover uses the usual one.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
