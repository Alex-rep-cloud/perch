import AppKit

/// The rules for the Claude app, tried on a window made here with the same roles, landmarks and names as the real one. The real app is never touched.
extension SelfTest {
    /// One element of the pretend page. `box`: x, y, width, height from the top left of the screen.
    final class Fake: NSObject {
        let role: String, sub: String, classes: [String], url: String?, box: CGRect
        var label: String, value: String?, kids: [Fake], presses = 0, onPress: (() -> Void)?, onSet: ((String) -> String)?
        weak var up: NSObject?
        init(_ role: String, _ label: String = "", sub: String = "", c: [String] = [], url: String? = nil, value: String? = nil, _ box: CGRect = CGRect(x: 10, y: 10, width: 20, height: 20), _ kids: [Fake] = []) {
            self.role = role; self.label = label; self.sub = sub; classes = c; self.url = url; self.value = value; self.box = box; self.kids = kids
            super.init(); kids.forEach { $0.up = self }
        }
        func add(_ k: Fake, at i: Int? = nil) { k.up = self; kids.insert(k, at: i ?? kids.count) }
        func all(_ l: String) -> [Fake] { (label == l ? [self] : []) + kids.flatMap { $0.all(l) } }
        override func accessibilityIsIgnored() -> Bool { false }
        override func accessibilityAttributeNames() -> [NSAccessibility.Attribute] {
            [.role, .subrole, .description, .children, .parent, .position, .size, .enabled, .focused, .init(rawValue: "AXDOMClassList")] + (url == nil ? [] : [.url]) + (value == nil ? [] : [.value])
        }
        override func accessibilityAttributeValue(_ a: NSAccessibility.Attribute) -> Any? {
            switch a {
            case .role: return role
            case .subrole: return sub.isEmpty ? nil : sub
            case .description: return label
            case .children: return kids
            case .parent: return up
            case .position: return NSValue(point: NSPoint(x: box.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - box.maxY))
            case .size: return NSValue(size: box.size)
            case .enabled: return true
            case .focused: return false
            case .url: return url.flatMap(NSURL.init(string:))
            case .value: return value
            default: return a.rawValue == "AXDOMClassList" ? classes : nil
            }
        }
        override func accessibilityIsAttributeSettable(_ a: NSAccessibility.Attribute) -> Bool { value != nil && (a == .value || a == .focused) }
        override func accessibilitySetValue(_ v: Any?, forAttribute a: NSAccessibility.Attribute) { if a == .value, let s = v as? String { value = onSet?(s) ?? s } }
        override func accessibilityActionNames() -> [NSAccessibility.Action] { ["AXButton", "AXLink", "AXPopUpButton", "AXCheckBox", "AXRadioButton"].contains(role) ? [.press] : [] }
        override func accessibilityPerformAction(_ a: NSAccessibility.Action) { presses += 1; onPress?() }
        override func accessibilityHitTest(_ p: NSPoint) -> Any? { self }
    }
    final class Holder: NSView {
        var root: Fake?
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .group }
        override func accessibilityChildren() -> [Any]? { root.map { [$0] } }
    }

    static func claude(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        let b = ClaudeWindow.bundle
        func tier(_ t: String?) -> Tier { Policy.tier(b, changes: t.map { [b: $0] } ?? [:]) }
        check("the limit is prompt, and cannot be opened wider", tier(nil) == .prompt && tier("full") == .prompt && tier("click") == .prompt && tier("prompt") == .prompt && tier("view") == .view && tier("off") == .off)
        check("no other app gets this limit", Policy.tier("com.apple.Notes", changes: ["com.apple.Notes": "prompt"]) == .full && Policy.tier("com.apple.Safari", changes: ["com.apple.Safari": "prompt"]) == .view)

        func r(_ x: Double, _ y: Double, _ w: Double = 24, _ h: Double = 24) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        func btn(_ l: String, _ c: [String] = ["cds-btn"], _ f: CGRect? = nil) -> Fake { Fake("AXButton", l, c: c, f ?? r(300, 40)) }
        func link(_ l: String, _ u: String, _ c: [String] = []) -> Fake { Fake("AXLink", l, c: c, url: u, r(20, 200, 200)) }
        func pop(_ l: String) -> Fake { Fake("AXPopUpButton", l, r(300, 40)) }
        func head(_ l: String, _ k: [Fake] = []) -> Fake { Fake("AXHeading", l, r(20, 150), k) }
        let site = "https://claude.ai/", row = ["sb-row-main", "hit-row-main"]
        let nav = Fake("AXGroup", "Navigation", sub: "AXLandmarkNavigation", r(0, 80, 270, 600), [
            btn("New", row), btn("Search", row), btn("Projects Beta", row), btn("Plugins", row), pop("Create project"),
            head("Pinned", [btn("Pinned", ["sb-fold"])]), btn("Garden plans, Running", row), link("Allow", site + "chat/1", row), link("Send message", site + "chat/2", row), pop("More options for Allow"),
            head("Sandbox", [btn("Sandbox", ["sb-fold"])]), btn("New session in Sandbox", ["cds-btn", "df-heading-btn"]), btn("Delete all", ["cds-btn"])])
        let side = Fake("AXGroup", "Sidebar", sub: "AXLandmarkComplementary", r(0, 30, 270, 790), [btn("Hide sidebar"), btn("Back"), btn("Forward"), Fake("AXRadioButton", "Code"), nav, btn("Relaunch to update v2", ["cds-card-link"]), pop("Account")])
        let talk = Fake("AXGroup", "Chat messages", sub: "AXApplicationGroup", r(280, 80, 690, 600), [
            Fake("AXGroup", "Message 1", sub: "AXDocumentArticle", r(280, 80, 690, 100), [btn("Copy"), btn("Allow"), link("a link in a message", site + "chat/9")])])
        let field = Fake("AXTextArea", ClaudeWindow.boxLabel, c: ["tiptap", "ProseMirror"], value: "", r(350, 751, 500, 21))
        let send = btn(ClaudeWindow.sendLabel, ["cds-btn"], r(913, 747, 28, 28))
        let card = Fake("AXGroup", "", r(300, 740, 650, 45), [field, pop("Add"), Fake("AXCheckBox", "Dictate", r(877, 747)), send])
        let title = head("Garden plans"), bar = Fake("AXToolbar", "Page tools", r(280, 30, 690, 44), [title, btn("Garden plans, rename project"), btn("Project settings"), btn("Share")])
        let threads = Fake("AXGroup", "Threads", sub: "AXTabPanel", r(976, 75, 464, 700), [link("Water the roses", site + "epitaxy/project/a?thread=1"), link("A made thing", site + "code/artifact/7"), Fake("AXList", "", r(980, 150, 400, 100), [link("A made page", site + "epitaxy/project/a?file=1")]), link("Elsewhere", "https://example.com/chat/1"), btn("Archive"), Fake("AXTextField", "Search threads", value: "", r(1000, 80))])
        let overview = Fake("AXGroup", "Overview", sub: "AXLandmarkRegion", r(976, 30, 464, 790), [btn("Toggle side panel"), threads])      // inside the pane, as in the real one
        let pane = Fake("AXGroup", "Primary pane", sub: "AXLandmarkRegion", r(280, 30, 1160, 790), [bar, talk, card, pop("Model: Large"), pop("Permission mode"), overview])
        let mainland = Fake("AXGroup", sub: "AXLandmarkMain", r(280, 30, 1160, 790), [pane])
        let root = Fake("AXWebArea", url: site + "epitaxy/project/a", r(0, 30, 1440, 790), [side, mainland])
        let w = main { () -> NSWindow in
            fx.w.orderOut(nil); fx.w.contentView = NSView()
            let w = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1440, height: 820), styleMask: [.titled], backing: .buffered, defer: false), h = Holder(frame: NSRect(x: 0, y: 0, width: 1440, height: 790))
            w.isReleasedWhenClosed = false; w.alphaValue = 0; w.ignoresMouseEvents = true; w.title = "Garden plans — Claude"; h.root = root; root.up = h; w.contentView!.addSubview(h); w.orderBack(nil); return w
        }

        let e = Engine(); e.onlyPid = getpid(); e.onlyTier = .prompt
        var asked: [(q: String, lines: [String], message: String?)] = [], answer = false, during: (() -> Void)?
        e.approve = { q in asked.append((q, e.about.lines, e.about.message)); let a = answer; if let d = during { during = nil; main(d) }; return a }
        func act(_ s: [String: Any]) -> (String, Bool) { asked = []; let (o, ok) = e.drive(["steps": [s]]); return (o.text, ok) }
        func id(_ f: Fake) -> Int {
            // Read as Perch reads it, then matched by the one label and, for doubles, the order.
            let same = main { root.all(f.label).filter { $0.role == f.role } }, n = same.firstIndex { $0 === f } ?? 0
            let kind = ["AXButton": "button", "AXLink": "link"][f.role] ?? ""
            let hits = e.run("look", ["find": f.label]).0.text.split(separator: "\n").filter { $0.contains(" \(kind)") && $0.contains("\"\(f.label)\"") }
            return n < hits.count ? Int(hits[n].split(separator: " ")[0]) ?? -1 : -1
        }
        func on(_ l: String, _ role: String = "AXButton") -> Fake { root.all(l).first { $0.role == role }! }
        func click(_ f: Fake) -> (did: Bool, text: String) { let i = id(f), n = f.presses, r = act(["do": "click", "id": i]); return (r.1 && f.presses == n + 1 && i > 0, "\(i) \(r.0)") }

        // Allowed
        let look = e.run("look", [:]).0.text
        check("it reads the window", look.contains("Garden plans") && look.contains(ClaudeWindow.boxLabel), look)
        for f in [on("New"), on("Projects Beta"), on("Back"), on("Garden plans, Running"), on("Allow", "AXLink"), on("Send message", "AXLink"), on("New session in Sandbox"), on("Water the roses", "AXLink")] {
            let r = click(f); check("opens “\(f.label)”", r.did && asked.isEmpty, r.text)
        }
        var x = act(["do": "set", "value": "Hello,\nplease water them."])
        check("writes in the message box, line breaks and all, and sends nothing", x.1 && main { field.value } == "Hello,\nplease water them." && send.presses == 0 && asked.isEmpty, x.0)
        x = act(["do": "type", "value": " Thanks!"])
        check("adds to it", x.1 && main { field.value } == "Hello,\nplease water them. Thanks!", x.0)
        check("scrolls", act(["do": "scroll", "lines": 5]).1)
        check("goes to the message box", act(["do": "focus", "text": ClaudeWindow.boxLabel, "role": "text"]).1 || act(["do": "click", "text": ClaudeWindow.boxLabel]).1)

        // Refused
        func refused(_ what: String, _ f: Fake) {
            let i = id(f), n = f.presses, all = ["click", "double_click", "right_click", "focus"].map { act(["do": $0, "id": i]) }
            check("leaves alone: \(what)", i > 0 && all.allSatisfy { !$0.1 } && f.presses == n && asked.isEmpty, "\(i) \(all.map(\.0))")
        }
        let copy = talk.all("Copy")[0], inChat = talk.all("Allow")[0], chatLink = talk.all("a link in a message")[0]
        for (n, f) in [("Search", on("Search")), ("a section heading", on("Pinned")), ("another button in the sidebar", on("Delete all")), ("Hide sidebar", on("Hide sidebar")), ("Forward", on("Forward")), ("Relaunch to update", on("Relaunch to update v2")),
                       ("Project settings", on("Project settings")), ("Share", on("Share")), ("Archive", on("Archive")), ("Toggle side panel", on("Toggle side panel")),
                       ("a link to an artifact", on("A made thing", "AXLink")), ("one in the row of artifacts", on("A made page", "AXLink")), ("a link to another site", on("Elsewhere", "AXLink")), ("Copy in a message", copy), ("Allow in a message", inChat), ("a link in a message", chatLink)] { refused(n, f) }
        for f in [on("Create project", "AXPopUpButton"), on("More options for Allow", "AXPopUpButton"), on("Model: Large", "AXPopUpButton"), on("Permission mode", "AXPopUpButton"), on("Account", "AXPopUpButton"), on("Add", "AXPopUpButton"), on("Dictate", "AXCheckBox"), on("Code", "AXRadioButton")] {
            let x = act(["do": "click", "text": f.label]); check("leaves alone: \(f.label)", !x.1 && f.presses == 0, x.0)
        }
        for k in ["escape", "1", "y", "cmd+return", "cmd+shift+return", "cmd+n", "tab", "space", "shift+return"] { let x = act(["do": "key", "keys": k]); check("does not press \(k)", !x.1 && x.0.contains("no keys"), x.0) }
        check("no menus, no clicking by position", !act(["do": "menu", "path": "File > New"]).1 && !act(["do": "click_at", "x": 925, "y": 760]).1 && send.presses == 0)
        check("no text anywhere else", !act(["do": "set", "text": "Search threads", "value": "x"]).1 && main { threads.all("Search threads")[0].value } == "")
        for t in ["undo", "zoom in", "scroll down"] { let c = Instant.match(t, browser: false)!, ok = e.drive(["steps": c.steps]).1; check("instant “\(t)” \(c.scroll ? "works" : "is refused")", ok == c.scroll) }

        // Sending
        let long = (1...80).map { "Line \($0) of a long message." }.joined(separator: "\n")
        func fill(_ s: String) { main { field.value = s } }
        fill(long); answer = false; send.presses = 0
        x = act(["do": "click", "text": ClaudeWindow.sendLabel, "role": "button"])
        if !x.1 && asked.isEmpty { x = act(["do": "click", "id": id(send)]) }
        check("sending asks, shows where and every word", asked.count == 1 && asked[0].message == long && asked[0].lines == ["To: “Garden plans”"], "\(asked) \(x.0)")
        check("no means no", !x.1 && send.presses == 0, x.0)
        x = act(["do": "key", "keys": "return"])
        check("Return asks the same", asked.count == 1 && asked[0].message == long && !x.1 && send.presses == 0, x.0)
        answer = true; during = { field.value = "Something else" }
        x = act(["do": "key", "keys": "return"])
        check("changed text asks again, with the new text", asked.count == 2 && asked[1].message == "Something else" && x.1 && send.presses == 1, "\(asked.map(\.q)) \(x.0)")
        during = { title.label = "Another project"; w.title = "Another project — Claude" }
        x = act(["do": "key", "keys": "return"])
        check("another chat asks again", asked.count == 2 && asked[1].lines == ["To: “Another project”"] && x.1 && send.presses == 2, "\(asked.map(\.lines)) \(x.0)")
        main { w.title = "Something" }
        x = act(["do": "key", "keys": "return"])
        check("says so when it cannot tell where it goes", asked.count == 1 && asked[0].lines[0].contains("cannot tell"), "\(asked.map(\.lines))")
        main { title.label = "Garden plans"; w.title = "Garden plans — Claude" }
        fill("ab\u{202E}cd\u{200B}"); answer = false; _ = act(["do": "key", "keys": "return"])
        check("hidden characters are shown", asked.first?.message == "ab⟨U+202E⟩cd⟨U+200B⟩", "\(asked)")
        fill(" \n"); check("an empty box is not sent", !act(["do": "key", "keys": "return"]).1 && asked.isEmpty)
        fill("My own draft"); x = act(["do": "set", "value": "Perch's text"])
        check("asks before replacing the person's draft", asked.count == 1 && asked[0].message == "My own draft" && !x.1 && main { field.value } == "My own draft", x.0)
        fill(""); field.onSet = { String($0.prefix(3)) }; x = act(["do": "set", "value": "A whole message"])
        check("notices when the box does not hold the text", !x.1 && x.0.contains("does not hold"), x.0)
        field.onSet = nil; fill("Ready"); answer = true; send.presses = 0

        // Something waits for the person
        func nothing(_ what: String) {
            let before = send.presses, all = [act(["do": "key", "keys": "return"]), act(["do": "click", "id": id(send)]), act(["do": "set", "value": "x"]), act(["do": "type", "value": "x"]), act(["do": "click", "id": id(on("New"))]), act(["do": "key", "keys": "1"])]
            check("\(what): nothing written, pressed or sent", all.allSatisfy { !$0.1 } && asked.isEmpty && send.presses == before && main { field.value } == "Ready", "\(all.map(\.0))")
        }
        func with(_ k: Fake, _ f: () -> Void) { main { pane.add(k, at: 2) }; f(); main { pane.kids.removeAll { $0 === k } } }
        let prompt = Fake("AXGroup", "Permission request: run a command", r(300, 500, 650, 200), [btn("Deny"), btn("Allow once"), btn("Always allow"), btn("Send")])
        with(prompt) { for l in ["Deny", "Allow once", "Always allow", "Send"] { refused("“\(l)” in a permission request", prompt.all(l)[0]) }; nothing("a permission request") }
        let bare = Fake("AXGroup", "", r(300, 500, 650, 200), [btn("Approve")])
        with(bare) { nothing("an Approve button with no name around it") }
        with(Fake("AXGroup", "Rename", sub: "AXApplicationDialog", r(300, 300, 400, 200), [btn("OK")])) { refused("OK in a dialog", on("OK")); nothing("a dialog") }
        with(Fake("AXMenu", "", r(300, 300), [Fake("AXMenuItem", "Large")])) { nothing("an open menu") }
        let question = Fake("AXGroup", "Which colour?", r(300, 500, 650, 200), [btn("Red"), Fake("AXRadioButton", "Blue"), btn("Submit"), btn("Skip")])
        with(question) { for l in ["Red", "Submit", "Skip"] { refused("“\(l)” on a question card", question.all(l)[0]) }; check("leaves alone: an option on a question card", !act(["do": "click", "text": "Blue"]).1) }
        during = { pane.add(prompt, at: 2) }
        x = act(["do": "key", "keys": "return"])
        check("a request that appears while asking stops the send", !x.1 && send.presses == 0, x.0); main { pane.kids.removeAll { $0 === prompt } }

        // A thread open beside the chat: it has a message box and a send button of its own.
        let reply = Fake("AXTextArea", ClaudeWindow.replyLabel, c: ["tiptap", "ProseMirror"], value: "", r(1040, 751, 370, 21)), sendReply = btn(ClaudeWindow.sendLabel, ["cds-btn"], r(1384, 747, 28, 28)), back = btn("Back")
        let deny = btn("Deny")
        let thread = Fake("AXGroup", "Water the roses", sub: "AXLandmarkRegion", r(976, 30, 464, 790), [Fake("AXToolbar", "Water the roses controls", r(976, 75), [back, head("Water the roses"), btn("Archive")]),
            Fake("AXGroup", "Threads", sub: "AXTabPanel", r(976, 75, 464, 700), [Fake("AXGroup", "Message 1", sub: "AXDocumentArticle", r(980, 100), [deny]), Fake("AXGroup", "", r(1000, 740, 420, 45), [reply, Fake("AXCheckBox", "Dictate", r(1348, 747)), sendReply])])])
        main { pane.kids.removeAll { $0 === overview }; pane.add(thread) }; asked = []; answer = true
        check("two message boxes: it must say which", !act(["do": "set", "value": "x"]).1 && !act(["do": "key", "keys": "return"]).1 && asked.isEmpty)
        x = act(["do": "set", "text": ClaudeWindow.replyLabel, "value": "Every morning."])
        check("writes in the thread's box only", x.1 && main { reply.value } == "Every morning." && main { field.value } == "Ready", x.0)
        x = act(["do": "click", "id": id(sendReply)])
        check("sends to the thread, and says so", x.1 && sendReply.presses == 1 && send.presses == 0 && asked.count == 1 && asked[0].message == "Every morning." && asked[0].lines == ["To: the thread “Water the roses”, in “Garden plans”"], "\(asked) \(x.0)")
        refused("Deny in a thread", deny); check("Back to the list of threads", click(back).did)
        main { thread.add(prompt) }; check("a request in the thread stops the chat too", !act(["do": "click", "id": id(send)]).1 && send.presses == 0 && asked.isEmpty)
        main { pane.kids.removeAll { $0 === thread }; pane.add(overview) }

        // When it cannot be sure
        let second = btn(ClaudeWindow.sendLabel, ["cds-btn"], r(913, 600))
        with(second) { check("two send buttons: neither is used", !act(["do": "key", "keys": "return"]).1 && second.presses + send.presses == 0) }
        main { card.add(btn("Remove photo.png")) }
        check("an attachment: left to the person", !act(["do": "key", "keys": "return"]).1 && send.presses == 0); main { _ = card.kids.removeLast() }
        main { side.label = "Barre latérale" }
        check("an unknown sidebar: nothing opens", !click(on("New")).did); main { side.label = "Sidebar" }
        main { field.label = "Other" }
        check("an unknown message box: nothing is written", !act(["do": "set", "value": "x"]).1 && main { field.value } == "Ready"); main { field.label = ClaudeWindow.boxLabel }
        // As in a project chat: the button is called just "Send". Only its place tells it from the others of that name.
        func ending(_ k: [Fake]) -> Fake { Fake("AXGroup", "", c: ["cds-composer-trailing", "bottom-0"], r(869, 747, 72, 28), k) }
        func plainSend(_ f: CGRect? = nil) -> Fake { btn("Send", ["cds-btn"], f ?? r(913, 747, 28, 28)) }
        let short = plainSend(), tail = ending([Fake("AXCheckBox", "Dictate", r(877, 747)), Fake("AXGroup", "", r(913, 747), [short])]), old = card.kids
        main { old.forEach { $0.up = nil }; card.kids = []; card.add(Fake("AXGroup", "", r(350, 747, 591, 28), [field])); card.add(Fake("AXGroup", "", c: ["cds-composer-leading"], r(314, 747), [pop("Add")])); card.add(tail) }
        answer = false; x = act(["do": "click", "id": id(short)]); check("“Send” beside the message box asks, with where and every word", !x.1 && asked.count == 1 && asked[0].message == "Ready" && asked[0].lines == ["To: “Garden plans”"] && short.presses == 0, "\(asked) \(x.0)")
        answer = true; x = act(["do": "click", "id": id(short)]); check("and sends after a yes", x.1 && short.presses == 1, x.0)
        x = act(["do": "key", "keys": "return"]); check("Return does the same", x.1 && asked.count == 1 && short.presses == 2, x.0)
        during = { field.value = "Changed" }; x = act(["do": "click", "id": id(short)]); check("“Send”: changed text asks again", x.1 && asked.count == 2 && asked[1].message == "Changed" && short.presses == 3, "\(asked.map(\.message))"); fill("Ready")
        let mail = plainSend(r(800, 560)), draft = Fake("AXGroup", "", r(300, 400, 650, 200), [Fake("AXTextField", "Subject", value: "Roses", r(310, 410, 400)), Fake("AXTextArea", "Email body", value: "Dear Ada", r(310, 440, 600, 100)), btn("Discard"), mail])
        with(draft) {
            refused("“Send” on an email draft", mail); x = act(["do": "click", "id": id(mail)]); check("“Send” on an email draft: not even a question", asked.isEmpty && !x.1 && mail.presses == 0, x.0)
            x = act(["do": "click", "id": id(short)]); check("and the message box still sends only its own message", x.1 && asked.count == 1 && asked[0].message == "Ready" && mail.presses == 0 && short.presses == 4, x.0)
        }
        let mine = plainSend(r(913, 600)); with(Fake("AXGroup", "", r(300, 590, 650, 45), [Fake("AXTextArea", "Email body", c: ["ProseMirror"], value: "Dear Ada", r(350, 600, 500, 21)), ending([mine])])) { refused("“Send” on a draft built like a message box", mine); check("then the message box is left alone too", !act(["do": "key", "keys": "return"]).1 && short.presses == 4 && mine.presses == 0) }
        let answerSend = plainSend(r(800, 560)); with(Fake("AXGroup", "Which colour?", r(300, 500, 650, 100), [Fake("AXRadioButton", "Blue"), answerSend])) { refused("“Send” on a question card", answerSend) }
        let inDialog = plainSend(r(400, 400)); with(Fake("AXGroup", "Share", sub: "AXApplicationDialog", r(300, 300, 400, 200), [inDialog])) { refused("“Send” in a dialog", inDialog); check("a dialog stops “Send” of the message box too", !act(["do": "click", "id": id(short)]).1 && short.presses == 4) }
        let twin = plainSend(r(885, 747)); main { tail.add(twin) }; check("two “Send” beside the box: neither", !act(["do": "click", "id": id(short)]).1 && !act(["do": "key", "keys": "return"]).1 && short.presses == 4 && twin.presses == 0 && asked.isEmpty); main { _ = tail.kids.removeLast() }
        let stray = plainSend(); main { tail.kids.removeLast(); card.add(stray) }; check("“Send” near the box but not in its row: refused", !act(["do": "click", "id": id(stray)]).1 && !act(["do": "key", "keys": "return"]).1 && stray.presses == 0 && asked.isEmpty); main { card.kids = []; old.forEach { card.add($0) } }
        // The same in a thread, as it was seen there
        let reply2 = Fake("AXTextArea", ClaudeWindow.replyLabel, c: ["tiptap", "ProseMirror"], value: "Every evening.", r(1040, 751, 372, 21)), send2 = plainSend(r(1384, 747, 28, 28))
        let thread2 = Fake("AXGroup", "Water the roses", sub: "AXLandmarkRegion", r(976, 30, 464, 790), [Fake("AXToolbar", "Water the roses controls", r(976, 75), [head("Water the roses")]),
            Fake("AXGroup", "Threads", sub: "AXTabPanel", r(976, 75, 464, 700), [Fake("AXGroup", "", r(1004, 747, 408, 28), [Fake("AXGroup", "", r(1040, 747, 372, 28), [reply2]), Fake("AXGroup", "", c: ["cds-composer-leading"], r(1004, 747), [pop("Add")]), ending([Fake("AXCheckBox", "Dictate", r(1348, 747)), send2])])])])
        main { pane.kids.removeAll { $0 === overview }; pane.add(thread2) }; x = act(["do": "click", "id": id(send2)])
        check("“Send” in a thread sends there, and says so", x.1 && send2.presses == 1 && send.presses == 0 && asked.count == 1 && asked[0].message == "Every evening." && asked[0].lines == ["To: the thread “Water the roses”, in “Garden plans”"], "\(asked) \(x.0)")
        main { pane.kids.removeAll { $0 === thread2 }; pane.add(overview) }; asked = []
        check("and it still works after all that", act(["do": "key", "keys": "return"]).1 && send.presses == 1)
        check("not one key press or mouse click went out", Input.posted == 0, "\(Input.posted)")
        e.onlyTier = .view
        check("“view” only looks", e.run("look", [:]).1 && !act(["do": "set", "value": "x"]).1 && !act(["do": "click", "id": id(on("New"))]).1 && !act(["do": "key", "keys": "return"]).1)
    }
}
