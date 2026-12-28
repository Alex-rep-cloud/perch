import AppKit
import ApplicationServices

/// The Claude app's window, read to decide what Perch may touch there. An allowlist: whatever is not recognised by its place is refused.
/// People approve things in that window, so a name never opens anything by itself; a chat can be called "Allow".
struct ClaudeWindow {
    struct Item {
        var el: AXUIElement? = nil, role: String, sub = "", label = "", classes: [String] = [], url: URL? = nil, frame = CGRect.zero, parent = -1
    }
    enum Place: Equatable { case opens, box, send, no(String) }
    static let bundle = "com.anthropic.claudefordesktop"
    static let boxLabel = "Write your prompt to Claude", replyLabel = "Write your reply to Claude", sendLabel = "Send message", shortSend = "Send"

    private(set) var items: [Item] = [], whole = true, title = ""
    /// claude.ai in a browser rather than the app: the page may be built differently, so less is taken for granted and less is known.
    let web: Bool

    // MARK: reading

    private static let attrs = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, "AXDOMClassList", kAXURLAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
    init(_ window: AXUIElement, web: Bool = false) {
        self.web = web
        title = [kAXTitleAttribute, kAXDescriptionAttribute].lazy.compactMap { AX.string(window, $0) }.first { !$0.isEmpty } ?? ""
        let end = nowMs() + 2500
        var stack = [(window, -1)]
        while let (e, parent) = stack.popLast() {
            guard items.count < 6000, nowMs() < end, let v = AX.batch(e, Self.attrs), v.count == 9, let role = v[0] as? String else { whole = false; return }
            func s(_ i: Int) -> String { v[i] as? String ?? "" }
            var i = Item(el: e, role: role, sub: s(1), label: s(2).isEmpty ? s(3) : s(2), classes: v[4] as? [String] ?? [], url: v[5] as? URL, parent: parent)
            if let p = AX.point(v[6]), let z = AX.size(v[7]) { i.frame = CGRect(origin: p, size: z) }
            items.append(i)
            // What is said in a chat is content. Nothing in it is ever recognised, so it is not even read.
            // Nor is a page inside the page, which can be anybody's.
            if Self.isChat(i) || (web && role == "AXWebArea" && parent >= 0) { continue }
            let me = items.count - 1
            stack += (v[8] as? [AXUIElement] ?? []).reversed().map { ($0, me) }
        }
        locate()
    }
    /// Self-test.
    init(_ items: [Item], title: String = "", whole: Bool = true, web: Bool = false) { self.web = web; self.items = items; self.title = title; self.whole = whole; locate() }

    private static func isChat(_ i: Item) -> Bool { i.sub == "AXDocumentArticle" || i.sub == "AXApplicationLog" || (i.role == "AXGroup" && i.label == "Chat messages") }

    // MARK: finding the parts

    private func up(_ i: Int) -> [Int] { var out: [Int] = [], n = items[i].parent; while n >= 0 { out.append(n); n = items[n].parent }; return out }
    private func under(_ i: Int, _ a: Int?) -> Bool { a.map { up(i).contains($0) } ?? false }
    /// Exactly one, or none.
    private func only(_ ok: (Int) -> Bool) -> Int? { let f = items.indices.filter(ok); return f.count == 1 ? f[0] : nil }
    @inline(never) private func landmark(_ kind: String, _ label: String, _ a: Int?) -> Int? {
        guard let a else { return nil }
        let f = items.indices.filter { items[$0].sub == "AXLandmark" + kind && items[$0].label == label && under($0, a) }
        return f.count == 1 ? f[0] : nil
    }
    /// The landmarks, each exactly one or none.
    private var page: Int?, sidebar: Int?, nav: Int?, main: Int?, pane: Int?, bar: Int?
    /// The pane beside the chat: the overview with its list of threads, or one open thread, by whose name it is then called.
    private var beside: Int?
    private mutating func locate() {
        page = web ? (items.isEmpty ? nil : 0) : only { items[$0].role == "AXWebArea" && items[$0].url?.scheme == "https" && items[$0].url?.host == "claude.ai" }
        sidebar = landmark("Complementary", "Sidebar", page); nav = landmark("Navigation", "Navigation", sidebar)
        main = landmark("Main", "", page); pane = landmark("Region", "Primary pane", main) ?? (web ? main ?? page : nil)
        let p = pane
        beside = only { items[$0].sub == "AXLandmarkRegion" && under($0, p) }
        bar = only { items[$0].role == "AXToolbar" && items[$0].label == "Page tools" && under($0, p) }
        findBoxes()
    }

    /// Every region inside the pane, known or not: what lies in one is not part of the main chat.
    private func inRegion(_ i: Int) -> Bool { up(i).contains { items[$0].sub == "AXLandmarkRegion" && $0 != pane } }
    /// The message boxes: of the chat itself, and of the thread open beside it. Each the only one of its place, or not known.
    private(set) var boxes: [Int] = []
    private mutating func findBoxes() {
        let p = pane, side = beside, all = items.indices.filter { items[$0].role == "AXTextArea" && items[$0].classes.contains("ProseMirror") && under($0, p) }
        let mine = all.filter { !inRegion($0) }, theirs = all.filter { side != nil && under($0, side) }
        boxes = (mine.count == 1 && items[mine[0]].label == Self.boxLabel ? mine : []) + (theirs.count == 1 && items[theirs[0]].label == Self.replyLabel && inThreads(theirs[0]) ? theirs : [])
    }
    private func inThreads(_ i: Int) -> Bool { under(i, beside) && up(i).contains { items[$0].sub == "AXTabPanel" && items[$0].label == "Threads" } }
    /// The chat or project shown, when the page and the window title agree on it; and the thread, when its pane and its heading do.
    func destination(_ box: Int) -> String? {
        guard let bar, let h = only({ items[$0].role == "AXHeading" && under($0, bar) }) else { return nil }
        let name = items[h].label
        guard !name.isEmpty, [" — Claude", " - Claude"].contains(where: { title == name + $0 }) else { return nil }
        if !inRegion(box) { return "“\(name)”" }
        guard let beside, case let thread = items[beside].label, !thread.isEmpty, only({ items[$0].role == "AXHeading" && items[$0].label == thread && !up($0).filter { items[$0].role == "AXToolbar" }.isEmpty && under($0, beside) }) != nil else { return nil }
        return "the thread “\(thread)”, in “\(name)”"
    }

    /// Something is waiting for the person, or may be. Words can only close things here, never open them.
    private static let waits = try! NSRegularExpression(pattern: "^(?:permission request|(?:always |don.t )?(?:allow|approve)|deny|reject|decline|refuse|(?:toujours )?autoriser|refuser|approuver)\\b", options: .caseInsensitive)
    var waiting: String? {
        if !whole { return "its window could not be read completely" }
        if page == nil || pane == nil { return "its window does not look the way Perch knows it" }
        let dialogs: Set<String> = ["AXApplicationDialog", "AXApplicationAlertDialog", "AXDialog", "AXSystemDialog"], roles: Set<String> = ["AXSheet", "AXDialog", "AXPopover", "AXMenu", "AXMenuItem"]
        if items.contains(where: { dialogs.contains($0.sub) || roles.contains($0.role) }) { return "a dialog or menu is open there" }
        let p = pane, bar = bar
        if items.indices.contains(where: { (web ? !inNav($0) : under($0, p)) && !under($0, bar) && (!web || items[$0].role != "AXStaticText") && Self.waits.firstMatch(in: items[$0].label, range: NSRange(items[$0].label.startIndex..., in: items[$0].label)) != nil }) { return "Claude is asking the user something there" }
        return nil
    }

    // MARK: deciding

    /// Links that open a chat, a project or a thread, by where they lead.
    private static func opensChat(_ u: URL?) -> Bool {
        guard let u, u.scheme == "https", u.host == "claude.ai" else { return false }
        return u.path.range(of: "^/(?:epitaxy/project|project|chat)/[A-Za-z0-9_-]+/?$", options: .regularExpression) != nil
    }

    private func inNav(_ i: Int) -> Bool { up(i).contains { items[$0].sub == "AXLandmarkNavigation" || (items[$0].sub == "AXLandmarkComplementary" && items[$0].label == "Sidebar") } }
    /// On claude.ai: links lead somewhere, and so do the buttons of the navigation. Any other button could be an answer.
    private func webPlace(_ i: Int) -> Place {
        if boxes.contains(i) { return .box }
        if boxes.contains(where: { if case .success(let s) = sending($0) { return s == i }; return false }) { return .send }
        if items[i].role == "AXLink" && Self.leads(items[i].url) { return .opens }
        return items[i].role == "AXButton" && inNav(i) ? .opens : .no("Perch cannot tell for sure what that does")
    }
    static func leads(_ u: URL?) -> Bool { ["https", "http"].contains(u?.scheme?.lowercased() ?? "") }
    /// For a page whose address cannot be read: does it look like Claude, or like Claude asking something?
    var looksLikeClaude: Bool {
        items.contains { ($0.role == "AXTextArea" && [Self.boxLabel, Self.replyLabel].contains($0.label)) || $0.label.lowercased().hasPrefix("permission request") }
    }

    func place(_ i: Int) -> Place {
        if let w = waiting { return .no(w) }
        if web { return webPlace(i) }
        let me = items[i], isButton = me.role == "AXButton", isLink = me.role == "AXLink"
        if boxes.contains(i) { return .box }
        guard isButton || isLink else { return .no("that is not something Perch may use there") }
        if under(i, sidebar) {
            guard let nav, let side = sidebar else { return .no("the sidebar does not look the way Perch knows it") }
            if !under(i, nav) { return isButton && me.label == "Back" && i < nav && i > side ? .opens : .no("only Back may be used up there") }
            // Its fixed entries come first; everything from the first heading on is the person's own chats and projects.
            let first = items.indices.first { items[$0].role == "AXHeading" && under($0, nav) } ?? Int.max
            if up(i).contains(where: { items[$0].role == "AXHeading" }) { return .no("that only folds a section") }
            let row = me.classes.contains("sb-row-main")
            if i < first { return row && isButton && ["New", "New chat", "Projects", "Projects Beta"].contains(me.label) ? .opens : .no("only New and Projects may be used there") }
            if row { return .opens }
            return isButton && me.classes.contains("df-heading-btn") && me.label.hasPrefix("New session in ") ? .opens : .no("only chats and projects may be opened in the sidebar")
        }
        if under(i, pane) {
            if boxes.contains(where: { if case .success(let s) = sending($0) { return s == i }; return false }) { return .send }
            if inRegion(i) {
                if isLink { return inThreads(i) && !up(i).contains { items[$0].role == "AXList" } && Self.opensChat(me.url) ? .opens : .no("only threads may be opened there") }
                // Back from a thread to the list: in the bar of that pane, which carries the pane's name.
                if let beside, me.label == "Back", under(i, beside), up(i).contains(where: { items[$0].role == "AXToolbar" && items[$0].label == items[beside].label + " controls" }) { return .opens }
                return .no("Perch cannot tell for sure what that does")
            }
            let p = pane, talk = items.indices.contains { Self.isChat(items[$0]) && under($0, p) && !inRegion($0) }
            return isLink && !talk && Self.opensChat(me.url) && !up(i).contains { items[$0].role == "AXToolbar" } ? .opens : .no("Perch cannot tell for sure what that does")
        }
        return .no("Perch cannot tell for sure what that does")
    }

    /// Whether a button stands in the row of buttons that ends a message box.
    private func ends(_ s: Int) -> Int? { up(s).first { items[$0].classes.contains("cds-composer-trailing") } }
    /// The button that sends this message box, when it is that beyond doubt. A permission request can have a "Send" of its own,
    /// so it must be the only one in that chat, next to the box, with nothing unknown around the two.
    /// Plain "Send" is also on cards that send an email or an answer, so that word counts for nothing: its place does, in the row of this very box.
    func sending(_ b: Int) -> Result<Int, Fail> {
        func no(_ s: String) -> Result<Int, Fail> { .failure(Fail("Nothing was sent: " + s + ". Do not try another way; ask the user to send it.", refused: true)) }
        if let w = waiting { return no(w) }
        let p = pane, aside = inRegion(b)
        guard let s = only({ items[$0].role == "AXButton" && (items[$0].label == Self.sendLabel || (items[$0].label == Self.shortSend && ends($0) != nil)) && under($0, p) && inRegion($0) == aside }) else { return no("there is no send button Perch knows for sure") }
        let mine = up(b)
        guard let card = up(s).first(where: { mine.contains($0) }), card == p ? web : card != beside && under(card, p) else { return no("the send button does not belong to the message box") }
        if items[s].label == Self.shortSend {
            guard let row = ends(s), items[row].parent == card, items.indices.filter({ ["AXTextArea", "AXTextField", "AXComboBox"].contains(items[$0].role) && under($0, card) }) == [b] else { return no("the send button does not belong to the message box") }
        }
        let f = items[b].frame, c = CGPoint(x: items[s].frame.midX, y: items[s].frame.midY)
        guard c.x > f.minX, c.y > f.minY - 10, c.y < f.maxY + 80 else { return no("the send button is not next to the message box") }
        let known = ["Dictate", "Talk to Claude", "Stop response", "Add"]
        // Safari leaves out groups that only do layout. Then what is close by counts as being with the message.
        let near = f.insetBy(dx: -80, dy: -120)
        if items.indices.contains(where: { $0 != b && $0 != s && under($0, card) && (card != p || near.intersects(items[$0].frame)) && ["AXButton", "AXCheckBox", "AXRadioButton", "AXLink", "AXTextField", "AXTextArea", "AXComboBox"].contains(items[$0].role) && !known.contains(items[$0].label) }) {
            return no("something Perch does not know, perhaps an attachment, is with the message")
        }
        return .success(s)
    }

    /// The item for an element; for the text or picture inside a button or link, that button or link.
    func find(_ e: AXUIElement) -> Int? {
        var n = e
        for _ in 0..<6 {
            // Not among those read: part of a chat, or newer than the reading.
            guard let i = items.firstIndex(where: { $0.el.map { CFEqual($0, n) } == true }) else { return nil }
            if ["AXButton", "AXLink", "AXTextArea"].contains(items[i].role) { return i }
            guard ["AXStaticText", "AXImage", "AXGroup"].contains(items[i].role) else { return nil }
            guard let u = AX.element(n, kAXParentAttribute) else { return nil }
            n = u
        }
        return nil
    }

    // MARK: text

    /// What the box holds, as the person sees it: pages add a line end, and write some spaces their own way.
    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: "\u{FFFC}", with: "")
        while t.hasSuffix("\n") { t.removeLast() }
        return t
    }
    /// The same words in the same lines. Pages count the end of a paragraph as one line break or as two.
    static func same(_ a: String, _ b: String) -> Bool {
        func f(_ s: String) -> [Substring] { plain(s).split(separator: "\n", omittingEmptySubsequences: true) }
        return f(a) == f(b)
    }
    /// Characters nobody can see, written out, so that a message cannot hide anything from the person who approves it.
    static func visible(_ s: String) -> String {
        s.unicodeScalars.map { u in hidden(u) ? "⟨U+" + String(u.value, radix: 16, uppercase: true) + "⟩" : String(u) }.joined()
    }
    static func hidden(_ u: Unicode.Scalar) -> Bool {
        if u == "\n" || u == "\t" || u.value == 0x200D || (0xFE00...0xFE0F).contains(u.value) { return false }       // the last two belong to emoji
        return [.control, .format, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator].contains(u.properties.generalCategory) || [0x115F, 0x1160, 0x2800, 0x3164].contains(u.value)
    }
}
