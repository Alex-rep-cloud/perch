import AVFoundation
import Speech

/// Speech to text with Apple's on-device model. Audio is never saved and never leaves the Mac.
final class Voice {
    enum Event { case text(String), finished(String), failed(String) }
    enum Source { case microphone, file(URL), pushed([AVAudioPCMBuffer]) }
    private static let pause = 1000.0, noisyPause = 2200.0     // ms

    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var feed: AsyncStream<AVAudioPCMBuffer>.Continuation?
    private var emit: ((Event) -> Void)?
    private var run = 0, handsFree = true, patience = 8000.0
    private var text = "", began = 0.0, lastChange = 0.0, lastLoud = 0.0, floor: Float = 0.01
    var listening: Bool { lock.lock(); defer { lock.unlock() }; return feed != nil }

    /// "en-FR" has no model of its own, so take a sensible one of the same language.
    static func locale(_ wanted: String) async -> Locale? {
        let all = await SpeechTranscriber.supportedLocales
        if let l = all.first(where: { $0.identifier(.bcp47) == wanted }) { return l }
        let lang = String(wanted.prefix(2)), fallback = ["en": "en-GB", "fr": "fr-FR"][lang]
        return all.first { $0.identifier(.bcp47) == fallback } ?? all.first { $0.identifier(.bcp47).hasPrefix(lang) }
    }

    private static func transcriber(_ l: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: l, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    }

    static func installed(_ wanted: String) async -> Bool {
        guard let l = await locale(wanted) else { return false }
        return await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == l.identifier(.bcp47) }
    }
    /// Fetches the language from Apple if this Mac does not have it yet.
    static func install(_ wanted: String) async throws {
        guard let l = await locale(wanted) else { throw Fail("No on-device speech model for \(wanted).") }
        if let r = try await AssetInventory.assetInstallationRequest(supporting: [transcriber(l)]) { try await r.downloadAndInstall() }
    }

    /// `file` replaces the microphone in the self-test; everything after it is the same.
    func start(language: String, hints: [String], source: Source = .microphone, patience: Double = 8000, emit: @escaping (Event) -> Void) {
        cancel()
        let (stream, cont) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        lock.lock()
        run += 1; let me = run
        self.emit = emit; feed = cont; handsFree = true; text = ""; floor = 0.01
        began = nowMs(); lastChange = began; lastLoud = began
        self.patience = patience
        lock.unlock()
        if case .pushed(let before) = source { before.forEach { take($0, me) } }
        Task.detached(priority: .userInitiated) { [self] in
            do {
                if case .file(let u) = source { play(u, me) } else if case .microphone = source {
                    guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Fail("Perch may not use the microphone. Turn it on in System Settings > Privacy & Security > Microphone, or type.") }
                    guard current(me) else { return }
                    try microphone(me)          // first, so that no word is lost while the model loads
                }
                guard let l = await Self.locale(language) else { throw Fail("No on-device speech model for \(language).") }
                let t = Self.transcriber(l)
                guard await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == l.identifier(.bcp47) }) else { throw Fail("That voice language is not on this Mac yet. Choose it again in the Perch menu.") }
                let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .lingering))
                let ctx = AnalysisContext(); ctx.contextualStrings[.general] = hints
                try await a.setContext(ctx)
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Fail("The speech model is not ready.") }
                let reader = Task { [self] in
                    var fixed = ""
                    for try await r in t.results {
                        let s = String(r.text.characters)
                        if r.isFinal { fixed += s; heard(fixed, me) } else { heard(fixed + s, me) }
                    }
                }
                watchForPause(me)
                var conv: AVAudioConverter?
                try await a.start(inputSequence: stream.compactMap { b -> AnalyzerInput? in
                    if b.format == format { return AnalyzerInput(buffer: b) }
                    if conv == nil { conv = AVAudioConverter(from: b.format, to: format) }
                    guard let conv, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 32) else { return nil }
                    var used = false
                    conv.convert(to: out, error: nil) { _, st in if used { st.pointee = .noDataNow; return nil }; used = true; st.pointee = .haveData; return b }
                    return out.frameLength > 0 ? AnalyzerInput(buffer: out) : nil
                })
                while current(me) && listening { try await Task.sleep(for: .milliseconds(10)) }
                guard current(me) else { await a.cancelAndFinishNow(); reader.cancel(); return }
                try await a.finalizeAndFinishThroughEndOfInput()
                try await reader.value
                lock.lock(); let said = text.trimmingCharacters(in: .whitespacesAndNewlines); lock.unlock()
                end(me, .finished(said))
            } catch { end(me, .failed((error as? Fail)?.msg ?? error.localizedDescription)) }
        }
    }

    /// No more audio; the words so far are finished and reported.
    func finish() {
        lock.lock(); let e = engine, f = feed; engine = nil; feed = nil; lock.unlock()
        e?.inputNode.removeTap(onBus: 0); e?.stop(); f?.finish()
    }
    /// Forget everything; nothing is reported.
    func cancel() { lock.lock(); run += 1; emit = nil; lock.unlock(); finish() }
    /// Key held down: wait for its release, not for a pause.
    func hold() { lock.lock(); handsFree = false; lock.unlock() }

    private func current(_ me: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return run == me }
    private func end(_ me: Int, _ e: Event) {
        lock.lock(); let f = run == me ? emit : nil; if run == me { emit = nil }; lock.unlock()
        if f != nil { finish(); f?(e) }
    }
    private func heard(_ s: String, _ me: Int) {
        lock.lock()
        guard run == me, s != text else { lock.unlock(); return }
        text = s; lastChange = nowMs(); let f = emit
        lock.unlock()
        f?(.text(s.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private func microphone(_ me: Int) throws {
        let e = AVAudioEngine(), f = e.inputNode.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw Fail("No microphone found.") }
        e.inputNode.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in self?.take(b, me) }
        try e.start()
        lock.lock(); let ok = run == me && feed != nil; if ok { engine = e }; lock.unlock()
        if !ok { e.inputNode.removeTap(onBus: 0); e.stop() }       // cancelled while it was starting
    }

    static func level(_ b: AVAudioPCMBuffer) -> Float {
        var sum: Float = 0
        if let c = b.floatChannelData?[0] { for i in 0..<Int(b.frameLength) { sum += c[i] * c[i] } }
        return (sum / Float(max(1, b.frameLength))).squareRoot()
    }
    func push(_ b: AVAudioPCMBuffer) { lock.lock(); let me = run; lock.unlock(); take(b, me) }

    private func take(_ b: AVAudioPCMBuffer, _ me: Int) {
        let rms = Self.level(b); Feather.level = rms
        lock.lock()
        guard run == me else { lock.unlock(); return }
        floor = rms < floor ? rms * 0.5 + floor * 0.5 : floor * 1.002 + 0.000001      // follows the room's own noise
        if rms > max(floor * 4, 0.004) { lastLoud = nowMs() }
        let f = feed
        lock.unlock()
        f?.yield(b)
    }

    private func watchForPause(_ me: Int) {
        Task.detached { [self] in
            while true {
                try? await Task.sleep(for: .milliseconds(40))
                lock.lock()
                if run != me || feed == nil { lock.unlock(); return }
                let now = nowMs(), said = !text.isEmpty
                let over = handsFree && (said ? (now - max(lastChange, lastLoud) > Self.pause || now - lastChange > Self.noisyPause) : now - began > patience)
                lock.unlock()
                if over { finish(); return }
            }
        }
    }

    private func play(_ url: URL, _ me: Int) {
        Thread.detachNewThread { [self] in
            guard let f = try? AVAudioFile(forReading: url) else { return }
            let step = AVAudioFrameCount(f.processingFormat.sampleRate / 20)
            while listening && current(me) {        // real speed, then silence
                let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: step)!
                if f.framePosition < f.length { try? f.read(into: b, frameCount: step) } else { b.frameLength = step; memset(b.floatChannelData![0], 0, Int(step) * 4) }
                take(b, me); usleep(50_000)
            }
        }
    }
}
