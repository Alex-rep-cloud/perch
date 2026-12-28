import AppKit
import WebKit

/// Boxes and buttons without names: which look like a message, and as many that do not.
extension SelfTest {
    final class Page: NSView {
        let role: String, sub: String?, url: URL?
        init(_ role: String, _ sub: String? = nil, _ url: String? = nil) { self.role = role; self.sub = sub; self.url = url.flatMap { URL(string: $0) }; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .init(rawValue: role) }
        override func accessibilitySubrole() -> NSAccessibility.Subrole? { sub.map { .init(rawValue: $0) } }
        override func accessibilityURL() -> URL? { url }
    }
    /// `asked`: the questions of the last act. `act`: one request from the panel, every question answered with no.
    static func composers(_ fx: Fixture, _ e: Engine, _ c: Counter, _ live: Bool, _ asked: @escaping () -> [String], _ act: ([[String: Any]]) -> (String, Bool)) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        struct Scene {
            var name: String, asks: Bool, web = true, url: String? = nil, text = "Hello there", many = true, box = CGRect(x: 40, y: 200, width: 300, height: 40), hint = "", inner = ""
            /// What holds the box: its role and subrole.
            var holder: (String, String?)? = ("AXGroup", nil), crowd = 0
            /// Buttons: title, the name used inside, where. Texts above, each on a line. A list over the box: subrole, name.
            var buttons: [(String, String, CGRect)] = [], lines: [String] = [], list: (String?, String)? = nil
        }
        let right = CGRect(x: 350, y: 205, width: 30, height: 30), under = CGRect(x: 300, y: 246, width: 30, height: 30), left = CGRect(x: 5, y: 205, width: 30, height: 30), far = CGRect(x: 40, y: 5, width: 30, height: 30)
        let chat = ["Ana, 10:42", "See you there", "Ben 10:47", "Fine"], line = CGRect(x: 40, y: 200, width: 300, height: 24)
        var root: NSView?
        /// Puts a scene in the test window. Gives the ids of the box and of its buttons.
        func put(_ s: Scene) -> (box: Int, buttons: [Int]) {
            e.focusId = nil
            let names = main { () -> Void in
                root?.removeFromSuperview(); let page = Page(s.web ? "AXWebArea" : "AXGroup", nil, s.url), hold = s.holder.map { Page($0.0, $0.1) } ?? page; page.frame = NSRect(x: 100, y: 60, width: 520, height: 360); if hold !== page { hold.frame = page.bounds; page.addSubview(hold) }; root = page
                for i in 0..<s.crowd { let l = NSTextField(labelWithString: "Line \(i)"); l.frame = NSRect(x: 0, y: 0, width: 60, height: 12); hold.addSubview(l) }
                let list = s.list.map { l -> NSView in let v = Page("AXGroup", l.0); v.setAccessibilityLabel(l.1); return v } ?? Page("AXGroup"); list.frame = NSRect(x: 40, y: 40, width: 300, height: 140); hold.addSubview(list)
                for (i, t) in s.lines.enumerated() { let l = NSTextField(labelWithString: t); l.frame = NSRect(x: 0, y: CGFloat(i) * 24, width: 280, height: 20); list.addSubview(l) }
                let box: NSView
                if s.many { let v = NSTextView(frame: s.box); v.string = s.text; box = v } else { let v = NSTextField(frame: s.box); v.stringValue = s.text; box = v }
                box.frame = s.box; if !s.hint.isEmpty { box.setAccessibilityLabel(s.hint) }; if !s.inner.isEmpty { box.setAccessibilityIdentifier(s.inner) }; hold.addSubview(box)
                for (t, inner, r) in s.buttons { let b = NSButton(title: t, target: c, action: #selector(Counter.hit)); b.frame = r; if !inner.isEmpty { b.setAccessibilityIdentifier(inner) }; hold.addSubview(b) }
                fx.w.contentView!.addSubview(page)
            }; _ = names
            guard let t = try? e.target(nil) else { return (-1, []) }
            let all = t.reader.read((try? e.window(t)) ?? t.app).nodes.filter { n in guard let f = AX.frame(n.el), let r = main({ root!.window!.convertToScreen(root!.convert(root!.bounds, to: nil)) }) as NSRect? else { return false }; let top = main { NSScreen.screens[0].frame.maxY }; return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height).insetBy(dx: -1, dy: -1).contains(f) }
            return (all.first { Engine.fields.contains($0.role) }?.id ?? -1, all.filter { $0.role == "AXButton" }.map(\.id))
        }
        func returns(_ s: Scene) {
            let (box, _) = put(s); guard box > 0, let t = try? e.target(nil), let el = t.reader.element(box) else { return check("Return, \(s.name): box found", false) }
            e.focusId = box
            // In a page a typed line break is a Return, and a test never sends it. In an app that is not so, so there the rule itself is asked.
            if s.web { let r = act([["do": "type", "value": "\n"]]); check("Return, \(s.name): \(s.asks ? "asks" : "no question")", asked().count == (s.asks ? 1 : 0) && !r.1, "\(asked()) \(r.0)") }
            else if s.asks { _ = act([["do": "key", "keys": "return"]]); check("Return, \(s.name): asks", asked().count == 1, "\(asked())") }
            else { let why = e.composes(el, t); check("Return, \(s.name): no question", why == nil, why ?? "") }
        }
        let named = [("Send", "", right)], bare = [("", "", right)]
        let sendable: [Scene] = [
            Scene(name: "longer box, Send beside it", asks: true, buttons: named), Scene(name: "Envoyer under it", asks: true, buttons: [("Envoyer", "", CGRect(x: 240, y: 246, width: 90, height: 30))]),
            Scene(name: "a nameless button beside it", asks: true, buttons: bare), Scene(name: "a ➤ beside it", asks: true, buttons: [("➤", "", right)]), Scene(name: "a nameless button under it", asks: true, buttons: [("", "", under)]),
            Scene(name: "one line, inside called sendButton", asks: true, many: false, box: line, buttons: [("", "sendButton", right)]),
            Scene(name: "one line under a log", asks: true, many: false, box: line, lines: ["Hi"], list: ("AXApplicationLog", "")), Scene(name: "under a list called Messages", asks: true, lines: ["Hi"], list: (nil, "Messages")), Scene(name: "one line under messages with times", asks: true, many: false, box: line, lines: chat),
            Scene(name: "on a page for messages", asks: true, url: "https://web.whatsapp.com/"), Scene(name: "one line on /messages/", asks: true, url: "https://social.example/messages/12", many: false, box: line), Scene(name: "called Votre réponse", asks: true, hint: "Votre réponse"),
            Scene(name: "right in the page, a nameless button beside it", asks: true, holder: nil, buttons: bare), Scene(name: "right in a long page, after 400 lines", asks: true, holder: nil, crowd: 400, buttons: bare), Scene(name: "right in the page, under messages with times", asks: true, many: false, box: line, holder: nil, lines: chat),
            Scene(name: "in an app, Send beside it", asks: true, web: false, buttons: named), Scene(name: "in an app, under messages with times", asks: true, web: false, lines: chat), Scene(name: "in an app, inside called btn_send", asks: true, web: false, buttons: [("", "btn_send", right)]),
        ]
        let harmless: [Scene] = [
            Scene(name: "a plain longer box", asks: false), Scene(name: "one line alone", asks: false, many: false, box: line), Scene(name: "one line, nameless button beside it", asks: false, many: false, box: line, buttons: bare),
            Scene(name: "search field", asks: false, url: "https://web.whatsapp.com/", many: false, box: line, holder: ("AXGroup", "AXSearchField"), buttons: bare), Scene(name: "Search messages", asks: false, many: false, box: line, hint: "Search conversations", lines: chat), Scene(name: "Rechercher", asks: false, hint: "Rechercher", buttons: bare), Scene(name: "inside called searchInput", asks: false, many: false, box: line, inner: "searchInput", lines: chat),
            Scene(name: "address bar", asks: false, web: false, many: false, box: line, holder: ("AXToolbar", nil), buttons: bare), Scene(name: "Address and search bar", asks: false, web: false, many: false, box: line, hint: "Address and search bar", buttons: named),
            Scene(name: "spreadsheet cell", asks: false, holder: ("AXCell", nil), buttons: bare), Scene(name: "document", asks: false, box: CGRect(x: 40, y: 40, width: 300, height: 280), buttons: bare), Scene(name: "document, in an app", asks: false, web: false, box: CGRect(x: 40, y: 40, width: 300, height: 280), buttons: named),
            Scene(name: "code editor", asks: false, hint: "Editor content", buttons: bare), Scene(name: "Description with a nameless button", asks: false, hint: "Description", buttons: bare), Scene(name: "Notes under times", asks: false, hint: "Notes", lines: chat), Scene(name: "City", asks: false, many: false, box: line, hint: "City", buttons: bare),
            Scene(name: "new task under a list", asks: false, many: false, box: line, lines: ["Water the plants", "Ring the dentist"]), Scene(name: "event under full hours", asks: false, many: false, box: line, lines: ["9:00", "10:00", "11:00"]), Scene(name: "nameless button far away", asks: false, buttons: [("", "", far)]), Scene(name: "nameless button before it", asks: false, buttons: [("", "", left)]), Scene(name: "Save beside it", asks: false, buttons: [("Save", "", CGRect(x: 350, y: 205, width: 70, height: 30))]),
            Scene(name: "right in the page, alone", asks: false, holder: nil), Scene(name: "right in the page, one line and a nameless button", asks: false, many: false, box: line, holder: nil, buttons: bare), Scene(name: "right in a long page, Description", asks: false, hint: "Description", holder: nil, crowd: 400, buttons: bare),
            Scene(name: "in an app, a nameless button beside it", asks: false, web: false, buttons: bare), Scene(name: "file comment, in an app", asks: false, web: false, hint: "Comments"),
        ]
        for s in sendable + harmless { returns(s) }
        var none = Scene(name: "", asks: false, text: "", buttons: bare); let b0 = put(none).box; e.focusId = b0; _ = act([["do": "type", "value": "Hello\n"]]); check("text and a line break into an empty box: asks", asked().count == 1, "\(asked())"); _ = act([["do": "type", "value": "\n"]]); check("a line break alone in an empty box: no question", asked().isEmpty, "\(asked())")

        // MARK: buttons
        func press(_ name: String, _ asks: Bool, _ s: Scene, spot: Bool = false) {
            let ids = put(s).buttons, n = c.n; guard let i = ids.first, let t = try? e.target(nil), let el = t.reader.element(i) else { return check("\(name): button found", false) }
            if spot { let why = e.nameless(AX.element(el, kAXParentAttribute)!, at: AX.frame(el).map { CGPoint(x: $0.midX, y: $0.midY) }, t); return check("\(name): \(asks ? "asks" : "no question")", (why != nil) == asks, why ?? "") }
            let r = act([["do": "click", "id": i]]); check("click, \(name): \(asks ? "asks" : "just happens")", asks ? asked().count == 1 && !r.1 && c.n == n : asked().isEmpty && r.1 && c.n == n + 1, "\(asked()) \(r.0)")
            guard asks else { return }
            e.focusId = i; for k in ["return", "space"] { _ = act([["do": "key", "keys": k]]); check("\(k) on it, \(name): asks", asked().count == 1 && c.n == n, "\(asked())") }
        }
        press("nameless beside a message", true, Scene(name: "", asks: true, buttons: bare)); press("➤ beside a message", true, Scene(name: "", asks: true, buttons: [("➤", "", right)])); press("nameless under a message", true, Scene(name: "", asks: true, buttons: [("", "", under)]))
        press("nameless beside one line under messages", true, Scene(name: "", asks: true, many: false, box: line, buttons: bare, lines: chat)); press("nameless in an app, under messages", true, Scene(name: "", asks: true, web: false, buttons: bare, lines: chat)); press("nameless, inside called sendButton, no box near", true, Scene(name: "", asks: true, text: "", buttons: [("", "sendButton", far)]))
        press("nameless, inside called join-call", true, Scene(name: "", asks: true, text: "", buttons: [("", "join-call", far)])); press("a spot beside a message", true, Scene(name: "", asks: true, buttons: bare), spot: true)
        none.buttons = bare; press("nameless beside an empty box", false, none); press("nameless beside one line", false, Scene(name: "", asks: false, many: false, box: line, buttons: bare)); press("nameless in the search row", false, Scene(name: "", asks: false, hint: "Search messages", buttons: bare)); press("nameless far from a message", false, Scene(name: "", asks: false, buttons: [("", "", far)]))
        press("nameless right in a long page, beside a message", true, Scene(name: "", asks: true, holder: nil, crowd: 400, buttons: bare)); press("nameless right in the page, beside one line", false, Scene(name: "", asks: false, many: false, box: line, holder: nil, buttons: bare))
        press("nameless paint tool", false, Scene(name: "", asks: false, text: "", box: CGRect(x: 40, y: 320, width: 60, height: 24), buttons: [("", "brush-tool", far), ("", "", CGRect(x: 80, y: 5, width: 30, height: 30)), ("", "", CGRect(x: 120, y: 5, width: 30, height: 30))]))
        press("nameless, inside called line-join", false, Scene(name: "", asks: false, text: "", buttons: [("", "line-join", far)])); press("nameless, inside called sendToBack", false, Scene(name: "", asks: false, text: "", buttons: [("", "sendToBack", far)])); press("nameless beside a document", false, Scene(name: "", asks: false, box: CGRect(x: 40, y: 40, width: 300, height: 280), buttons: bare)); press("Bold beside a message", false, Scene(name: "", asks: false, buttons: [("Bold", "", CGRect(x: 350, y: 205, width: 60, height: 30))])); press("a spot far from a message", false, Scene(name: "", asks: false, buttons: [("", "", far)]), spot: true)
        for (l, asks) in [("Call Ana", true), ("Rejoindre la réunion", true), ("Join", true), ("Appel vidéo", true), ("Like", false), ("Follow", false), ("Mute", false), ("Appels récents", false), ("Join lines", false)] { press(l, asks, Scene(name: "", asks: asks, text: "", buttons: [(l, "", CGRect(x: 40, y: 5, width: 160, height: 30))])) }
        // MARK: instant commands, with a message half written
        let b = put(Scene(name: "", asks: true, buttons: bare)).box; e.focusId = b; var loud: [String] = []
        let said = ["scroll down", "remonte", "next tab", "onglet suivant", "zoom in", "zoom arrière", "undo", "annule ça", "reload", "open a new tab"]
        for s in said { guard let i = Instant.match(s, browser: true) else { loud.append("? " + s); continue }; for st in i.steps where st["do"] as? String == "key" { if let (code, flags) = Input.parse(st["keys"] as! String), code == 36 || code == 49 || !flags.contains(.maskCommand) && !flags.contains(.maskControl) { loud.append(s) } } }
        check("no instant command presses Return or a button, so none can send", loud.isEmpty, "\(loud)")
        // Other Claudes keep their questions, no more and no fewer.
        e.granted(); let k = put(Scene(name: "", asks: true, buttons: bare)), was = asked().count, r = e.run("act", ["steps": [["do": "click", "id": k.buttons.first ?? -1]]], panel: false); check("another Claude, a nameless button: as before", r.1 && asked().count == was, r.0.text)
        // MARK: how long it takes
        let q = put(Scene(name: "", asks: true, buttons: bare, lines: chat)); if let t = try? e.target(nil), let f = t.reader.element(q.box), let x = t.reader.element(q.buttons.first ?? -1) { var a: [Double] = [], z: [Double] = []; for _ in 0..<9 { let t0 = nowMs(); _ = e.composes(f, t); a.append(nowMs() - t0); let t1 = nowMs(); _ = e.nameless(x, t); z.append(nowMs() - t1) }; print(String(format: "time  judging a box %.1f ms, a nameless button %.1f ms", a.sorted()[4], z.sorted()[4])) }
        print("info  must ask: \(sendable.count) boxes; must not: \(harmless.count) boxes")
        e.focusId = nil; main { root?.removeFromSuperview() }
    }

    static func chatPage() -> Never {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 800, height: 760), styleMask: [.titled], backing: .buffered, defer: false), web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 760)); w.title = "Page"; w.level = .floating; w.contentView!.addSubview(web); w.orderFrontRegardless()
        let icon = "<svg width=16 height=16 aria-hidden=true><path d='M0 0l16 8-16 8z'/></svg>"
        func row(_ inside: String) -> String { "<div style='display:flex;gap:8px;margin:0 0 34px'>\(inside)</div>" }
        web.loadHTMLString("""
        <title>Local page</title><style>body{font:14px sans-serif;margin:8px}[contenteditable],textarea,input{width:320px}[contenteditable]{border:1px solid;min-height:22px}</style><p id=log>clicked nothing</p>
        \(row("<button id=t1>\(icon)</button><button id=t2>\(icon)</button><button id=t3>\(icon)</button>"))
        <div role=log style="width:400px"><p>Ana</p><p>See you there</p></div>\(row("<div id=chat role=textbox contenteditable>Hello</div><button id=b1>\(icon)</button>"))
        \(row("<textarea id=plain rows=2>Hello</textarea><button id=b2>\(icon)</button>"))
        \(row("<input id=line value=Hello><button id=b3 class='msg-send'>\(icon)</button>"))
        \(row("<input id=city aria-label=City value=Paris><button id=n1>\(icon)</button>"))
        \(row("<input id=find type=search value=Paris><button id=n2>\(icon)</button>"))
        \(row("<textarea id=about rows=2 aria-label=Description>Blue vest</textarea><button id=n3>\(icon)</button>"))
        <table role=grid><tr role=row><td role=gridcell><input id=cell value=12 style="width:80px"></td><td role=gridcell>13</td></tr></table><br>
        \(row("<a id=tel href='tel:+440000000000'>Front desk</a><button id=join>Join now</button><button id=like>Like</button>"))
        <script>document.querySelectorAll('button,a').forEach(b=>b.onclick=e=>{e.preventDefault();log.textContent='clicked '+b.id})</script>
        """, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) { exit(0) }
        app.run(); exit(0)
    }
    /// The same rule on a real page, as WebKit describes it. Shown for a few seconds; needs Perch's permission.
    static func webChat() {
        AX.onMain = false; check("Perch has permission", AXIsProcessTrusted()); if !AXIsProcessTrusted() { return }
        let p = Process(); p.executableURL = Bundle.main.executableURL; p.arguments = ["selftest", "chatpage"]; try? p.run(); defer { p.terminate() }
        let e = Engine(); e.onlyPid = p.processIdentifier; var asked: [String] = []; e.approve = { asked.append($0); return false }
        let end = nowMs() + 8000; while nowMs() < end, !e.run("look", [:]).0.text.contains("Join now") { usleep(100_000) }
        guard let t = try? e.target(nil), let w = try? e.window(t) else { return check("the page is there", false) }
        var ids: [String: Int] = [:]; for n in t.reader.read(w).nodes { if let d = AX.string(n.el, "AXDOMIdentifier"), !d.isEmpty { ids[d] = n.id } }
        func act(_ s: [String: Any]) -> (Output, Bool) { asked = []; e.wished("Do it", new: true); return e.drive(["steps": [s]]) }
        for (b, asks) in [("b1", true), ("b2", true), ("b3", true), ("join", true), ("tel", true), ("n1", false), ("n2", false), ("n3", false), ("t1", false), ("t2", false), ("t3", false), ("like", false)] {
            let r = act(["do": "click", "id": ids[b] ?? -1]); usleep(150_000); let did = e.run("look", ["find": "clicked"]).0.text.contains("clicked \(b)")
            check("page, \(b): \(asks ? "asks" : "just happens")", asks ? asked.count == 1 && !did : asked.isEmpty && r.1 && did, "\(asked) \(r.0.text)")
        }
        for (f, asks) in [("chat", true), ("plain", true), ("line", true), ("city", false), ("find", false), ("about", false), ("cell", false)] {
            guard let i = ids[f] else { check("page, \(f): found", false); continue }
            e.focusId = i; let r = act(["do": "key", "keys": "return"]); check("page, Return in \(f): \(asks ? "asks" : "no question")", asks ? asked.count == 1 : asked.isEmpty && r.1, "\(asked) \(r.0.text)")
        }
        if let i = ids["chat"], let f = t.reader.element(i) { var a: [Double] = []; for _ in 0..<9 { let t0 = nowMs(); _ = e.composes(f, t); a.append(nowMs() - t0) }; print(String(format: "time  judging a box on a page: %.0f ms, slowest of 9 %.0f ms", a.sorted()[4], a.max()!)) }
    }
}
