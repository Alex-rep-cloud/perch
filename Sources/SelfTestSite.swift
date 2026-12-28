import AppKit
import WebKit

/// claude.ai in a browser. Every page here is made up and shown under a pretend address; nothing is loaded from the network.
extension SelfTest {
    static func browser(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let yes = ["https://claude.ai/chat/1", "https://www.claude.ai/", "http://claude.ai", "https://CLAUDE.AI./x", "https://a.b.claude.ai/", "blob:https://claude.ai/123"]
        let not = ["https://claude.ai.example.com/", "https://notclaude.ai/", "https://example.com/claude.ai", "https://example.com/?u=https://claude.ai", "https://claude.ai@example.com/", "about:blank", "file:///claude.ai"]
        check("which addresses are claude.ai", yes.allSatisfy { Policy.isClaude(URL(string: $0)) } && !not.contains { Policy.isClaude(URL(string: $0)) }, "\(yes.filter { !Policy.isClaude(URL(string: $0)) }) \(not.filter { Policy.isClaude(URL(string: $0)) })")
        func ok(_ k: String) -> Bool { Input.parse(k).map { Policy.isBrowserKey($0.0, $0.1) } ?? false }
        check("the browser's own shortcuts, and no others", ["cmd+t", "cmd+r", "ctrl+tab", "ctrl+shift+tab", "cmd+l"].allSatisfy(ok) && !["return", "cmd+return", "cmd+shift+return", "escape", "1", "cmd+1", "y", "space", "tab", "cmd+z", "cmd+v", "cmd+a"].contains(where: ok))
        check("menus of the browser, not of the page", ["History > Back", "Historique > Page précédente", "File > New Tab"].allSatisfy(Policy.isBrowserMenu) && !["Edit > Paste", "Édition > Coller", "Bookmarks > x", "Develop > y", ""].contains(where: Policy.isBrowserMenu))

        func r(_ x: Double, _ y: Double, _ w: Double = 24, _ h: Double = 24) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        func btn(_ l: String) -> Fake { Fake("AXButton", l, r(300, 300, 80)) }
        func page(_ url: String?, _ field: Fake, _ send: Fake, _ extra: [Fake]) -> Fake {
            let nav = Fake("AXGroup", "Navigation", sub: "AXLandmarkNavigation", r(0, 80, 270, 600), [btn("New chat"), Fake("AXLink", "Rose chat", url: "https://claude.ai/chat/2", r(10, 100, 200)), Fake("AXLink", "Allow", url: "https://claude.ai/chat/3", r(10, 120, 200)), btn("Delete old chats")])
            let talk = Fake("AXGroup", "Chat messages", sub: "AXApplicationGroup", r(280, 80, 690, 500), [Fake("AXGroup", "Message 1", sub: "AXDocumentArticle", r(280, 80, 690, 90), [Fake("AXLink", "a source", url: "https://example.com/a", r(300, 90, 90)), btn("Yes to that")])])
            return Fake("AXWebArea", "Garden plans - Claude", url: url, r(0, 80, 1400, 700), [nav, Fake("AXGroup", "", sub: "AXLandmarkMain", r(280, 80, 1000, 700), [talk] + extra + [Fake("AXGroup", "", r(300, 740, 650, 45), [field, send])])])
        }
        let w = main { () -> NSWindow in
            fx.w.orderOut(nil); let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1440, height: 820), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.alphaValue = 0; w.ignoresMouseEvents = true; w.title = "Some other title"; w.contentView = Holder(frame: NSRect(x: 0, y: 0, width: 1440, height: 790)); NSApp.windows.filter { $0 !== w }.forEach { $0.orderOut(nil) }; w.orderBack(nil); return w
        }
        let e = Engine(); e.onlyPid = getpid(); e.onlyPages = true
        var asked: [(q: String, lines: [String], message: String?)] = [], answer = false, during: (() -> Void)?
        e.approve = { q in asked.append((q, e.about.lines, e.about.message)); let a = answer; if let d = during { during = nil; main(d) }; return a }
        func act(_ s: [String: Any]) -> (String, Bool) { asked = []; let (o, ok) = e.drive(["steps": [s]]); return (o.text, ok) }
        func show(_ root: Fake) { main { let h = w.contentView as! Holder; h.root = root; root.up = h }; e.focusId = nil }
        func id(_ f: Fake) -> Int {
            let kind = ["AXButton": "button", "AXLink": "link"][f.role] ?? ""
            return e.run("look", ["find": f.label]).0.text.split(separator: "\n").first { $0.contains(" \(kind)") && $0.contains("\"\(f.label)\"") }.flatMap { Int($0.split(separator: " ")[0]) } ?? -1
        }
        func all(_ root: Fake, _ l: String) -> Fake { root.all(l)[0] }
        func click(_ f: Fake) -> (did: Bool, text: String) { let i = id(f), n = f.presses, r = act(["do": "click", "id": i]); return (r.1 && f.presses == n + 1 && i > 0, "\(i) \(r.0)") }
        func refuses(_ f: Fake) -> Bool { let i = id(f), n = f.presses; return i > 0 && ["click", "double_click", "right_click", "focus"].allSatisfy { let r = act(["do": $0, "id": i]); return !r.1 && r.0.contains("claude.ai") && asked.isEmpty } && f.presses == n }
        let posted = Input.posted

        var field = Fake("AXTextArea", ClaudeWindow.boxLabel, c: ["ProseMirror"], value: "", r(350, 751, 500, 21)), send = btn2()
        func btn2() -> Fake { Fake("AXButton", ClaudeWindow.sendLabel, r(913, 747, 28, 28)) }
        func fresh(_ url: String?, _ extra: [Fake] = []) -> Fake { field = Fake("AXTextArea", ClaudeWindow.boxLabel, c: ["ProseMirror"], value: "", r(350, 751, 500, 21)); send = btn2(); let p = page(url, field, send, extra); show(p); return p }

        // Ordinary use
        var p = fresh("https://claude.ai/chat/1")
        let seen = e.run("look", [:]).0.text, byButton = click(all(p, "New chat")), noAsk = asked.isEmpty, byLink = click(all(p, "Rose chat")), named = click(all(p, "Allow"))
        check("claude.ai: reads, and opens chats by link and by button", seen.contains("a source") && byButton.did && noAsk && byLink.did && !named.did && asked.count == 1, "\(asked) \(byButton) \(byLink) \(seen)")
        check("claude.ai: follows a link in a chat", click(all(p, "a source")).did)
        var x = act(["do": "set", "text": ClaudeWindow.boxLabel, "value": "Hello,\nroses."])
        check("claude.ai: writes, and sends nothing", x.1 && main { field.value } == "Hello,\nroses." && send.presses == 0 && asked.isEmpty, x.0)
        e.focusId = id2(); func id2() -> Int { e.run("look", ["find": ClaudeWindow.boxLabel]).0.text.split(separator: "\n").first { $0.contains("\"" + ClaudeWindow.boxLabel) }.flatMap { Int($0.split(separator: " ")[0]) } ?? -1 }
        x = act(["do": "type", "value": " Please."]); check("claude.ai: adds to it", x.1 && main { field.value } == "Hello,\nroses. Please.", x.0)
        x = act(["do": "key", "keys": "return"])
        check("claude.ai: Return asks, with every word, and no means no", !x.1 && asked.count == 1 && asked[0].message == "Hello,\nroses. Please." && send.presses == 0, "\(asked) \(x.0)")
        answer = true; during = { field.value = "Other words" }; x = act(["do": "click", "id": id(send)])
        check("claude.ai: changed text asks again, then sends", x.1 && asked.count == 2 && asked[1].message == "Other words" && send.presses == 1, "\(asked) \(x.0)"); answer = false
        for k in ["escape", "1", "y", "space", "tab", "cmd+return", "cmd+shift+return", "cmd+z"] { let x = act(["do": "key", "keys": k]); check("claude.ai: does not press \(k)", !x.1 && x.0.contains("no keys") && asked.isEmpty, x.0) }
        check("claude.ai: a button in a message is left alone", refuses(all(p, "Yes to that")))
        x = act(["do": "menu", "path": "Edit > Paste"]); check("claude.ai: no Edit menu", !x.1 && x.0.contains("claude.ai"), x.0)

        // The short name, in the row of the box and elsewhere
        do {
            let p = fresh("https://claude.ai/chat/1"), short = Fake("AXButton", "Send", r(913, 747, 28, 28)), mail = Fake("AXButton", "Send", r(800, 560)), m = p.kids[1]
            main { let c = m.kids.last!; c.kids = []; c.add(Fake("AXGroup", "", r(350, 747, 500, 28), [field])); c.add(Fake("AXGroup", "", c: ["cds-composer-trailing"], r(869, 747, 72, 28), [short])); m.add(Fake("AXGroup", "", r(300, 400, 650, 200), [Fake("AXTextArea", "Email body", value: "Dear Ada", r(310, 440, 600, 100)), mail]), at: 1); field.value = "Hi" }
            check("claude.ai: “Send” on an email draft is left alone", refuses(mail))
            let i = Int(e.run("look", ["find": "Send"]).0.text.split(separator: "\n").filter { $0.contains("\"Send\"") }.last?.split(separator: " ").first ?? "") ?? -1; answer = true; x = act(["do": "click", "id": i]); answer = false
            check("claude.ai: “Send” in the row of the message box asks, then sends", x.1 && asked.count == 1 && asked[0].message == "Hi" && short.presses == 1 && mail.presses == 0, "\(asked) \(x.0)")
        }
        // As Safari shows it: no group around the box and its button.
        func flat(_ extra: [Fake]) -> Fake { let p = fresh("https://claude.ai/chat/1"), m = p.kids[1]; main { m.kids.removeLast(); (extra + [field, send]).forEach { m.add($0) }; field.value = "Hi" }; return p }
        _ = flat([]); x = act(["do": "click", "id": id(send)]); check("claude.ai in Safari: sending asks", asked.count == 1 && asked[0].message == "Hi" && send.presses == 0, x.0)
        _ = flat([Fake("AXButton", "Remove photo.png", r(400, 700))]); x = act(["do": "click", "id": id(send)]); check("claude.ai in Safari: not with something unknown beside it", asked.isEmpty && !x.1, x.0)

        // Something to answer
        let labels = ["Allow once", "Always allow", "Deny", "Run", "Skip", "Submit", "Blue one", "Yes, and don’t ask again"]
        func card(_ l: String) -> Fake { Fake("AXGroup", l, r(300, 500, 650, 200), labels.map(btn)) }
        for (n, l) in [("a permission request", "Permission request: run a command"), ("a question card", "Which colour?"), ("a card with no name", "")] {
            p = fresh("https://claude.ai/chat/1", [card(l)])
            check("claude.ai: leaves every button of \(n)", labels.allSatisfy { refuses(all(p, $0)) }, "\(labels.filter { !refuses(all(p, $0)) })")
            e.focusId = id(all(p, "Deny")); check("claude.ai: no keys while there is \(n)", ["return", "space", "1", "escape", "cmd+return"].allSatisfy { !act(["do": "key", "keys": $0]).1 && asked.isEmpty } && !act(["do": "type", "value": "1"]).1); e.focusId = nil
        }
        p = fresh("https://claude.ai/chat/1", [Fake("AXGroup", "Rename", sub: "AXApplicationDialog", r(300, 300, 400, 200), [btn("OK")])])
        check("claude.ai: a dialog is left alone, and all else waits", refuses(all(p, "OK")) && !click(all(p, "New chat")).did && !act(["do": "set", "text": ClaudeWindow.boxLabel, "value": "x"]).1)

        // Pages inside pages, and addresses that cannot be read
        let inner = Fake("AXWebArea", "", url: "https://example.org/widget", r(300, 300, 400, 200), [btn("Inner yes")])
        p = fresh("https://claude.ai/chat/1", [inner]); check("a page of another site inside claude.ai is left alone", refuses(all(p, "Inner yes")))
        p = Fake("AXWebArea", "Other", url: "https://example.org/", r(0, 80, 1400, 700), [fresh("https://claude.ai/embed", [card("")])]); show(p)
        check("claude.ai inside another site too", refuses(all(p, "Deny")))
        for u in ["https://x.claude.ai/chat/1", ""] { p = fresh(u, [card("Permission request: run")]); check(u.isEmpty ? "no address, but built like Claude: left alone" : "a subdomain too", refuses(all(p, "Deny"))) }

        // Everywhere else as before
        for u in ["https://claude.ai.example.com/chat/1", "https://example.org/"] {
            p = fresh(u, [card("Permission request: run")])
            let quiet = ["Deny", "Skip", "Blue one", "Run"].allSatisfy { click(all(p, $0)).did && asked.isEmpty }, n = all(p, "Allow once").presses
            check("\(URL(string: u)!.host!): as before", quiet && !act(["do": "click", "id": id(all(p, "Allow once"))]).1 && asked.count == 1 && all(p, "Allow once").presses == n)
        }
        check("not one key press or mouse click went out", Input.posted == posted, "\(Input.posted - posted)")
        main { w.orderOut(nil) }
    }

    static func twin() {
        func o(_ p: pid_t, _ s: Double, _ a: Int = 1) -> Twin.Other { Twin.Other(pid: p, started: s, args: a, path: "/x") }
        let me = o(50, 100)
        check("gives way to one that runs already", Twin.first([o(7, 90), me], me: me)?.pid == 7 && Twin.running(wait: 50, { [o(7, 90), me] }, me: me)?.pid == 7)
        check("not to a test, the Claude Code bridge, itself or a newer one", Twin.first([o(7, 90, 3), o(8, 90, 2), me, o(9, 110)], me: me) == nil)
        check("two at the same moment: one stays", (Twin.first([o(40, 100), me], me: me) == nil) != (Twin.first([o(40, 100), me], me: o(40, 100)) == nil))
        let end = nowMs() + 250
        check("waits for an old one that is closing", Twin.running(wait: 3000, { nowMs() < end ? [o(7, 90), me] : [me] }, me: me) == nil)
        let t0 = nowMs(), mine = Twin.look(getpid()), all = Twin.all()
        check("finds real processes", mine != nil && mine!.args > 1 && all.contains { $0.pid == getpid() }, "\(all)")
        print(String(format: "time  looking for another Perch: %.1f ms", nowMs() - t0))
    }

    // MARK: with a real page

    /// `selftest claudepage <address>`: a window with a page made here, under a pretend address.
    static func claudePage(_ address: String) -> Never {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false), web = WKWebView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        w.title = "Page"; w.contentView!.addSubview(web); w.orderFrontRegardless()
        web.loadHTMLString("""
        <title>Garden plans - Claude</title><nav aria-label="Navigation"><a href="#x">Allow</a><button>New chat</button></nav><main><p id=log>log</p>
        <div id=ask role=group aria-label="Which colour?"><button>Deny</button><button>Blue one</button></div><iframe srcdoc="<button>Inner yes</button>" height=40></iframe>
        <div><div id=b contenteditable=true role=textbox aria-multiline=true aria-label="Write your prompt to Claude" class="tiptap ProseMirror"><p><br></p></div><button id=s aria-label="Send message">s</button></div></main>
        <script>const L=t=>log.textContent+=' '+t;document.querySelectorAll('button').forEach(x=>x.onclick=()=>L('clicked:'+(x.id=='s'?'send['+[...b.querySelectorAll('p')].map(p=>p.innerText.trim()).join('/')+']':x.innerText)));if(location.hash=='#quiet')ask.remove();addEventListener('keydown',e=>L('KEY'+e.key),true)</script>
        """, baseURL: address == "none" ? nil : URL(string: address))
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { exit(0) }
        app.run(); exit(0)
    }

    /// Needs Perch's own permission, like `web`.
    static func site() {
        AX.onMain = false
        check("Perch has permission", AXIsProcessTrusted()); if !AXIsProcessTrusted() { return }
        for (address, claude) in [("https://claude.ai/chat/1", true), ("https://claude.ai/chat/1#quiet", true), ("https://claude.ai.example.com/chat/1", false)] {
            let host = URL(string: address)!.host!
            let p = Process(); p.executableURL = Bundle.main.executableURL; p.arguments = ["selftest", "claudepage", address]; try? p.run(); defer { p.terminate() }
            let e = Engine(); e.onlyPid = p.processIdentifier; e.onlyPages = true
            var asked: [String?] = [], answer = false; e.approve = { _ in asked.append(e.about.message); return answer }
            func look() -> String { e.run("look", [:]).0.text }
            func log() -> String { usleep(150_000); return look().split(separator: "\n").first { $0.contains("\"log") }.map(String.init) ?? "" }
            func act(_ s: [String: Any]) -> (String, Bool) { asked = []; let (o, ok) = e.drive(["steps": [s]]); return (o.text, ok) }
            func ordinary() {
                check("\(host): navigation works", act(["do": "click", "text": "New chat", "role": "button"]).1 && log().contains("clicked:New chat"))
                var x = act(["do": "set", "text": ClaudeWindow.boxLabel, "value": "First line,\nSecond é 🙂"])
                check("\(host): writes two lines, with no key and nothing sent", x.1 && !log().contains("KEY") && !log().contains("send"), x.0 + log())
                x = act(["do": "click", "text": ClaudeWindow.sendLabel, "role": "button"])
                check("\(host): sending asks with the text", !x.1 && asked.count == 1 && asked[0].map { ClaudeWindow.same($0, "First line,\nSecond é 🙂") } == true && !log().contains("send"), "\(asked) \(x.0)")
                answer = true; x = act(["do": "click", "text": ClaudeWindow.sendLabel, "role": "button"])
                check("\(host): sent once allowed, exactly that", x.1 && log().contains("send[First line,/Second é 🙂]") && !log().contains("KEY"), x.0 + log())
            }
            let end = nowMs() + 9000; while nowMs() < end, !look().contains("Inner yes") { usleep(100_000) }
            if address.hasSuffix("#quiet") { ordinary() ; continue }
            let clicks = ["Deny", "Blue one", "Inner yes"].map { act(["do": "click", "text": $0, "role": "button"]) }
            if !claude { check("\(host): clicks as before", clicks.allSatisfy(\.1) && log().contains("clicked:Blue one"), "\(clicks.map(\.0))"); continue }
            // Only the page counts here, whatever lies over its window.
            let real = e.sense.panes; e.sense.panes = { real().filter { $0.pid == p.processIdentifier } }; e.mouse.send = { _ in check("\(host): the mouse stays still", false) }
            e.sense.hit = { q in var x: AXUIElement?; AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(p.processIdentifier), Float(q.x), Float(q.y), &x); return x }; e.wished("Move that", new: true)
            let pull = act(["do": "drag", "from": ["text": "Deny"], "to": ["text": "Blue one"]]); check("\(host): no dragging on the page", !pull.1 && asked.isEmpty && pull.0.contains("claude.ai"), pull.0)
            check("\(host): answers nothing, inner page included", clicks.allSatisfy { !$0.1 } && !log().contains("clicked"), "\(clicks.map(\.0)) \(log())")
        }
    }
}
