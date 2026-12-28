import AppKit
import WebKit

/// Approvals and instant commands. Same rules as SelfTest: Perch's own windows and a page written here, nothing of the person's.
extension SelfTest {
    /// A plain view that calls itself a sheet, a web page and so on.
    final class Box: NSView {
        let role: String, sub: String?
        init(_ role: String, _ sub: String? = nil, _ f: NSRect) { self.role = role; self.sub = sub; super.init(frame: f) }
        required init?(coder: NSCoder) { nil }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .init(rawValue: role) }
        override func accessibilitySubrole() -> NSAccessibility.Subrole? { sub.map { .init(rawValue: $0) } }
        override func accessibilityLabel() -> String? { nil }
    }
    final class Counter: NSObject { var n = 0; @objc func hit() { n += 1 } }

    static func safety(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        // Labels
        let asks = ["Sign in", "Sign In with Apple", "Log in", "Login", "Subscribe", "Subscribe now", "Book", "Book now", "Book a table", "Reserve", "Book / book-button", "Request to book", "Quit", "File > Quit Safari",
                    "Se connecter", "S’identifier", "S'identifier", "S’abonner", "Abonnez-vous", "Réserver", "Réserver maintenant", "Quitter", "Safari > Quitter Safari", "Connexion", "Re\u{301}server"]
        let quiet = ["Address Book", "Bookmarks", "Books", "Book review", "Facebook", "Add Bookmark…", "Design in 3D", "Blog index", "Subscriptions", "Quite good", "Close Tab", "Close Window", "Fermer l’onglet", "Fermer la fenêtre", "Réservations", "Signets", "Cancel", "Close", "No", "Annuler", "Non", "Fermer", "OK", "Continue", "Reserve price"]
        check("new action words ask", asks.allSatisfy(Policy.isRisky), "\(asks.filter { !Policy.isRisky($0) })")
        check("look-alike words do not", !quiet.contains(where: Policy.isRisky), "\(quiet.filter(Policy.isRisky))")
        let go = ["OK", "Ok", "Yes", "Yes, continue", "Continue", "Continue to payment", "Next", "Proceed", "Done", "Apply", "Oui", "Continuer", "Suivant", "D’accord", "Terminer", "Appliquer", "OK / action-button-1", "Next →"]
        let notGo = ["Cancel", "Close", "No", "Annuler", "Non", "Fermer", "Next track", "Token", "Applications", "Nextcloud", "Bold", "Not now", "Plus tard"]
        check("go-ahead labels", go.allSatisfy(Policy.isGoAhead) && !notGo.contains(where: Policy.isGoAhead), "\(go.filter { !Policy.isGoAhead($0) }) \(notGo.filter(Policy.isGoAhead))")
        let bad = ["This will permanently delete 3 notes.", "Your files will be deleted.", "This cannot be undone.", "You will be charged monthly.", "Total: €49", "Renews at 9,99 € per month", "Votre carte sera débitée.", "3 fichiers seront définitivement supprimés.", "Montant : 20 EUR"]
        let fine = ["Your changes are ready.", "Choose a colour in order to go on.", "La mise en page est prête.", "Welcome to the tour", "Message sent.", "Version 3 is ready", ""]
        check("dialog text that matters", bad.allSatisfy { Policy.concern($0) != nil } && !fine.contains { Policy.concern($0) != nil }, "\(bad.filter { Policy.concern($0) == nil }) \(fine.filter { Policy.concern($0) != nil })")
        let long = String(repeating: "Hello there. ", count: 40) + "Your account will be charged 20 euros today." + String(repeating: " More words.", count: 40)
        check("the quote is short and has the point", Policy.concern(long).map { $0.count < 230 && $0.contains("charged 20 euros") } == true, Policy.concern(long) ?? "nil")
        check("line breaks in any spelling", ["a\nb", "a\r\nb", "a\rb", "a\u{2028}b", "a\u{3}"].allSatisfy(Policy.hasLineBreak) && !Policy.hasLineBreak("a b\tc"))
        check("browsers", ["com.apple.Safari", "com.brave.Browser", "org.mozilla.firefox"].allSatisfy(Policy.isBrowser) && !["com.apple.Safari.WebApp.9CCE", "com.google.Chrome.app.abc", "org.mozilla.thunderbird", "com.apple.systempreferences", "com.apple.Notes"].contains(where: Policy.isBrowser))

        // Clicks in dialogs
        let e = Engine(); e.onlyPid = getpid()
        var asked: [String] = [], answer = false
        e.approve = { asked.append($0); return answer }
        let c = Counter()
        var boxes: [NSView] = []
        func act(_ steps: [[String: Any]]) -> (String, Bool) { asked = []; let (o, ok) = e.drive(["steps": steps]); return (o.text, ok) }
        func id(_ words: String) -> Int { Int(e.run("look", ["find": words]).0.text.split(separator: "\n").last?.split(separator: " ").first ?? "") ?? -1 }
        func clear() { main { boxes.forEach { $0.removeFromSuperview() }; boxes = [] }; e.focusId = nil }
        func box(_ role: String, _ sub: String?, _ words: [String], _ views: @escaping () -> [NSView]) {
            clear()
            main {
                let b = Box(role, sub, NSRect(x: 100, y: 100, width: 500, height: 300)); boxes = [b]
                var y = 260.0
                for v in words.map({ NSTextField(labelWithString: $0) }) + views() { v.frame = NSRect(x: 10, y: y, width: 480, height: 26); y -= 30; b.addSubview(v) }
                fx.w.contentView!.addSubview(b)
            }
        }
        func button(_ t: String) -> NSButton { let b = NSButton(title: t, target: c, action: #selector(Counter.hit)); return b }
        /// `quote` nil: it must go through without a question.
        func click(_ name: String, _ role: String, _ sub: String?, _ words: [String], _ label: String, _ quote: String?) {
            box(role, sub, words) { [button(label), button("Greeting")] }
            answer = false; let before = c.n, r = act([["do": "click", "id": id("button \(label.lowercased())")]])
            if let quote { check(name, asked.count == 1 && asked[0].contains(quote) && !r.1 && c.n == before, "\(asked) \(r.0)") }
            else { check(name, asked.isEmpty && r.1 && c.n == before + 1, "\(asked) \(r.0)") }
        }
        click("OK in a sheet that deletes asks, with the text", "AXSheet", nil, ["Are you sure?", "This will permanently delete 3 notes."], "OK", "delete 3 notes")
        click("Continue in a web dialog that charges asks", "AXGroup", "AXApplicationDialog", ["Your card will be charged €49."], "Continue", "€49")
        click("Oui in a French web alert asks", "AXGroup", "AXApplicationAlertDialog", ["Le fichier sera supprimé."], "Oui", "sera supprimé")
        click("Suivant with a price asks", "AXSheet", nil, ["Montant : 12 €"], "Suivant", "12 €")
        click("OK in a dialog without readable text asks", "AXSheet", nil, [], "OK", "could not read")
        click("OK in a harmless dialog does not ask", "AXSheet", nil, ["Your changes are ready."], "OK", nil)
        click("Cancel in a dialog that deletes does not ask", "AXSheet", nil, ["This will permanently delete 3 notes."], "Cancel", nil)
        click("Close in a dialog that deletes does not ask", "AXGroup", "AXApplicationDialog", ["This will permanently delete 3 notes."], "Close", nil)
        click("Non in a dialog that deletes does not ask", "AXSheet", nil, ["Le fichier sera supprimé."], "Non", nil)
        click("OK outside a dialog does not ask", "AXGroup", nil, ["This will permanently delete 3 notes."], "OK", nil)
        click("an ordinary button in a dialog does not ask", "AXSheet", nil, ["This will permanently delete 3 notes."], "Bold", nil)
        click("Quit button asks", "AXGroup", nil, [], "Quit", "Quit")
        click("Book now asks", "AXGroup", nil, [], "Book now", "Book now")
        click("Bookmarks does not ask", "AXGroup", nil, [], "Bookmarks", nil)
        box("AXSheet", nil, ["This will permanently delete 3 notes."]) { [button("OK")] }
        answer = true; let n0 = c.n, r0 = act([["do": "click", "text": "OK"]])
        check("OK goes through once approved", asked.count == 1 && r0.1 && c.n == n0 + 1, "\(asked) \(r0.0)"); answer = false
        _ = act([["do": "double_click", "id": id("button ok")]])
        check("double click has the same check", asked.count == 1 && asked[0].contains("delete 3 notes"), "\(asked)")
        box("AXSheet", nil, []) { [button("OK")] + (1...700).map { NSTextField(labelWithString: "Line \($0)") } }
        _ = act([["do": "click", "id": id("button ok")]])
        check("a dialog too long to read asks", asked.count == 1 && asked[0].contains("could not read"), "\(asked)")

        // Return and Space. Refused, so no key is ever sent.
        func key(_ k: String) -> Int { _ = act([["do": "key", "keys": k]]); return asked.count }
        box("AXSheet", nil, ["This will permanently delete 3 notes."]) { [button("OK"), button("Cancel")] }
        e.focusId = id("button ok")
        check("Return on a focused OK asks, with the text", key("return") == 1 && asked[0].contains("delete 3 notes"), "\(asked)")
        check("Space on a focused OK asks, with the text", key("space") == 1 && asked[0].contains("delete 3 notes"), "\(asked)")
        _ = act([["do": "type", "value": "a b"]])
        check("so does a typed space", asked.count == 1 && asked[0].contains("delete 3 notes"), "\(asked)")
        e.focusId = id("button cancel")
        check("Space on a focused Cancel does not ask", key("space") == 0, "\(asked)")
        e.focusId = nil
        let ok = main { boxes[0].subviews.compactMap { $0 as? NSButton }.first { $0.title == "OK" }! }
        main { fx.w.defaultButtonCell = ok.cell as? NSButtonCell }
        check("Return on a default OK asks, with the text", key("return") == 1 && asked[0].contains("delete 3 notes"), "\(asked)")
        main { fx.w.defaultButtonCell = nil }

        // Return in web pages
        let field = { () -> NSView in let f = NSTextField(); f.placeholderString = "Comment"; return f }, search = { () -> NSView in let f = NSSearchField(); f.placeholderString = "Look up"; return f }
        box("AXWebArea", nil, ["A page"]) { [field(), search()] }
        e.focusId = id("comment")
        check("Return in a web field asks", key("return") == 1 && asked[0].contains("web page"), "\(asked)")
        for (n, t) in [("a line break", "hello\n"), ("a Windows line break", "hello\r\n")] {
            _ = act([["do": "type", "value": t]]); check("typing \(n) in a web field asks", asked.count == 1, "\(asked)")
        }
        _ = act([["do": "type", "value": "hello there"]])
        check("typing plain text in a web field does not ask", asked.isEmpty, "\(asked)")
        e.focusId = id("look up")
        check("Return in a web search field does not ask", key("return") == 0, "\(asked)")
        box("AXToolbar", nil, []) { [field()] }
        e.focusId = id("comment")
        check("Return in a field outside the page (address bar) does not ask", key("return") == 0, "\(asked)")
        clear()

        // Quit
        let had = main { () -> NSMenu? in
            let old = NSApp.mainMenu, bar = NSMenu()
            for (t, items) in [("Fixture", [("About", ""), ("Quitter Fixture", "q")]), ("Historique", [("Page précédente", "["), ("Avancer", "]")]), ("File", [("Close Tab", "w")])] {
                let top = NSMenuItem(title: t, action: nil, keyEquivalent: ""), m = NSMenu(title: t)
                for (i, k) in items { let it = NSMenuItem(title: i, action: #selector(Counter.hit), keyEquivalent: k); it.target = c; m.addItem(it) }
                top.submenu = m; bar.addItem(top)
            }
            NSApp.mainMenu = bar; return old
        }
        check("cmd+q asks", key("cmd+q") == 1, "\(asked)")
        check("cmd+w does not ask", key("cmd+w") == 0, "\(asked)")
        var r = act([["do": "menu", "path": "\(ProcessInfo.processInfo.processName) > Quitter Fixture"]])
        check("Quit in a menu asks", asked.count == 1 && asked[0].contains("Quitter"), "\(asked) \(r.0)")
        r = act([["do": "menu", "path": "File > Close Tab"]])
        check("Close Tab in a menu does not ask", asked.isEmpty && r.1, "\(asked) \(r.0)")
        // The commands instant back and forward use
        for (said, title) in [("go back", "Page précédente"), ("va en avant", "Avancer")] {
            let n = c.n; r = act(Instant.match(said, browser: true)?.steps ?? [])
            check("\"\(said)\" finds \(title)", r.1 && c.n == n + 1, r.0)
        }
        let n1 = c.n; r = act([["do": "menu", "paths": ["Nope > Nope"], "char": "["]])
        check("else by its shortcut", r.1 && c.n == n1 + 1, r.0)
        let none = e.drive(["steps": [["do": "menu", "paths": ["Nope > Nope"], "char": "%"]]]).0
        check("no such command is told apart", none.fail?.unresolved == true, none.text)
        main { NSApp.mainMenu = had }
    }

    /// Stands in for Claude in the panel.
    final class FakeClaude: Assistant {
        var lasting = false, end: ((Agent.Event) -> Void)?
        var asks: [Ask] = [], added: [Ask] = [], stopped = 0, hold: DispatchSemaphore?
        func warm() {}; func reset() {}
        func send(_ a: Ask, emit: @escaping (Agent.Event) -> Void) async { asks.append(a)
            if !lasting { emit(.text("ok")); emit(.done); return }
            await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
                end = { [weak self] ev in emit(ev); switch ev { case .done, .failed: self?.end = nil; k.resume(); default: break } }
            }
        }
        var over = false
        func say(_ a: Ask) -> Bool { if over { over = false; return false }; added.append(a); return true }
        func interrupt() { stopped += 1; end?(.failed("Stopped.")) }
    }

    static func instant(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let scroll = Instant.match("scroll down", browser: false)
        func m(_ s: String, browser: Bool = true, last: Instant.Command? = nil) -> String? { Instant.match(s, browser: browser, last: last) { ["safari": "com.apple.Safari", "visual studio code": "com.microsoft.VSCode"][$0] }?.said }
        let want: [(String, String)] = [
            ("scroll down", "Scrolled down"), ("Scroll up.", "Scrolled up"), ("Scroll down a bit", "Scrolled down a bit"), ("scroll up a lot!", "Scrolled up a lot"), ("scroll down a page", "Scrolled down a page"), ("page up", "Scrolled up a page"),
            ("Hey Perch, scroll down please.", "Scrolled down"), ("Can you scroll down, please?", "Scrolled down"), ("next tab", "Next tab"), ("Previous tab, thanks", "Previous tab"), ("open a new tab", "Opened a new tab"), ("Go back.", "Went back"), ("go forward", "Went forward"),
            ("reload the page", "Reloaded"), ("zoom in", "Zoomed in"), ("Zoom out", "Zoomed out"), ("undo that", "Undone"),
            ("Défile vers le bas", "Scrolled down"), ("Descends un peu, s’il te plaît.", "Scrolled down a bit"), ("Peux-tu remonter d'une page ?", "Scrolled up a page"), ("Fais défiler vers le haut beaucoup", "Scrolled up a lot"),
            ("Onglet suivant", "Next tab"), ("onglet précédent stp", "Previous tab"), ("Ouvre un nouvel onglet", "Opened a new tab"), ("Reviens en arrière", "Went back"), ("Va en avant", "Went forward"), ("Recharge la page", "Reloaded"), ("Zoom avant", "Zoomed in"), ("Dézoome", "Zoomed out"), ("Annule la dernière action", "Undone"),
        ]
        for (s, w) in want where m(s) != w { check("\"\(s)\"", false, m(s) ?? "nil") }
        check("\(want.count) phrases in two languages", want.allSatisfy { m($0.0) == $0.1 })
        let no = ["scroll down to the comments", "scroll", "scroll down and click Send", "go back to Safari", "go back home", "undo the last three changes", "undo?", "next", "tab", "back", "reload the config", "zoom", "don't scroll down", "open", "open the door", "open Safari and go to Mail", "open safar", "new tab with the weather", "again", "thanks", "Perch", "",
                  "descends jusqu'aux commentaires", "ouvre", "ouvre la porte", "ouvre Safari et Mail", "page suivante", "annule", "annule ma commande", "retour", "encore", "ne recharge pas la page", "recharge mon téléphone", "monte le son", "onglet"]
        check("\(no.count) other requests go to Claude", no.allSatisfy { m($0) == nil }, "\(no.filter { m($0) != nil })")
        let web = ["next tab", "previous tab", "new tab", "go back", "go forward", "reload", "onglet suivant", "recharge"]
        check("browser phrases only in a browser", web.allSatisfy { m($0, browser: false) == nil } && m("undo", browser: false) != nil && m("scroll up", browser: false) != nil)
        check("again repeats the last scroll", m("again", last: scroll) == "Scrolled down" && m("Encore !", last: scroll) == "Scrolled down" && scroll?.scroll == true)
        check("open takes exact names", m("Open Safari")?.hasPrefix("Opened") == true && m("Ouvre Safari, s'il te plaît")?.hasPrefix("Opened") == true && Instant.match("lance visual studio code", browser: false) { $0 == "visual studio code" ? "x.y" : nil }?.steps.first?["app"] as? String == "x.y")
        let tFirst = nowMs(); _ = Instant.installed("x"); let t0 = nowMs(), found = Instant.installed("textedit"), tFind = nowMs() - t0
        check("installed apps are found by exact name", found == "com.apple.TextEdit" && Instant.installed("textedi") == nil && Instant.installed("chess") == "com.apple.Chess", "\(found ?? "nil") \(Instant.installed("chess") ?? "nil")")
        let keys = ["ctrl+tab", "ctrl+shift+tab", "cmd+t", "cmd+r", "cmd++", "cmd+-", "cmd+z"]
        check("every shortcut exists on this keyboard", keys.allSatisfy { Input.parse($0) != nil }, "\(keys.filter { Input.parse($0) == nil })")
        check("cmd++ is a plus", Input.parse("cmd++")?.0 == Input.parse("+")?.0 && Input.parse("cmd++")?.1.contains(.maskCommand) == true && Input.parse("+") != nil && Input.parse("cmd+") == nil)

        // The panel's own path, with a stand-in for Claude and only this window in reach.
        let d = main { AppDelegate() }, fake = FakeClaude()
        main { d.rehearse(fake); d.pretend = "test.one" }
        func wait(_ ms: Double = 3000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        main { d.said("Scroll down a bit, please.") }
        check("instant runs without Claude", wait { d.note.hasPrefix("Scrolled down a bit") } && fake.asks.isEmpty, main { d.note })
        main { d.said("again") }
        check("again runs without Claude", wait { d.idle && d.note.hasPrefix("Scrolled") } && fake.asks.isEmpty, main { d.note })
        main { fx.result.stringValue = "changed since"; d.said("What does it say?") }
        check("Claude then gets a fresh screen", wait { fake.asks.count == 1 && d.idle } && fake.asks[0].screen?.contains("changed since") == true && fake.asks[0].text == "What does it say?", "\(fake.asks)")
        main { d.said("scroll up"); d.said("Tell me more") }
        check("what is said meanwhile comes next, in order", wait { fake.asks.count == 2 && d.idle } && fake.asks[1].text == "Tell me more" && fake.asks[1].screen != nil && fake.added.isEmpty, "\(fake.asks.count)")
        main { d.said("scroll up"); d.said("Tell me more"); d.stopNow() }
        usleep(400_000)
        check("stop drops it all", main { d.idle && d.note.hasPrefix("Stopped") } && fake.asks.count == 2 && fake.stopped == 0, "\(main { d.note }) \(fake.asks.count)")
        main { d.said("scroll down"); }
        check("and the next one works", wait { d.idle && d.note.hasPrefix("Scrolled down") }, main { d.note })
        let n = fake.asks.count
        main { d.pretend = "test.two"; d.said("again") }
        check("again never scrolls a different app", wait { fake.asks.count == n + 1 && d.idle } && fake.asks.last?.text == "again", "\(fake.asks.count)")
        print(String(format: "time  finding an app by name: %.1f ms (listing them all, once, in the background: %.0f ms)", tFind, t0 - tFirst))
    }

    static func feather(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        // Where it lands
        let one = CGRect(x: 0, y: 0, width: 1440, height: 900), left = CGRect(x: -1920, y: 200, width: 1920, height: 1080), over = CGRect(x: 100, y: 900, width: 1280, height: 720), all = [one, left, over]
        check("top-down to bottom-up, also on a screen above", Spot.flip(CGRect(x: 10, y: 20, width: 30, height: 40), top: 900) == CGRect(x: 10, y: 840, width: 30, height: 40) && Spot.flip(CGRect(x: 200, y: -500, width: 10, height: 10), top: 900).minY == 1390)
        let small = [CGRect(x: 100, y: 100, width: 80, height: 24), CGRect(x: -1900, y: 1200, width: 80, height: 24), CGRect(x: 1340, y: 1590, width: 38, height: 28), CGRect(x: 0, y: 0, width: 20, height: 20), CGRect(x: 1430, y: 880, width: 60, height: 40)]
        check("the tip is on the control, on every screen", small.allSatisfy { r in Spot.tip(on: r, all).map { r.contains($0) && all.contains { s in s.contains(Spot.tip(on: r, all)!) } } == true })
        check("no tip for what is on no screen", Spot.tip(on: CGRect(x: 5000, y: 5000, width: 10, height: 10), all) == nil && Spot.tip(on: .zero, all) == nil)
        var out: [String] = []
        for s in all { for fx in stride(from: 0.0, through: 1, by: 0.05) { for fy in stride(from: 0.0, through: 1, by: 0.05) { for w in [43.0, 120, 240] {
            let p = CGPoint(x: s.minX + s.width * fx, y: s.minY + s.height * fy), z = CGSize(width: w, height: 22), l = Spot.layout(tip: p, label: z, screen: s), k = Feather.size
            let bird = CGRect(x: l.mirrorX ? p.x - k : p.x, y: l.mirrorY ? p.y - k : p.y, width: k, height: k), box = CGRect(origin: l.label, size: z)
            if !s.contains(bird) || !s.contains(box) || bird.insetBy(dx: 2, dy: 2).intersects(box) || abs(box.minX - p.x) > 285 || abs(box.maxX - p.x) > 285 || abs(box.minY - p.y) > 88 || abs(box.maxY - p.y) > 88 { out.append("\(p) \(w)") }
        } } } }
        check("feather and label stay whole and apart, everywhere", out.isEmpty, out.prefix(5).joined(separator: "  ") + " (\(out.count))")
        let a = CGPoint(x: 0, y: 0), b = CGPoint(x: 400, y: 100)
        check("it glides in a short arc and arrives", Spot.glide(a, b, 0) == a && Spot.glide(a, b, 1) == b && Spot.glide(a, b, 0.2).y > Spot.glide(a, b, 0.2).x * 0.25 && Spot.glideTime(a, b) < 0.33)

        // Where a question goes
        var bad: [String] = []; let q = CGSize(width: 400, height: 150)
        for s in all { for fx in stride(from: 0.0, through: 0.95, by: 0.05) { for fy in stride(from: 0.0, through: 0.95, by: 0.05) {
            let c = CGRect(x: s.minX + s.width * fx, y: s.minY + s.height * fy, width: 60, height: 24)
            guard let o = Spot.beside(c, q, all) else { bad.append("none \(c)"); continue }
            if !s.contains(CGRect(origin: o, size: q)) || CGRect(origin: o, size: q).intersects(c) { bad.append("\(c)") }
        } } }
        check("a question is whole, beside the control, on its screen", bad.isEmpty, bad.prefix(5).joined(separator: "  "))
        check("no room beside a huge control, or off screen: top right as before", Spot.beside(one, q, all) == nil && Spot.beside(CGRect(x: 9000, y: 0, width: 5, height: 5), q, all) == nil)

        // States
        let f = main { () -> Feather in let f = Feather(); f.unseen = true; f.screens = { [one] }; f.home = { CGPoint(x: 700, y: 450) }; f.still = { false }; return f }
        let top = main { NSScreen.screens.first?.frame.height ?? 0 }
        func cue(_ k: Cue.Kind, _ r: CGRect? = nil, _ l: String = "") -> Cue { Cue(kind: k, frame: r.map { Spot.flip($0, top: top) }, label: l) }
        func state(_ d: @escaping () -> Void) -> Feather.State { main { d(); return f.state } }
        check("hidden when idle", f.state == .hidden && state { f.take(cue(.end), busy: false) } == .hidden)
        check("listening, thinking, working, asking", state { f.talking = true } == .listening && state { f.think() } == .thinking && state { f.take(cue(.work, small[0], "Clicking Save"), busy: true) } == .working("Clicking Save") && state { f.take(cue(.ask, small[0]), busy: true) } == .asking)
        main { f.take(cue(.work, small[0], "Clicking Save"), busy: true) }
        let mid = main { () -> CGPoint in f.tick(CACurrentMediaTime() + 0.05); return f.tip }
        main { f.tick(CACurrentMediaTime() + 1) }
        check("it glides to the control", small[0].contains(main { f.tip }) && !small[0].contains(mid) || small[0].contains(mid), "\(mid) \(f.tip)")
        check("a step without a place leaves it there", main { f.take(cue(.work, nil, "Pressing ⌘S"), busy: true); f.tick(CACurrentMediaTime() + 1); return small[0].contains(f.tip) })
        check("between steps it thinks, at the end it is done, then listens", state { f.take(cue(.end), busy: true) } == .thinking && state { f.finish() } == .done && { usleep(1_100_000); return main { f.state } == .listening }())
        check("a failure is said, then fades to hidden", state { f.talking = false; f.take(cue(.end, nil, "Left it alone"), busy: false) } == .failed("Left it alone") && { usleep(2_600_000); return main { f.state } == .hidden }())
        check("Reduce Motion: it jumps", main { f.still = { true }; f.take(cue(.work, small[0], "x"), busy: true); f.take(cue(.work, CGRect(x: 900, y: 700, width: 40, height: 20), "x"), busy: true); return f.tip == CGPoint(x: 920, y: 710) }, "\(f.tip)")
        check("clicks go through, and it never takes the keyboard", main { let w = f.window; return w.ignoresMouseEvents && !w.canBecomeKey && !w.canBecomeMain && w.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]) && w.contentView?.hitTest(NSPoint(x: 290, y: 90)) == nil && w.isAccessibilityHidden() })

        // What it says
        let e = Engine(); e.onlyPid = getpid(); e.approve = { _ in false }
        var cues: [Cue] = []; e.cue = { cues.append($0) }
        func act(_ s: [[String: Any]]) -> [String] { cues = []; _ = e.drive(["steps": s]); return cues.map(\.label) }
        func id(_ words: String) -> Int { Int(e.run("look", ["find": words]).0.text.split(separator: "\n").last?.split(separator: " ").first ?? "") ?? -1 }
        var l = act([["do": "set", "text": "Full name", "value": "top secret words"], ["do": "click", "text": "Greet"]])
        check("it names the action and the control", l == ["Typing in Full name", "Clicking Greet", ""] && cues[0].frame != nil, "\(l)")
        main { fx.notes.string = "my private diary"; fx.result.stringValue = "private result" }
        let field = id("diary"); e.focusId = field
        l = act([["do": "set", "id": field, "value": "more private words"], ["do": "type", "value": "private"], ["do": "key", "keys": "x"]]) + act([["do": "click", "id": id("private result")]]) + act([["do": "set", "id": id("password"), "value": "hunter3"]]) + act([["do": "key", "keys": "cmd+shift+s"]])
        e.focusId = nil
        check("never what is typed or written", !l.contains { s in ["private", "diary", "hunter", "secret", "words"].contains { s.lowercased().contains($0) } } && l.contains("Typing in a field"), "\(l)")
        check("shortcuts by name, plain keys not", Engine.keyLabel("cmd+shift+s") == "Pressing ⌘⇧S" && Engine.keyLabel("return") == "Pressing Return" && Engine.keyLabel("a") == "Typing" && Engine.keyLabel("shift+a") == "Typing" && Engine.keyLabel("cmd++") == "Pressing ⌘+", Engine.keyLabel("cmd++"))
        check("a refusal is told apart from a failure", act([["do": "click", "text": "Send"]]).last == "Left it alone" && act([["do": "click", "text": "Nope", "ms": 20]]).last == "That did not work" && cues.last?.kind == .end)

        // What a question says
        var about: (CGRect?, [String], String?) = (nil, [], nil)
        e.approve = { _ in about = e.about; return false }
        func compose(_ to: String, _ texts: [String], _ label: String = "To:") -> [String] {
            let box = main { () -> NSView in
                fx.notes.string = ""; let b = Box("AXGroup", nil, NSRect(x: 100, y: 100, width: 500, height: 300)); fx.w.contentView!.addSubview(b)
                let f = NSTextField(string: to); f.setAccessibilityLabel(label); f.frame = NSRect(x: 10, y: 260, width: 300, height: 24); b.addSubview(f)
                for (i, t) in texts.enumerated() { let v = NSTextView(frame: NSRect(x: 10, y: 180 - CGFloat(i) * 70, width: 300, height: 60)); v.string = t; b.addSubview(v) }
                return b
            }
            about = (nil, [], nil); _ = e.drive(["steps": [["do": "click", "text": "Send"]]]); main { box.removeFromSuperview() }; return about.1
        }
        var m = compose("Ada Lovelace", ["Hello Ada\nsecond line"])
        check("Send shows to whom and the first line", m == ["To: Ada Lovelace", "Message: “Hello Ada”"] && about.0 != nil, "\(m)")
        m = compose("Ada", ["One text", "Another text"], "Search")
        check("nothing is guessed when it is not clear", m.isEmpty, "\(m)")
        check("the message is forgotten afterwards", e.about.lines.isEmpty && e.about.frame == nil)

        // Only a real, considered click says yes
        let d = main { AppDelegate() }
        func mouse(_ b: NSButton, _ ev: (CGEvent) -> Void = { _ in }) {
            let p = b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil), w = b.window!
            func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)! }
            NSApp.postEvent(e(.leftMouseUp), atStart: false); w.sendEvent(e(.leftMouseDown))
        }
        let early = d.clickAllow(after: 300) { mouse($0) }, late = d.clickAllow(after: 1200) { mouse($0) }, program = d.clickAllow(after: 1200) { $0.performClick(nil) }
        check("Allow is ignored in the first second", !early); check("a click after that is a yes", late); check("another program pressing Allow is not", !program)
        let ev = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: .zero, mouseButton: .left)!
        let real = NSEvent(cgEvent: ev)
        let own = ev.copy()!; own.setIntegerValueField(.eventSourceUserData, value: Input.mark)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)
        check("nor Perch's own clicks, nor a key", AppDelegate.counts(real, after: 1000) && !AppDelegate.counts(real, after: 999) && !AppDelegate.counts(NSEvent(cgEvent: own), after: 5000) && !AppDelegate.counts(key, after: 5000) && !AppDelegate.counts(nil, after: 5000))
    }

    /// "Stop listening" inside a sentence. Nil: goes on; else what is still to be done.
    static func farewell() {
        let want: [(String, String?)] = [
            ("stop listening", ""), ("ok thanks, you can stop listening now", ""), ("Perch, stop listening please", ""), ("Hey Perch, stop listening.", ""), ("Okay, that's great, thank you very much. You can stop listening now, please.", ""), ("Stop listening to me", ""), ("could you stop listening for a minute", ""), ("I'd like you to stop listening", ""), ("Please stop listening until I call you.", ""), ("No problem. Don't worry. Stop listening.", "No problem. Don't worry."),
            ("open Safari and stop listening", "open Safari"), ("Open Safari and then you can stop listening, thanks.", "Open Safari"), ("Stop listening and open Safari", "open Safari"), ("Stop listening, then open my notes please", "open my notes please"), ("Send it to you and stop listening", "Send it to you"), ("Don't send it, and stop listening", "Don't send it"), ("Scroll down. Stop listening.", "Scroll down."), ("Rename this to Groceries, stop listening, and close the window", "Rename this to Groceries, close the window"), ("yes, and stop listening", "yes"), ("Stop. Stop listening.", "Stop."),
            ("don't stop listening", nil), ("Don’t stop listening yet", nil), ("please do not stop listening", nil), ("don't ever stop listening to me", nil), ("I don't want you to stop listening", nil), ("dont stop listening", nil), ("You didn't stop listening", nil), ("never stop listening", nil), ("stop", nil), ("stop the music", nil), ("I was listening, stop that", nil),
            ("don't stop listening. Okay now stop listening", "don't stop listening."),
            ("arrête d'écouter", ""), ("arrête d’écouter", ""), ("Arrete d'ecouter", ""), ("arrête découter", ""), ("arrête de m'écouter", ""), ("arrête de m’écouter s’il te plaît", ""), ("tu peux arrêter d'écouter", ""), ("Merci beaucoup, tu peux arrêter de m’écouter maintenant.", ""), ("Perch, arrête d'écouter s'il te plaît", ""), ("C'est bon, arrêtez d'écouter", ""), ("peux-tu arrêter d'écouter pour l'instant", ""), ("je voudrais que tu arrêtes de m'écouter", ""), ("arre\u{302}te d'e\u{301}couter", ""),
            ("ouvre Safari et arrête d'écouter", "ouvre Safari"), ("Ouvre Safari, puis tu peux arrêter d’écouter, merci.", "Ouvre Safari"), ("Arrête d'écouter et ouvre mes notes", "ouvre mes notes"), ("Descends un peu. Arrête de m'écouter.", "Descends un peu."),
            ("n'arrête pas d'écouter", nil), ("N’arrête pas d’écouter", nil), ("n'arrête pas de m'écouter", nil), ("n'arrête jamais d'écouter", nil), ("il ne faut pas arrêter d'écouter", nil), ("tu ne dois pas arrêter de m’écouter", nil), ("je ne veux pas que tu arrêtes d'écouter", nil), ("pas besoin d'arrêter d'écouter", nil), ("sans arrêter d'écouter", nil), ("arrête", nil), ("arrête la musique", nil), ("écoute", nil),
            // The looser words, only on their own
            ("bye", ""), ("Goodbye, Perch.", ""), ("Thanks, that's all.", ""), ("That’s all.", ""), ("ok merci, c'est tout", ""), ("Au revoir !", ""), ("c’est tout", ""),
            ("that's all right", nil), ("That's all wrong", nil), ("write goodbye at the end", nil), ("Open Safari. That's all.", nil), ("say bye to Ada", nil), ("c'est tout bon", nil), ("c'est tout ce que je veux garder", nil), ("écris au revoir à la fin", nil), ("go to sleep mode settings", nil),
        ]
        for (s, w) in want where Wake.farewell(s) != w { check("\"\(s)\"", false, "\(Wake.farewell(s) ?? "nil"), wanted \(w ?? "nil")") }
        check("\"stop listening\" in \(want.count) sentences, two languages", want.allSatisfy { Wake.farewell($0.0) == $0.1 })
    }

    /// Voice on and off by shortcut. Settings go to a file of its own, and the microphone stays closed. Works while the Mac is locked.
    static func voiceSwitch() {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        func wait(_ ms: Double = 2000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        let real = try? Data(contentsOf: Config.url), realPath = Config.url
        Config.url = FileManager.default.temporaryDirectory.appendingPathComponent("perch-selftest-\(getpid()).json"); defer { try? FileManager.default.removeItem(at: Config.url) }
        let d = main { AppDelegate() }, fake = FakeClaude(); fake.lasting = true
        main { d.rehearse(fake); d.pretend = "test.one"; d.pretend() }
        let badge = main { d.parts.badge }, box = main { d.parts.box }
        func press() { main { d.key(true); d.key(false) }; usleep(120_000) }
        func voice() -> String { Config.load().voice }
        func opened(_ f: () -> Void) -> Int { let n = main { d.startsListening }; f(); return main { d.startsListening } - n }

        Config.save("voice", "fr-FR"); Config.save("model", "kept")
        let keys = main { NSApp.keyWindow }
        press(); check("off remembers the language", voice() == "off" && Config.load().lastVoice == "fr-FR" && Config.load().model == "kept")
        check("and says so by the icon, without the keyboard", main { badge.heard == "Voice off" && badge.voiceSign == false && !box.isVisible && NSApp.keyWindow === keys && !(keys is Badge.Quiet) && keys !== box }, main { "\(badge.heard) sign \(badge.voiceSign as Any) box \(box.isVisible) key before \(keys?.title ?? "none") after \(NSApp.keyWindow?.title ?? "none")" })
        print("      window with the keyboard, before and after: \(main { keys?.title ?? "none" }), \(main { NSApp.keyWindow?.title ?? "none" })")
        check("on goes back to that language, and listens for the name", opened { press() } == 1 && voice() == "fr-FR" && main { badge.heard == "Voice on" && badge.voiceSign == true && !d.listening }, voice())
        check("the sign goes away", main { let t = CACurrentMediaTime(); badge.tick(t + 3); badge.watch(t + 3, .zero); badge.watch(t + 4, .zero); return badge.voiceSign == nil && badge.mood == .hidden }, "\(main { badge.mood })")
        press(); press(); press(); check("each press counts once", voice() == "off"); press(); check("and once more", voice() == "fr-FR")
        main { for _ in 0..<20 { d.key(true) } }; usleep(120_000); main { d.key(false) }; check("held keys turn it once", voice() == "off")
        main { d.key(true); d.key(false); d.key(true); d.key(false) }; usleep(150_000); check("two quick presses end where they began", voice() == "off" && main { badge.voiceSign == false })
        Config.save("wake", "off"); check("it does not listen for the name when that is off", opened { press() } == 0 && voice() == "fr-FR"); Config.save("wake", "on")

        // While listening, and while working
        main { d.talk(true); d.speak("Please tidy up") }; check("a task is running", wait { fake.asks.count == 1 && !d.idle })
        press(); check("off ends the conversation, the task goes on", main { !d.listening && !d.idle && badge.mood == .thinking && badge.heard == "Voice off" } && fake.stopped == 0 && voice() == "off")
        main { d.hint(Cue(kind: .work, frame: CGRect(x: 100, y: 100, width: 80, height: 20), label: "Clicking Send")) }; check("a step does not hide the message", main { badge.heard == "Voice off" && badge.mood == .working })
        fake.end?(.text("All tidy.")); fake.end?(.done); check("and its answer still shows", wait { d.idle && badge.text == "All tidy." })
        press(); check("an answer being read stays", main { badge.text == "All tidy." && badge.voiceSign == true } && voice() == "fr-FR")
        main { d.type("One more") }; _ = wait { fake.asks.count == 2 }; press(); press(); check("on during a task does not stop it either", main { !d.idle && !d.listening } && fake.stopped == 0 && voice() == "fr-FR"); fake.end?(.done); _ = wait { d.idle }

        // When it cannot
        main { d.pretend(locked: true) }; press(); check("nothing while locked", voice() == "fr-FR"); main { d.pretend() }
        main { d.everythingStopped(true) }; press(); check("after Stop everything only a message", voice() == "fr-FR" && main { badge.text.contains("Resume") }, main { badge.text }); main { d.everythingStopped(false) }
        press(); main { d.pretend(language: false) }; press(); check("a missing language is said, and it stays off", voice() == "off" && main { badge.text.contains("French is not on this Mac") }, main { badge.text })
        main { d.pretend(micRefused: true) }; press(); check("so is a refused microphone", voice() == "off" && main { badge.text.contains("may not use the microphone") }, main { badge.text }); main { d.pretend() }
        try? FileManager.default.removeItem(at: Config.url); Config.save("voice", "off"); press(); check("never chosen: the usual language", voice() == Config().voice && voice() != "off", voice())
        check("the microphone stayed closed, your settings are untouched", main { !d.earOpen } && (try? Data(contentsOf: realPath)) == real)
    }

    static func box(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        func wait(_ ms: Double = 3000, _ ok: @escaping () -> Bool) -> Bool { let end = nowMs() + ms; while nowMs() < end { if main(ok) { return true }; usleep(4000) }; return false }
        farewell()

        // Where the icon, bubble and box go
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 870), CGRect(x: -1920, y: 200, width: 1920, height: 1055), CGRect(x: 1440, y: -300, width: 1024, height: 768)]
        let d = main { AppDelegate() }, fake = FakeClaude(); fake.lasting = true
        main { d.rehearse(fake); d.pretend = "test.one" }
        var out: [String] = []
        let sizes = [CGSize(width: 120, height: 26), CGSize(width: 300, height: 40), CGSize(width: 300, height: 210)]
        for s in screens { for k in stride(from: 0.0, through: 1, by: 0.1) {
            let i = Badge.place(s, k)
            if !s.contains(i) || s.maxX - i.maxX > 12 || i.width != 44 { out.append("icon \(k)") }
            for z in sizes { let b = Badge.beside(i, z, s); if !s.contains(b) || b.intersects(i) { out.append("bubble \(k) \(z)") } }
        }
            let e = main { d.boxPlace(s, 44) }, l = main { d.boxPlace(s, 290) }
            if !s.contains(e) || !s.contains(l) || e.width != 380 || e.minX < s.midX { out.append("box \(e) \(l) in \(s)") }
        }
        check("icon at the edge, bubble and box beside it, all whole on every screen", out.isEmpty, "\(out)")
        out = []; var moved = 0
        for s in screens { for k in [0, 0.3, 0.5, 1.0] { for x in [CGFloat(20), 200, 360] { for y in stride(from: CGFloat(0), through: s.height - 30, by: 45) { for z in sizes {
            let c = CGRect(x: s.maxX - x, y: s.minY + y, width: min(90, x), height: 28), ask = CGRect(x: s.maxX - 416, y: s.maxY - 172, width: 400, height: 160)
            guard let i = Badge.free(s, home: k, now: nil, side: z, avoid: [c, ask]) else { out.append("none"); continue }
            let b = Badge.beside(i, z, s); if i != Badge.place(s, k) { moved += 1 }
            if !s.contains(i) || !s.contains(b) || [i, b].contains(where: { $0.intersects(c) || $0.intersects(ask) }) { out.append("\(c) \(z)") }
        } } } } }
        check("they move off the control and the question, wherever those are", out.isEmpty && moved > 100, "\(out.prefix(4)) \(moved)")
        check("and stay put when nothing is in the way", Badge.free(screens[0], home: 0.5, now: Badge.place(screens[0], 0.8), side: sizes[2], avoid: [CGRect(x: 10, y: 10, width: 50, height: 20)]) == Badge.place(screens[0], 0.8) && Badge.free(screens[0], home: 0.5, now: nil, side: nil, avoid: [screens[0]]) == nil)
        check("a bubble stays as long as reading takes", Badge.stay("OK") == 3.5 && (6...9).contains(Badge.stay(String(repeating: "x", count: 100))) && Badge.stay(String(repeating: "x", count: 5000)) == 25)
        let p = main { d.parts }, box = p.box, badge = p.badge, e = p.engine; e.approve = { _ in false }
        main { d.write("") }; let small = main { box.frame.height }; main { d.write("A short answer.") }; let mid = main { box.frame.height }; main { d.write(String(repeating: "A long answer. ", count: 300)) }; let tall = main { box.frame.height }
        check("the box is one line, grows with an answer, then scrolls", small <= 66 && mid > small && mid < 110 && tall > 220 && tall <= 292, "\(small) \(mid) \(tall)")
        main { d.write("") }

        // The icon alone
        let b = main { () -> Badge in let b = Badge(); b.unseen = true; return b }, v = screens[0], far = CGPoint(x: 5, y: 5), t2 = CACurrentMediaTime()
        check("it never takes the keyboard", main { !b.icon.canBecomeKey && !b.bubble.canBecomeKey && !b.line.canBecomeKey && !b.icon.ignoresMouseEvents })
        check("one short line", main { b.show(.listening, on: v); b.tell("Hello there"); return b.heard == "Hello there" && b.line.frame.height == 26 && b.line.frame.width <= 300 && b.line.contentView!.subviews[0].frame.width >= b.line.contentView!.subviews[0].intrinsicContentSize.width + 4 && v.contains(b.line.frame) })
        check("a bubble replaces it, and leaves when read", main { b.say("Done as asked."); let on = b.text != "" && b.heard == "" && b.bubble.frame.width == 300; b.watch(t2 + 2, far); let still = b.text != ""; b.watch(t2 + 30, far); return on && still && b.text == "" })
        check("it waits while the pointer is on it", main { b.say("Done as asked."); b.watch(t2 + 30, CGPoint(x: b.bubble.frame.midX, y: b.bubble.frame.midY)); return b.text != "" })
        var clicks = 0, halts = 0
        main { b.clicked = { clicks += 1 }; b.halted = { halts += 1 }; b.over = true; b.press(b.stopSpot) }
        check("no stop button while there is nothing to stop", clicks == 1 && halts == 0 && main { !b.stopShows })
        main { b.show(.working); b.press(b.stopSpot); b.press(CGPoint(x: 34, y: 34)); b.over = false; b.press(b.stopSpot) }
        check("while it works, the pointer brings one out", clicks == 3 && halts == 1, "\(clicks) \(halts)")
        check("the icon goes last", main { b.leave(); let there = b.mood == .done; b.watch(t2 + 40, far); b.watch(t2 + 41, far); return there && b.mood == .hidden })

        // Typing: the box makes room, and comes back only when asked
        main { d.openForTest(); d.type("Please tidy my notes") }
        check("a typed request hides the box and shows the icon", wait { fake.asks.count == 1 } && main { badge.mood == .thinking && !box.isVisible }, "\(main { badge.mood })")
        let c = CGRect(x: 1300, y: 300, width: 90, height: 28)
        main { d.hint(Cue(kind: .work, frame: c, label: "Clicking Send")) }
        check("working, with one line of what it does", main { badge.mood == .working && badge.heard == "Clicking Send" && !box.isVisible }, main { badge.heard })
        let i = main { () -> CGRect in let i = badge.frame; let top = NSScreen.screens[0].frame.height; d.hint(Cue(kind: .work, frame: Spot.flip(i.insetBy(dx: 4, dy: 4), top: top), label: "Clicking Edge")); return i }
        check("the icon steps off the control", main { !badge.frame.intersects(i.insetBy(dx: 4, dy: 4)) && !badge.line.frame.intersects(i.insetBy(dx: 4, dy: 4)) }, "\(i) \(main { badge.frame })")
        main { d.hint(Cue(kind: .ask, frame: c)); d.askSomething() }; _ = wait { d.parts.questions == 1 }
        check("it says when it needs you", main { badge.mood == .asking })
        main { d.hint(Cue(kind: .end)) }; check("then thinks again", main { badge.mood == .thinking })
        fake.end?(.text("Looking.\n")); fake.end?(.step("act")); fake.end?(.text("All tidy.")); usleep(100_000); check("nothing pops up before the end", main { badge.text == "" && !box.isVisible })
        fake.end?(.done)
        check("then the answer is in the bubble, the box stays away", wait { badge.text == "All tidy." && d.idle } && main { !box.isVisible && badge.mood == .done }, main { badge.text })
        main { badge.press(CGPoint(x: 34, y: 34)) }
        check("a click opens the box with all of it", main { box.isVisible && d.shownText.contains("Looking.") && d.shownText.contains("All tidy.") && badge.text == "" }, main { d.shownText })
        // Stop from the icon
        main { d.type("And again") }; _ = wait { fake.asks.count == 2 }
        main { d.askSomething() }; _ = wait { d.parts.questions == 2 }; main { badge.over = true; badge.press(badge.stopSpot) }
        check("the stop button stops Claude and closes the question", wait { fake.stopped == 1 && d.parts.questions == 0 && d.idle } && main { !box.isVisible && badge.heard == "Stopped" }, "\(fake.stopped) \(main { badge.heard })")
        main { d.type("Again") }; _ = wait { fake.asks.count == 3 }; main { d.openForTest() }
        fake.end?(.text("Here.")); fake.end?(.done)
        check("a box opened meanwhile stays, without a bubble", wait { d.idle } && main { box.isVisible && badge.text == "" && d.shownText == "Here." })
        main { d.type("Break") }; _ = wait { fake.asks.count == 4 }; fake.end?(.failed("It broke."))
        check("a problem is in the bubble too", wait { d.idle } && main { badge.text == "It broke." && badge.mood == .failed && !box.isVisible })
        main { d.type("scroll down") }
        check("instant commands do the same", wait { d.idle && badge.heard == "Scrolled down" } && main { !box.isVisible }, main { badge.heard })

        // Talking
        main { d.talk(true) }; check("listening shows the icon", main { badge.mood == .listening && !box.isVisible })
        var n = fake.asks.count
        main { d.speak("Don't stop listening") }; check("a negation goes on", wait { fake.asks.count == n + 1 } && main { d.listening }); fake.end?(.done); _ = wait { d.idle }
        n += 1; main { d.speak("ok thanks, you can stop listening now") }
        check("\"ok thanks, you can stop listening now\" ends it, nothing is sent", main { !d.listening && d.idle && badge.leaving } && fake.asks.count == n)
        main { d.talk(true); d.speak("Ouvre mes notes et arrête d’écouter") }
        check("with a request: that is sent, then the microphone closes", wait { fake.asks.count == n + 1 } && main { !d.listening && !d.idle && badge.mood == .thinking } && fake.asks.last?.text == "Ouvre mes notes", "\(fake.asks.last?.text ?? "")")
        fake.end?(.text("Ouvert.")); fake.end?(.done); check("and its answer still shows", wait { badge.text == "Ouvert." })
        n += 1; main { d.talk(true); d.first("Perch, stop listening please") }; check("the same for the first sentence after the key", main { !d.listening } && fake.asks.count == n)
        main { d.first("Read this and stop listening") }; check("also when the key is held", wait { fake.asks.count == n + 1 } && fake.asks.last?.text == "Read this"); fake.end?(.done); _ = wait { d.idle }
        n += 1; main { d.talk(true); d.speak("Tidy up") }; _ = wait { fake.asks.count == n + 1 }; n += 1
        var stopped = fake.stopped
        main { d.half("Stop") }; usleep(150_000); main { d.half("Stop listening") }; usleep(500_000); main { d.speak("Stop listening.") }
        check("\"stop listening\" while it works does not stop the work", main { !d.listening && !d.idle } && fake.stopped == stopped); fake.end?(.done); _ = wait { d.idle }
        main { d.talk(true); d.speak("Tidy up") }; _ = wait { fake.asks.count == n + 1 }; n += 1; stopped = fake.stopped
        main { d.half("Stop") }
        check("\"stop\" alone stops the work, not the conversation", wait(1000) { d.idle } && fake.stopped == stopped + 1 && main { d.listening && badge.mood == .listening })
        main { d.speak("listening") }; check("words that come late still count", main { !d.listening } && fake.asks.count == n)
        main { d.talk(true); d.draft("half written"); d.speak("Go on then") }; _ = wait { fake.asks.count == n + 1 }
        check("a half written request survives talking", main { d.typed == "half written" }); fake.end?(.done); _ = wait { d.idle }; main { d.talk(false) }
    }

    // MARK: a real page in another process

    /// `selftest page`: a window with a page written here, shown for some seconds without taking the keyboard. Says on screen which keys and scrolls reach it.
    static func page() -> Never {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 800, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        let web = WKWebView(frame: NSRect(x: 0, y: 30, width: 800, height: 670)), heard = NSTextField(labelWithString: "heard:")
        heard.frame = NSRect(x: 0, y: 0, width: 800, height: 24); w.title = "Page"; w.level = .floating        // other windows opened meanwhile must not cover it: Perch rightly refuses to scroll then
        w.contentView!.addSubview(web); w.contentView!.addSubview(heard); w.orderFrontRegardless()
        web.loadHTMLString("""
        <title>Local page</title><p id=y>offset 0</p><p id=log>clicked nothing</p>
        <input placeholder="Comment"><input type=search placeholder="Look up"><form role=search><textarea placeholder="Ask the web"></textarea></form><button>OK</button>
        <dialog open aria-label="Payment" style="position:static"><p>Your card will be <b>charged</b> €49.</p><button><span>Continue</span></button><button>Cancel</button></dialog>
        <div role=alertdialog aria-label="Fichiers"><p>Trois fichiers seront supprimés.</p><button>Oui</button></div>
        <div role=dialog aria-label="Tour"><p>Welcome to the tour.</p><button>Next</button></div><div style="height:9000px"></div>
        <script>document.querySelectorAll('button').forEach(b=>b.onclick=()=>log.textContent='clicked '+b.innerText);
        setInterval(()=>{y.style.cssText='position:fixed;top:0;right:0';y.textContent='offset '+Math.round(scrollY)},50)</script>
        """, baseURL: nil)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { ev in
            heard.stringValue = "heard: " + (ev.type == .keyDown ? "key \(ev.keyCode) \(ev.modifierFlags.contains(.command) ? "cmd" : "") \(ev.modifierFlags.contains(.shift) ? "shift" : "") \(ev.characters ?? "")" : "scroll \(ev.scrollingDeltaY)")
            return ev
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
        app.run(); exit(0)
    }

    /// Needs Perch's own permission, so start it with: open -n --stdout FILE Perch.app --args selftest web
    static func web() {
        AX.onMain = false
        check("Perch has permission", AXIsProcessTrusted()); if !AXIsProcessTrusted() { return }
        if NSRunningApplication.runningApplications(withBundleIdentifier: ClaudeWindow.bundle).first != nil {
            let whole = Engine(), mine = whole.run("apps", [:]).0.text, other = whole.run("apps", [:], panel: false).0.text
            check("only Perch's own panel gets it, not other Claudes", mine.contains("Claude [prompt]") && other.contains("Claude [off]") && !other.contains("[prompt]"), mine + "\n--\n" + other)
        }
        let p = Process(); p.executableURL = Bundle.main.executableURL; p.arguments = ["selftest", "page"]; try? p.run()
        defer { p.terminate() }
        let e = Engine(); e.onlyPid = p.processIdentifier
        var asked: [String] = []; e.approve = { asked.append($0); return false }
        func look(_ f: String = "") -> String { e.run("look", ["find": f]).0.text }
        let end = nowMs() + 8000; while nowMs() < end, !look().contains("Next") { usleep(100_000) }
        print(look())
        func id(_ words: String) -> Int { Int(look(words).split(separator: "\n").last?.split(separator: " ").first ?? "") ?? -1 }
        func act(_ s: [String: Any]) -> (Output, Bool) { asked = []; return e.drive(["steps": [s]]) }
        for (b, quote) in [("continue", "€49"), ("oui", "supprimés")] {
            _ = act(["do": "click", "id": id("button \(b)")]); check("web dialog: \(b) asks, with the text", asked.count == 1 && asked[0].contains(quote), "\(asked)"); print("      " + asked.joined())
        }
        for b in ["next", "cancel", "ok"] {
            let r = act(["do": "click", "id": id("button \(b)")]); usleep(150_000)
            check("web page: \(b) does not ask", asked.isEmpty && r.1 && look("clicked").lowercased().contains(b), "\(asked) \(r.0.text) \(look("clicked"))")
        }
        for (f, n) in [("comment", 1), ("look up", 0), ("ask the web", 0)] {
            e.focusId = id(f); _ = act(["do": "key", "keys": "return"]); check("Return in \"\(f)\" \(n == 1 ? "asks" : "does not ask")", asked.count == n, "\(asked)")
        }
        e.focusId = nil
        for (s, sees) in [("zoom in", "cmd"), ("undo", "cmd"), ("next tab", "key 48")] {
            let r = act(Instant.match(s, browser: true)!.steps[0]); usleep(100_000)
            check("\"\(s)\" reaches the app as keys", r.1 && look("heard").contains(sees), look("heard")); print("      " + (look("heard").split(separator: "\n").last ?? ""))
        }
        func offset() -> Int { usleep(700_000); return Int(look("offset").split(separator: "\"").dropFirst().first(where: { $0.hasPrefix("offset") })?.dropFirst(7) ?? "") ?? -1 }
        // The feather lies over the spot from here on: Perch must still reach the page through it.
        let bird = DispatchQueue.main.sync { () -> Feather in let f = Feather(); f.screens = { NSScreen.screens.map(\.frame) }; return f }
        e.cue = { c in DispatchQueue.main.async { bird.take(c, busy: true) } }
        let pointer = CGEvent(source: nil)?.location ?? .zero
        var at = offset()
        for s in ["scroll down a bit", "scroll down", "scroll down a lot", "scroll down a page", "scroll up a page"] {
            var t: [Double] = []; let t0 = nowMs(), c = Instant.match(s, browser: true)!, r = act(c.steps[0]); t.append(nowMs() - t0)
            let now = offset(); check("\"\(s)\" moves the page", r.1 && (s.contains("up") ? now < at : now > at), "\(at) -> \(now) \(r.0.text) \(look("heard"))")
            print(String(format: "      by %d points; step done after %.0f ms, screen read again after %.0f ms", now - at, r.0.stepMs, t[0])); at = now
        }
        let mine = DispatchQueue.main.sync { (bird.window.isVisible, bird.window.isKeyWindow, bird.tip) }
        let onTop = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { $0[kCGWindowOwnerPID as String] as? pid_t == getpid() }
        check("all that with the feather on the page, not taking the keyboard", mine.0 && !mine.1 && onTop, "\(mine)")
        let after = CGEvent(source: nil)?.location ?? .zero
        print("      pointer before \(pointer), after \(after)")       // not a check: the person may be moving it
    }
}
