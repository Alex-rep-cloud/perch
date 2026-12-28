import AppKit

/// Boxes a message is written in, and what sends it, when neither has a name: judged by what stands around them.
/// Only for requests in Perch's own panel, and only ever to add a question. Other Claudes are asked about Return and unlabelled spots anyway.
extension Policy {
    private static func re(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: .caseInsensitive) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    private static let talk = re("\\b(?:messages?|comments?|reply|chat|tweet|what's (?:happening|on your mind)|commentaires?|répondre|réponse|discussion|quoi de neuf)\\b")
    static func isTalk(_ name: String) -> Bool { has(talk, plainly(name)) }
    private static let seek = re("\\b(?:search|find|filter|address (?:and|bar)|url|web address|go to|recherche[rz]?|chercher|filtrer|adresse web|barre d'adresse)\\b")
    static func seeks(_ name: String) -> Bool { has(seek, plainly(spread(name))) }
    /// "sendButton", "btn_send" and "send-btn" as words.
    static func spread(_ s: String) -> String { s.replacingOccurrences(of: "(?<=[a-z0-9])(?=[A-Z])|[_\\-.:/]+", with: " ", options: .regularExpression) }
    private static let hint = re("\\b(?:send|submit|publish|reply|call|dial|share|upload|envoyer|publier|répondre|appeler|rejoindre|(?<!line )(?<!stroke )(?<!path )join)\\b"), layers = re("\\bsend (?:to )?(?:back|behind)|\\bcall (?:to action|out)\\b")
    /// What the inside of an app or a page calls a button that shows no name.
    static func hints(_ inner: String) -> Bool { let s = spread(inner); return has(hint, s) && !has(layers, s) }
    private static let chats = re("^(?:web\\.whatsapp\\.com|(?:www\\.)?messenger\\.com|(?:\\w+\\.)?discord\\.com/channels|app\\.slack\\.com|teams\\.(?:microsoft|live)\\.com|web\\.telegram\\.org|(?:chat|messages)\\.google\\.com)|/(?:messages?|messaging|messagerie|chats?|direct|dms?|conversations?)(?:/|$)")
    static func isChat(_ url: URL) -> Bool { has(chats, "\(url.host ?? "")\(url.path)") }
    private static let time = re("(?:^|\\s)(?:[01]?\\d|2[0-3])[:h.](?!00)[0-5]\\d(?:\\s?[ap]\\.?m\\.?)?$"), talks = re("\\b(?:messages|conversation|chat|discussion|thread|fil de discussion)\\b")
    /// A line that ends in a time of day, not on the hour: "Ana, 10:42". A day in a calendar has full hours.
    static func isStamp(_ s: String) -> Bool { s.count < 60 && has(time, plainly(s)) }
    static func isConversation(_ name: String) -> Bool { has(talks, plainly(name)) }
    static func dials(_ url: URL) -> Bool { ["tel", "facetime", "facetime-audio", "callto", "sip", "zoommtg", "msteams"].contains(url.scheme?.lowercased() ?? "") }
}

extension Engine {
    private func words(_ e: AXUIElement) -> [String] {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute].compactMap { AX.string(e, $0) } + (AX.element(e, kAXTitleUIElementAttribute).map { [Self.liveLabel($0)] } ?? [])
    }
    private func inner(_ e: AXUIElement) -> String { ([kAXIdentifierAttribute, "AXDOMIdentifier"].compactMap { AX.string(e, $0) } + (AX.copy(e, "AXDOMClassList") as? [String] ?? [])).joined(separator: " ") }
    private static func readable(_ s: String) -> Bool { s.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } }
    /// Everything below `e`, nearest first, as long as there is time.
    private func below(_ e: AXUIElement, _ most: Int, _ end: Double, _ each: (AXUIElement, String) -> Bool) {
        var q = [e], i = 0
        while i < q.count, i < most, nowMs() < end { let x = q[i]; i += 1; if each(x, AX.string(x, kAXRoleAttribute) ?? "") { q += AX.elements(x, kAXChildrenAttribute) } }
    }
    /// Shows no letter or digit: only a picture, or a sign such as ➤.
    private func isNameless(_ e: AXUIElement) -> Bool {
        if words(e).contains(where: Self.readable) { return false }
        var named = false
        below(e, 12, nowMs() + 60) { x, role in
            if named || ([kAXTitleAttribute, kAXDescriptionAttribute].compactMap { AX.string(x, $0) } + (role == "AXStaticText" ? [AX.string(x, kAXValueAttribute) ?? ""] : [])).contains(where: Self.readable) { named = true }
            return !named
        }
        return !named
    }
    /// The children of `x` from the nearest to `c` outwards: pages often put thousands of things side by side, without the boxes that hold them.
    private static func around(_ c: AXUIElement, in x: AXUIElement) -> [AXUIElement] {
        let all = AX.elements(x, kAXChildrenAttribute); guard let i = all.firstIndex(where: { CFEqual($0, c) }) else { return Array(all.suffix(60)) }
        return (max(0, i - 40)..<min(all.count, i + 21)).sorted { abs($0 - i) < abs($1 - i) }.map { all[$0] }
    }
    /// A small thing in the same row as the box, or for a longer box right under it.
    private static func beside(_ r: CGRect, _ box: CGRect, _ many: Bool) -> Bool {
        guard r.height <= 64, r.width <= 240 else { return false }
        if r.midY > box.minY - 12, r.midY < box.maxY + 12 { return max(r.minX - box.maxX, box.minX - r.maxX) <= 80 }
        return many && r.minY >= box.maxY - 6 && r.minY <= box.maxY + 44 && r.midX >= box.minX - 20 && r.midX <= box.maxX + 60
    }

    /// Why Return in `f`, or a button beside it, may send what is written there; nil when nothing around it says so. `typing`: text about to go in.
    func composes(_ f: AXUIElement, typing: String = "", _ t: Target) -> String? {
        let role = AX.string(f, kAXRoleAttribute) ?? "", many = role == "AXTextArea"
        guard Self.fields.contains(role), AX.settable(f, kAXValueAttribute), AX.string(f, kAXSubroleAttribute) != kAXSecureTextFieldSubrole as String, let box = AX.frame(f) else { return nil }
        let value = AX.string(f, kAXValueAttribute) ?? "", names = words(f).filter { $0 != value || value.isEmpty }, name = names.joined(separator: " / ")
        guard Self.readable(typing) || (value != AX.string(f, kAXPlaceholderValueAttribute) && value.unicodeScalars.contains { !CharacterSet.whitespacesAndNewlines.contains($0) && $0.value != 0xFFFC && $0.properties.generalCategory != .format }) else { return nil }
        if Policy.seeks(name + " " + inner(f)) { return nil }
        if let w = try? window(t), let all = AX.frame(w), box.height > max(240, all.height * 0.3) { return nil }          // a document, not a message
        // What it is in: a search field, a tool bar or a cell of a table is none; the page may be one for messages.
        let why = "What is written there may be sent.", end = nowMs() + 350; var up: [AXUIElement] = [f], n = AX.element(f, kAXParentAttribute), web = false, chat = Policy.isMessaging(t.bundle)
        while let x = n, up.count < 60, nowMs() < end {
            let r = AX.string(x, kAXRoleAttribute) ?? "", sub = AX.string(x, kAXSubroleAttribute) ?? ""
            if r == "AXWebArea" { web = true; if let u = AX.copy(x, kAXURLAttribute) as? URL, Policy.isChat(u) { chat = true }; up.append(x); break }
            if r == "AXWindow" { up.append(x); break }; if r == "AXApplication" { break }
            if up.count < 12, ["AXSearchField", "AXLandmarkSearch"].contains(sub) || r == "AXCell" || r == "AXToolbar" { return nil }
            up.append(x); n = AX.element(x, kAXParentAttribute)
        }
        let talk = Policy.isTalk(name), named = Self.readable(name)
        if chat, many || talk || !named { return why }
        if web, talk { return why }
        // Beside it: something that sends, by its name or by what the page calls it; or, for a longer box without a name, a button that shows none.
        var sends = false, blank = false
        for (i, x) in up.enumerated().dropFirst().prefix(5) where !sends {
            for c in Self.around(up[i - 1], in: x) { below(c, 120, end) { y, r in
                guard r == "AXButton" else { return !sends && !CFEqual(y, f) && !["AXTable", "AXOutline", "AXList"].contains(r) }
                guard let b = AX.frame(y), Self.beside(b, box, many) else { return false }
                let l = Self.liveLabel(y), bare = isNameless(y)
                if Policy.sends(l) && Policy.kept(l) || Policy.replies(l) || (bare && Policy.hints(inner(y))) { sends = true } else if bare, b.midX > box.midX { blank = true }
                return false
            } }
        }
        if sends { return why }
        if web, many, !named, blank { return why }
        guard !named || talk else { return nil }
        return conversation(above: box, up, end) ? why : nil
    }
    /// A list of messages over the box: marked as one, called one, or with times of day.
    private func conversation(above box: CGRect, _ up: [AXUIElement], _ end: Double) -> Bool {
        for (i, x) in up.enumerated().dropFirst().prefix(10) {
            var stamps = 0          // a page may give every line of a chat as a child of its own
            for c in Self.around(up[i - 1], in: x) where !CFEqual(c, up[i - 1]) {
                guard nowMs() < end else { return false }
                guard let r = AX.frame(c), r.maxY <= box.minY + 8, min(r.maxX, box.maxX) - max(r.minX, box.minX) > box.width / 3 else { continue }
                var found = false
                below(c, 250, end) { y, role in
                    if AX.string(y, kAXSubroleAttribute) == "AXApplicationLog" { found = true }
                    if ["AXList", "AXTable", "AXOutline", "AXScrollArea", "AXGroup"].contains(role), Policy.isConversation([kAXTitleAttribute, kAXDescriptionAttribute].compactMap { AX.string(y, $0) }.joined(separator: " ")) { found = true }
                    if role == "AXStaticText", Policy.isStamp(AX.string(y, kAXValueAttribute) ?? "") { stamps += 1; if stamps > 1 { found = true } }
                    return !found
                }
                if found { return true }
            }
        }
        return false
    }

    /// Why a click on something that shows no name has to be asked about; nil when it shows one, or nothing speaks for it. `at`: the spot, when the thing itself is large.
    func nameless(_ b: AXUIElement, at p: CGPoint? = nil, _ t: Target) -> String? {
        let role = AX.string(b, kAXRoleAttribute) ?? ""
        if role == "AXLink", let u = AX.copy(b, kAXURLAttribute) as? URL, Policy.dials(u) { return "It may start a call." }
        guard ["AXButton", "AXMenuButton", "AXImage", "AXGroup", "AXLink", "AXUnknown"].contains(role), let own = AX.frame(b) else { return nil }
        let large = own.height > 64 || own.width > 240
        if large, p == nil { return nil }
        if !large {
            guard isNameless(b) else { return nil }
            if role == "AXButton", Policy.hints(inner(b)) { return "It shows no name, but may send, share or call." }
        }
        let r = large ? CGRect(x: p!.x - 1, y: p!.y - 1, width: 2, height: 2) : own, end = nowMs() + 300
        var n: AXUIElement? = b, last: AXUIElement?, hops = 0, boxes: [AXUIElement] = []
        while let x = n, hops < 8, nowMs() < end, boxes.isEmpty, AX.string(x, kAXRoleAttribute) != "AXApplication" {
            for c in last.map({ Self.around($0, in: x) }) ?? [x] { below(c, 120, end) { y, role in
                guard Self.fields.contains(role) else { return true }
                if let f = AX.frame(y), Self.beside(r, f, role == "AXTextArea") { boxes.append(y) }
                return false
            } }
            last = x; n = AX.element(x, kAXParentAttribute); hops += 1
        }
        return boxes.contains { composes($0, t) != nil } ? "It shows no name and stands beside a message, so it may send it." : nil
    }
}
