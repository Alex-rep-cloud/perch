import AVFoundation

enum Wake {
    // How the speech model writes "Perch" for different voices. Only counted at the start of a sentence.
    private static let re = try! NSRegularExpression(pattern: "^\\W*(?:(?:hey|hi|hello|ok|okay|they|a|hé|dis|salut|bonjour)\\W+)?(?:perch|perched|perche|perches|purge|urge|pearch|birch|perk)\\b[\\s,.!?…]*", options: .caseInsensitive)
    /// The words after the name, or nil when the sentence does not start with it.
    static func strip(_ s: String) -> String? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
        return String(s[r.upperBound...])
    }
    private static func plain(_ s: String) -> String {
        (strip(s) ?? s).lowercased().filter { $0.isLetter || $0 == " " }.split(separator: " ").joined(separator: " ")
    }
    static func isStop(_ s: String) -> Bool { ["stop", "wait", "cancel", "hold on", "stop it", "no stop", "stop stop", "arrête", "attends", "annule", "stop perch"].contains(plain(s)) }
    /// "Stop" may still become "stop listening".
    static func mayGoOn(_ s: String) -> Bool { ["stop", "arrête", "stop stop"].contains(plain(s)) }

    // MARK: "stop listening", anywhere in what is said

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: .caseInsensitive) }
    private static let q = "['’ʼ]?"
    // With what belongs to it: "to me", "for now", "until I call you", up to the next comma or "and".
    private static let enough = re("\\bstop\\s+listening\\b(?:\\s+(?:to|for|until|till|while|because)\\b(?:(?!\\s+(?:and|then)\\b)[^,.;!?])*)?"
        + "|\\barr[êe]t(?:e|es|ez|er|é)\\s+(?:(?:donc|maintenant|tout de suite|s\(q)il (?:te|vous) pla[iî]t)\\s+)?(?:de\\s+m\\s*\(q)\\s*|de\\s+nous\\s+|de\\s+|d\\s*\(q)\\s*|l\\s*\(q)\\s*)[ée]cout(?:er|ez|é|e)\\b"
        + "(?:\\s+(?:la|le|les|ce|cette|ces|mon|ma|mes|jusqu\(q)\\w+|pendant|pour|tant|parce|car)\\b(?:(?!\\s+(?:et|puis|mais)\\b)[^,.;!?])*)?")
    // "Don't stop listening", "tu ne dois pas arrêter d'écouter". ("N'arrête pas d'écouter" does not match in the first place.)
    private static let not = re("(?<!why )(?:\\b\\w+n['’ʼ]t|\\b(?:dont|didnt|doesnt|not|never|cannot|cant|did))\\b(?:\\s+(?:ever|you|yet|just|want|need|to|please|it|have|should|like|really|actually|even|perch|i|say|said|tell|told|always|now|supposed)\\b)*\\s*$"
        + "|\\b(?:pas|jamais|sans)\\b(?:\\s+(?:que|tu|vous|besoin|envie|encore|surtout|jamais|de|d['’ʼ]|qu['’ʼ]\\w+)(?=\\W|$|\\w))*\\s*$")
    private static let clause = re("[,.;!?]|\\b(?:and|then|but|et|puis|mais)\\b")
    private static let polite = "ok(?:ay)?|all ?right|please|thanks(?: a lot| so much| very much)?|thank you(?: so much| very much)?|merci(?: beaucoup| bien)?|s\(q)il (?:te|vous) pla[iî]t|stp|perch"
    private static let lead = re("(?:^|[\\s,;]+)(?:\(polite)|you (?:can|could|may|should|must|need to|have to)|(?:can|could|would|will) you|(?:i|we) (?:want|need|would like) you to|i\(q)d like you to|it\(q)s time to|just|now|then|and|also|so|after that|"
        + "tu (?:peux|pourrais|devrais|dois|vas)|(?:peux|pourrais|veux)[- ]tu|vous (?:pouvez|pourriez)|(?:pouvez|pourriez)[- ]vous|(?:je veux|je voudrais|j\(q)aimerais|il faut) que (?:tu|vous)|il faut|maintenant|ensuite|après|et|puis|alors|donc|aussi)[\\s,;]*$")
    private static let trail = re("^[\\s,.;!?]*(?:(?:\(polite)|now|and|then|also|anymore|any more|maintenant|ensuite|et|puis)\\b[\\s,.;!?]*)+")
    private static let filler = re("^(?:\\W*\\b(?:\(polite)|right|great|good(?: job)?|perfect|cool|nice|fine|awesome|well(?: done)?|so|hey|hi|now|then|just|that\(q)s (?:all|it|enough|good|great|perfect|fine)|that is (?:all|it)|for (?:now|today)|(?:good ?)?bye|(?:i\(q)m|we\(q)re) (?:done|finished)|"
        + "go to sleep|um|uh|euh|hum|hmm|c\(q)est (?:tout|bon|parfait|fini|bien)|pour (?:aujourd\(q)hui|l\(q)instant|le moment)|voilà|voila|d\(q)accord|super|parfait|bon|bien|alors|bah|ben|au revoir|maintenant|allez|enfin|bonne (?:journée|soirée|nuit))\\b)*\\W*$")
    // Looser words also turn up in ordinary requests, so they count only on their own.
    private static let bye = re("^\\W*(?:(?:\(polite)|great|perfect|super|parfait|voilà|bon|d\(q)accord)\\b\\W*)*(?:(?:good ?)?bye|that\(q)s all|go to sleep|c\(q)est tout|au revoir)\\b(?:\\W*(?:\(polite)|for now|pour l\(q)instant|(?:good ?)?bye|au revoir)\\b)*\\W*$")

    /// Nil: go on listening. Else the conversation ends, and this is what was asked besides, if anything.
    static func farewell(_ said: String) -> String? {
        let said = said.precomposedStringWithCanonicalMapping, s = strip(said) ?? said
        func has(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
        if has(bye, s) { return "" }
        let hits = enough.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s) }.filter { r in
            let before = String(s[..<r.lowerBound]), start = clause.matches(in: before, range: NSRange(before.startIndex..., in: before)).last.flatMap { Range($0.range, in: before) }?.upperBound ?? before.startIndex
            return !has(not, String(before[start...]))
        }
        guard !hits.isEmpty else { return nil }
        func cut(_ r: NSRegularExpression, _ t: String) -> String { r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
        let edge = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;"))
        var rest = "", from = s.startIndex
        func add(_ piece: String) { let p = piece.trimmingCharacters(in: edge); if !p.contains(where: \.isLetter) && !p.contains(where: \.isNumber) { return }; rest += (rest.isEmpty ? "" : ".!?".contains(rest.last!) ? " " : ", ") + p }
        for (i, r) in hits.enumerated() {
            var before = String(s[from..<r.lowerBound]); if i > 0 { before = cut(trail, before) }
            while true { let c = cut(lead, before); if c == before { break }; before = c }
            add(before); from = r.upperBound
        }
        add(cut(trail, String(s[from...])))
        return has(filler, rest) ? "" : rest
    }
    static func isGoodbye(_ s: String) -> Bool { farewell(s).map { $0.isEmpty || isStop($0) } ?? false }
}

/// Keeps the microphone open and cuts speech into sentences.
/// Standby: a sentence that does not start with "Perch" is dropped after a few words, never shown, stored or sent.
final class Ear {
    enum Event { case began, wake, partial(String), sentence(String), failed(String) }
    var emit: (Event) -> Void = { _ in }
    var trace: ((String) -> Void)?       // self-test only

    private let lock = NSLock()
    private var engine: AVAudioEngine?, watching: NSObjectProtocol?
    private var ring: [AVAudioPCMBuffer] = [], ringFrames = 0.0
    private var floor: Float = 0.01, loud = 0, quietSince = 0.0, blocked = false
    private var current: Voice?, language = "en-GB", hints: [String] = []
    private var _awake = false, _muted = false
    var awake: Bool { get { lock.lock(); defer { lock.unlock() }; return _awake } set { lock.lock(); _awake = newValue; lock.unlock() } }
    /// While held-key dictation has the floor.
    var muted: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _muted }
        set { lock.lock(); _muted = newValue; let v = newValue ? current : nil; if newValue { current = nil; ring = []; ringFrames = 0 }; lock.unlock(); v?.cancel() }
    }
    private(set) var running = false

    func configure(language: String, hints: [String]) { lock.lock(); self.language = language; self.hints = hints; lock.unlock() }
    func start(language: String, hints: [String]) {
        configure(language: language, hints: hints)
        if running { return }
        running = true
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                guard ok else { self.running = false; self.emit(.failed("Perch may not use the microphone. Turn it on in System Settings > Privacy & Security > Microphone.")); return }
                self.open()
            }
        }
    }
    func stop() {
        running = false; close()
        lock.lock(); let v = current; current = nil; ring = []; ringFrames = 0; _awake = false; lock.unlock()
        v?.cancel()
    }

    private func open() {
        let e = AVAudioEngine(), f = e.inputNode.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { running = false; emit(.failed("No microphone found.")); return }
        e.inputNode.installTap(onBus: 0, bufferSize: 4096, format: f) { [weak self] b, _ in self?.take(b) }
        do { try e.start() } catch { running = false; emit(.failed(error.localizedDescription)); return }
        engine = e
        // Headphones plugged in or out: the old engine goes silent, so open a new one.
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            guard let self, self.running else { return }
            self.close(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if self.running && self.engine == nil { self.open() } }
        }
    }
    private func close() {
        if let watching { NotificationCenter.default.removeObserver(watching) }; watching = nil
        engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil
    }

    /// Cheap loudness check on every buffer; the speech model runs only while someone talks.
    func take(_ b: AVAudioPCMBuffer) {
        let rms = Voice.level(b), now = nowMs(); Feather.level = rms
        lock.lock()
        if _muted { lock.unlock(); return }
        floor = rms < floor ? rms * 0.5 + floor * 0.5 : floor * 1.004 + 0.000001
        let isLoud = rms > max(floor * 4, 0.003)
        loud = isLoud ? loud + 1 : 0
        if isLoud { quietSince = 0 } else if quietSince == 0 { quietSince = now }
        if blocked && quietSince > 0 && now - quietSince > 350 { blocked = false }
        if let v = current, v.listening { lock.unlock(); v.push(b); return }
        ring.append(b); ringFrames += Double(b.frameLength)
        while ringFrames > b.format.sampleRate, ring.count > 1 { ringFrames -= Double(ring.removeFirst().frameLength) }      // last second, so the first word is whole
        guard loud >= 1, !blocked else { lock.unlock(); return }
        let v = Voice(), before = ring, lang = language, h = hints, wasAwake = _awake
        current = v; ring = []; ringFrames = 0
        lock.unlock()
        if wasAwake { emit(.began) }
        var woke = wasAwake
        v.start(language: lang, hints: h, source: .pushed(before), patience: 2500) { [weak self] e in
            guard let self else { return }
            self.trace?("\(e)")
            if !woke && self.awake { woke = true; self.emit(.began) }      // the name was understood while this sentence had already begun
            switch e {
            case .text(let t):
                if woke { self.emit(.partial(Wake.strip(t) ?? t)); return }
                if let rest = Wake.strip(t) { woke = true; self.awake = true; self.emit(.wake); self.emit(.began); if !rest.isEmpty { self.emit(.partial(rest)) } }
                else if t.split(separator: " ").count >= 4 { self.drop(v) }
            case .finished(let t):
                if !woke, let rest = Wake.strip(t) { woke = true; self.awake = true; self.emit(.wake); self.emit(.began); if !rest.isEmpty { self.emit(.sentence(rest)) }; return }
                let s = (Wake.strip(t) ?? t).trimmingCharacters(in: .whitespaces)
                if woke && !s.isEmpty { self.emit(.sentence(s)) }
            case .failed(let m): self.drop(v); self.emit(.failed(m))
            }
        }
    }
    /// Ends the sentence here, so that what follows "stop" counts on its own.
    func cut() { lock.lock(); let v = current; lock.unlock(); v?.finish() }

    /// Not for us: wait for the next gap in the talk before listening again.
    private func drop(_ v: Voice) {
        v.cancel()
        lock.lock(); if current === v { current = nil }; blocked = true; quietSince = 0; lock.unlock()
    }
}
