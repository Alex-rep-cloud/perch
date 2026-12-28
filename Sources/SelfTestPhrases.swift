import AppKit
import AVFoundation

/// Checks for acting while the person speaks.
extension SelfTest {
    private static let someApps = ["safari": "x.safari", "brave": "x.brave", "notes": "x.notes", "notes plus": "x.plus", "mail": "x.mail"]

    /// Says a sentence word by word, `gap` ms apart, on a clock of its own. Returns what would have run, with the words heard by then.
    private static func replay(_ words: [String], gap: Double = 180, browser: Bool = true) -> (ran: [String], flow: Flow) {
        let f = Flow(find: { someApps[$0] }, longer: { Instant.plain($0) == "open notes" }); var ran: [String] = [], now = 0.0, last: Instant.Command?
        for (i, w) in words.enumerated() {
            f.hear(w, now)
            let until = i + 1 < words.count ? now + gap : now
            while true {
                guard case .run(let c, let t) = f.due(now, browser: browser, last: last) else { if now >= until { break }; now += 10; continue }
                if c.scroll { last = c }; ran.append("\(t) @\(i)"); f.did(t, c, now)
            }
        }
        return (ran, f)
    }
    private static func growing(_ s: String) -> [String] { let w = s.split(separator: " "); return (1...w.count).map { w.prefix($0).joined(separator: " ") } }
    /// What happens once the sentence is over, all apps answering at once.
    private static func rest(_ f: Flow, _ s: String, browser: Bool = true) -> String {
        f.close(s); var out: [String] = [], last: Instant.Command?
        for _ in 0..<12 {
            switch f.next(browser: browser, last: last) {
            case .run(let c, let t): out.append(t); if c.scroll { last = c }; f.did(t, c, 0)
            case .finished: return out.joined(separator: " | ") + " ."
            case .failed(let m): return out.joined(separator: " | ") + " failed " + m
            case .ask: return out.joined(separator: " | ") + " Claude"
            }
        }
        return "endless"
    }

    static func phrases() -> Never {
        func cut(_ s: String) -> String { Phrases.cut(s).map { $0.text + ($0.closed ? "|" : "") }.joined(separator: " ") }
        let cuts = [
            ("Open Safari, go to YouTube, and find a jazz playlist", "Open Safari| go to YouTube| find a jazz playlist"), ("open Safari and", "open Safari|"), ("Open Safari.", "Open Safari"), ("Open Safari, um", "Open Safari"),
            ("Ouvre Safari, puis descends un peu et trouve le prix", "Ouvre Safari| descends un peu| trouve le prix"), ("Hey Perch, open claude.ai and pay 3.50", "open claude.ai| pay 3.50"), ("OK, please scroll down. Thanks!", "scroll down"),
            ("Can you open Safari and scroll down?", "Can you open Safari| scroll down"), ("undo?", "undo?"), ("open Safari… no, Brave", "open Safari| no| Brave"), ("Find the band and sand it", "Find the band| sand it"), ("", ""), ("and then", ""),
        ]
        for (s, w) in cuts { check("cut “\(s)”", cut(s) == w, cut(s)) }

        // Which phrases run before the end, word by word. "@n": at the n-th word, counted from 0.
        let early: [(String, [String])] = [
            ("Open Safari and find a jazz playlist", ["Open Safari @2"]), ("open Safari, next tab, scroll down a bit and read it to me", ["open Safari @2", "next tab @4", "scroll down a bit @8"]),
            ("find the price and scroll down", []), ("don't open Safari and open Brave", []), ("open Safari no Brave", []), ("open Safari, no, Brave please", []), ("open Safari, but only if it is late", []), ("open Safari, unless Brave is open", []),
            ("open Safari and delete the first mail", ["open Safari @2"]), ("send it and open Safari", []), ("undo that and open Safari", []), ("go back and open Safari", []), ("reload and scroll down", []), ("write open Safari and send it", []), ("zoom in and scroll down", []),
            ("ouvre Safari et trouve une playlist", ["ouvre Safari @2"]), ("scroll down, scroll down, scroll up a lot", ["scroll down @2", "scroll down @4"]), ("open the door and scroll down", []),
        ]
        for (s, w) in early { let r = replay(growing(s)).ran; check("early in “\(s)”", r == w, "\(r)") }
        check("tabs only in a browser", replay(growing("next tab and find it"), browser: false).ran.isEmpty)
        // A pause also ends a phrase, later when it may well go on.
        func pause(_ s: String, _ ms: Double) -> Bool { !replay([s, s], gap: ms).ran.isEmpty }
        check("a pause is enough", pause("open Safari", 210) && !pause("open Safari", 180))
        check("longer when it may go on", !pause("scroll down", 1100) && pause("scroll down", 1210) && pause("scroll down a bit", 210) && !pause("open Notes", 1100) && pause("open Notes", 1210))
        check("talking fast, nothing runs on half a word", replay(["open", "open Safari", "open Safari Tech", "open Safari Technology Preview"], gap: 180).ran.isEmpty)
        check("words that keep changing do not run", replay(["open Safari and", "open Sofia and", "open Safari and", "open Safaris and"], gap: 100).ran.isEmpty)

        // The end of the sentence
        let ends: [(String, String)] = [
            ("open Safari and scroll down", "scroll down ."), ("open Safari and find a jazz playlist", " Claude"), ("open Safari and go back, then undo that", "go back | undo that ."), ("open Safari and go back, then find it", " Claude"),
            ("open Safari and stop", " ."), ("open Safari and Mail", " Claude"),
        ]
        for (s, w) in ends { let r = replay(growing(s)); let e = rest(r.flow, s); check("then “\(s)”", r.ran.count == 1 && e == w, "\(r.ran) \(e)") }
        func whole(_ s: String) -> String { rest(Flow(find: { someApps[$0] }, longer: { _ in false }), s) }
        check("said in one go, the harmless part still comes first", whole("open Mail and write to Ada") == "open Mail Claude" && whole("undo that and write to Ada") == " Claude", whole("open Mail and write to Ada"))
        check("a condition leaves all of it to Claude", whole("open Safari, but only if it is late") == " Claude")

        // Changing one's mind
        let changed = [("open Safari, no, Brave", "open brave ."), ("open Safari. No, wait, open Brave.", "open brave ."), ("Open Safari, actually Brave instead", "open brave ."), ("ouvre Safari, non, Brave", "open brave ."), ("open Safari, sorry, Brave, and scroll down", "open brave | scroll down ."), ("open Safari, no, don't", " Claude"), ("open Safari, no, the other one", " Claude")]
        for (s, w) in changed { check("“\(s)”", whole(s) == w, whole(s)) }
        let late = replay(["open Safari", "open Safari", "open Safari, no", "open Safari, no, Brave"], gap: 600), e = rest(late.flow, "open Safari, no, Brave")
        check("the same when Safari was open already", late.ran == ["open Safari @0"] && e == "open brave .", "\(late.ran) \(e)")

        check("an app written as two words is found", Instant.loosely("text edit") == "com.apple.TextEdit" && Instant.loosely("textedit") == "com.apple.TextEdit" && Instant.loosely("text") == nil && Instant.installed("text edit") == nil)

        // The words were taken for others at first
        let wrong = replay(["open Notes", "open Notes", "open Notes Plus and write"], gap: 1300), w = rest(wrong.flow, "open Notes Plus and write a list")
        check("words that change after the fact go to Claude, with a word of it", wrong.ran.count == 1 && w == " Claude" && wrong.flow.told?.contains("understood differently") == true && wrong.flow.told?.contains("open Notes") == true, "\(wrong.ran) \(w) \(wrong.flow.told ?? "nil")")
        let ok = replay(growing("open Safari and find a jazz playlist")).flow; ok.close("open Safari and find a jazz playlist")
        check("Claude is told what is done", ok.told?.contains("“open Safari”") == true && ok.told?.contains("Do not do it again") == true && Agent.userContent(Ask(text: "x", did: ok.told)).count == 2, ok.told ?? "nil")
        check("nothing done, nothing told", Flow().told == nil && Agent.userContent(Ask(text: "x")).count == 1)

        let t0 = nowMs(); for _ in 0..<200 { _ = Phrases.cut("Open Safari, go to the next tab, scroll down a bit and find a jazz playlist for tonight") }
        print(String(format: "time  cutting a sentence: %.2f ms", (nowMs() - t0) / 200))
        print(failures == 0 ? "\nall passed" : "\n\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }

    /// The panel's own path, with stand-ins for Claude and for the apps.
    static func speaking(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let d = main { AppDelegate() }, fake = FakeClaude(), lock = NSLock()
        var ran: [String] = [], quiet: [Bool] = [], slow: UInt32 = 5_000, answer: (Output, Bool) = (Output(text: "ok"), true)
        func reset() { lock.lock(); ran = []; quiet = []; answer = (Output(text: "ok"), true); lock.unlock(); fake.asks = [] }
        var did: [String] { lock.lock(); defer { lock.unlock() }; return ran }
        main {
            d.rehearse(fake); d.pretend = "com.apple.Safari"; d.talk(true)
            d.actEarly(true) { a in
                usleep(slow); let s = (a["steps"] as? [[String: Any]])?.first ?? [:]
                lock.lock(); defer { lock.unlock() }
                ran.append((s["app"] ?? s["keys"] ?? s["do"]) as? String ?? "?"); quiet.append(a["unasked"] as? Bool == true); return answer
            }
        }
        func wait(_ ms: Double = 3000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        func say(_ parts: [String], _ gap: UInt32 = 60_000) { main { d.begins() }; for p in parts { main { d.half(p) }; usleep(gap) } }
        let edit = "com.apple.TextEdit"

        say(["Open", "Open TextEdit", "Open TextEdit and", "Open TextEdit and find"])
        check("it acts before the sentence is over", wait { did == [edit] && d.idle } && fake.asks.isEmpty && quiet == [true], "\(did)")
        main { d.half("Open TextEdit and find the word tea"); d.speak("Open TextEdit and find the word tea.") }
        check("Claude gets the whole sentence, a note and the screen", wait { fake.asks.count == 1 && d.idle } && fake.asks[0].text == "Open TextEdit and find the word tea." && fake.asks[0].did?.contains("Open TextEdit") == true && fake.asks[0].screen != nil && did == [edit], "\(fake.asks) \(did)")
        check("how early it was is noted", main { d.early.count } == 1, "\(main { d.early })")

        reset(); say(["next tab and", "next tab and scroll down a bit"], 250_000); main { d.speak("Next tab and scroll down a bit.") }
        check("two simple phrases, without Claude", wait { did == ["ctrl+tab", "scroll"] && d.idle } && fake.asks.isEmpty, "\(did) \(fake.asks.count)")
        usleep(700_000); check("and only once each", did.count == 2, "\(did)")

        reset(); slow = 300_000; say(["next tab and scroll"], 220_000); main { d.speak("Next tab and scroll to the end.") }
        check("a sentence that ends while a phrase runs waits for it", wait { fake.asks.count == 1 && d.idle } && did == ["ctrl+tab"] && fake.asks[0].did != nil, "\(did) \(fake.asks)"); slow = 5_000

        reset(); say(["go back and"], 400_000)
        check("what could lose something waits", did.isEmpty); main { d.speak("Go back and next tab") }
        check("and runs at the end, with questions allowed", wait { did.count == 2 && d.idle } && quiet == [false, false] && fake.asks.isEmpty, "\(did) \(quiet)")

        reset(); lock.lock(); answer = (Output(text: "no", fail: Fail("it needs the user's approval", refused: true)), false); lock.unlock()
        say(["next tab and find"], 300_000); lock.lock(); answer = (Output(text: "ok"), true); lock.unlock(); main { d.speak("Next tab and find it") }
        check("what needed a question gets its turn afterwards", wait { fake.asks.count == 1 && d.idle } && quiet == [true, false], "\(quiet)")

        reset(); say(["next tab and find"], 300_000); main { d.stopNow(); d.speak("Next tab and find the shop") }; usleep(300_000)
        check("Stop drops the rest of the sentence", fake.asks.isEmpty && did.count == 1 && main { d.idle }, "\(fake.asks)")
        reset(); say(["scroll down a bit"], 10_000); main { d.speak("Scroll down a bit") }
        check("the next sentence works again", wait { d.idle && d.note.hasPrefix("Scrolled") } && fake.asks.isEmpty, main { d.note })

        // A new sentence begins before the words of the last one are final.
        reset(); say(["next tab and"], 300_000); main { d.begins(); d.speak("Next tab and find it."); d.half("scroll up a bit and") }
        check("two sentences do not mix", wait { fake.asks.count == 1 } && fake.asks[0].did?.contains("next tab") == true && fake.asks[0].text == "Next tab and find it.", "\(fake.asks)")
        main { d.speak("Scroll up a bit and find that.") }
        check("the second one follows", wait { fake.asks.count == 2 && d.idle } && fake.asks[1].did?.contains("next tab") == false, "\(fake.asks)")

        reset(); say(["open TextEdit and"], 300_000); main { d.speak("Open TextEdit and stop listening.") }
        check("“stop listening” still ends the conversation", wait { !d.listening && d.idle } && did == [edit] && fake.asks.isEmpty, "\(did) \(fake.asks)")
        main { d.talk(true) }

        reset(); fake.lasting = true; main { d.speak("Write a letter") }; _ = wait { fake.asks.count == 1 }
        say(["next tab and find"], 300_000)
        check("while Claude works, nothing runs early", did.isEmpty); main { d.speak("Next tab and find it"); fake.end?(.done) }; fake.lasting = false; _ = wait { d.idle }

        reset(); main { d.actEarly(false) }; say(["next tab and find"], 400_000); main { d.speak("Next tab and find it") }
        check("switched off, all is as before", wait { fake.asks.count == 1 && d.idle } && did.isEmpty && fake.asks[0].did == nil && fake.asks[0].text == "Next tab and find it", "\(did) \(fake.asks)")

        // The real engine: a phrase that runs early never raises a question.
        let e = Engine(); e.onlyPid = getpid(); var asked = 0; e.approve = { _ in asked += 1; return true }
        let r = e.run("act", ["steps": [["do": "click", "text": "Send"]], "unasked": true])
        check("no question before the sentence is over", !r.1 && asked == 0 && r.0.fail?.refused == true && main { fx.sent } == 0, r.0.text)
        let again = e.run("act", ["steps": [["do": "click", "text": "Send"]]])
        check("and as usual after it", again.1 && asked == 1, again.0.text)
    }

    /// selftest saying <language> <file>: what a recording would have done, and when. Nothing is done.
    static func saying() -> Never {
        let a = CommandLine.arguments, v = Voice(), f = Flow(), end = DispatchSemaphore(value: 0), url = URL(fileURLWithPath: a[4]), t0 = nowMs(), lock = NSLock()
        let length = (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0
        func at() -> String { String(format: "%5.2f s  ", (nowMs() - t0) / 1000) }
        func look() { while case .run(let c, let t) = f.due(nowMs(), browser: true, last: nil) { print(at() + "EARLY “\(t)”"); f.did(t, c, nowMs()) } }
        v.start(language: a[3], hints: ["Perch", "Safari", "TextEdit"], source: .file(url)) { ev in
            lock.lock(); defer { lock.unlock() }
            switch ev {
            case .text(let t): print(at() + t); f.hear(t, nowMs()); look()
            case .finished(let t): f.close(t); print(at() + "FINAL “\(t)”" + (f.told.map { "  > " + $0 } ?? "")); end.signal()
            case .failed(let m): print("FAIL  " + m); end.signal()
            }
        }
        while end.wait(timeout: .now() + 0.01) == .timedOut { if nowMs() - t0 > 30_000 { print("FAIL  hung"); exit(3) }; lock.lock(); look(); lock.unlock() }
        print(String(format: "      the talking ended at %.2f s", length)); exit(0)
    }
}
