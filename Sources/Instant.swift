import AppKit

/// Short commands that need no thinking. They run at once through Engine.run, so limits, approvals and Stop apply, and Claude is not asked.
/// Only a request that is exactly one of these phrases counts; anything else goes to Claude.
enum Instant {
    struct Command {
        let steps: [[String: Any]], said: String
        var browser = false, scroll = false
        private var kind: String { steps.count == 1 ? steps[0]["do"] as? String ?? "" : "" }
        var opens: Bool { kind == "open" }
        /// Loses nothing and is easily put right, so it may run before the sentence is over: opening an app, scrolling, and tabs in a browser.
        var harmless: Bool { opens || scroll || (browser && kind == "key" && ["ctrl+tab", "ctrl+shift+tab", "cmd+t"].contains(steps[0]["keys"] as? String ?? "")) }
        /// "Scroll down" is often followed by how far.
        var grows: Bool { scroll && ["Scrolled down", "Scrolled up"].contains(said) }
    }

    private static let lead = try! NSRegularExpression(pattern: "^(?:please|can you|could you|would you|will you|s'il te plait|s'il vous plait|stp|svp|peux tu|tu peux|pourrais tu|pouvez vous|vous pouvez|pourriez vous|est ce que tu peux|est ce que vous pouvez) ")
    private static let tail = try! NSRegularExpression(pattern: " (?:please|thanks|thank you|s'il te plait|s'il vous plait|stp|svp|merci|perch)$")

    /// Lower case, no accents, one spelling of apostrophes and spaces.
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en")).replacingOccurrences(of: "’", with: "'")
            .split { $0.isWhitespace || ",-‐‑–".contains($0) }.joined(separator: " ")
    }
    /// The bare request: without the name, politeness and final punctuation. Nil for a real question ("undo?").
    static func plain(_ text: String) -> String? {
        var s = fold(Wake.strip(text) ?? text), polite = false
        let asks = s.last == "?"
        func trim() { while let c = s.last, ".!…? ".contains(c) { s.removeLast() } }
        trim()
        while true {
            guard let r = [lead, tail].lazy.compactMap({ $0.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) }).first.flatMap({ Range($0.range, in: s) }) else { break }
            s.removeSubrange(r); trim(); polite = true
        }
        return s.isEmpty || (asks && !polite) ? nil : s
    }

    private static let table: [String: Command] = {
        var t: [String: Command] = [:]
        func add(_ phrases: [String], _ c: Command) { for p in phrases { t[p] = c } }
        func key(_ k: String, _ said: String, browser: Bool = false) -> Command { Command(steps: [["do": "key", "keys": k]], said: said, browser: browser) }
        // Back and forward go through the menu: their shortcut, cmd+[, cannot be typed on every keyboard (AZERTY needs Option for it).
        func menu(_ names: [String], _ char: String, _ said: String) -> Command { Command(steps: [["do": "menu", "paths": names, "char": char]], said: said, browser: true) }

        let down = ["scroll down", "scroll vers le bas", "scrolle vers le bas", "scroller vers le bas", "defile vers le bas", "defiler vers le bas", "fais defiler vers le bas", "faire defiler vers le bas", "descends", "descendre"]
        let up = ["scroll up", "scroll vers le haut", "scrolle vers le haut", "scroller vers le haut", "defile vers le haut", "defiler vers le haut", "fais defiler vers le haut", "faire defiler vers le haut", "remonte", "remonter"]
        let sizes: [([String], Int, String)] = [([""], 10, ""), ([" a bit", " a little", " a little bit", " un peu"], 4, " a bit"), ([" a lot", " beaucoup"], 40, " a lot"), ([" a page", " one page", " d'une page", " une page"], 0, " a page")]
        for (phrases, sign, way) in [(down, 1, "down"), (up, -1, "up")] {
            for (ends, lines, how) in sizes {
                let step: [String: Any] = lines == 0 ? ["do": "scroll", "pages": sign] : ["do": "scroll", "lines": sign * lines]
                add(phrases.flatMap { p in ends.map { p + $0 } } + (lines == 0 ? ["page " + way] : []), Command(steps: [step], said: "Scrolled \(way)\(how)", scroll: true))
            }
        }
        add(["next tab", "go to the next tab", "switch to the next tab", "onglet suivant", "l'onglet suivant", "va a l'onglet suivant", "passe a l'onglet suivant", "aller a l'onglet suivant", "passer a l'onglet suivant"], key("ctrl+tab", "Next tab", browser: true))
        add(["previous tab", "go to the previous tab", "switch to the previous tab", "onglet precedent", "l'onglet precedent", "va a l'onglet precedent", "reviens a l'onglet precedent", "passe a l'onglet precedent", "aller a l'onglet precedent", "revenir a l'onglet precedent"], key("ctrl+shift+tab", "Previous tab", browser: true))
        add(["new tab", "a new tab", "open a new tab", "open new tab", "nouvel onglet", "un nouvel onglet", "ouvre un nouvel onglet", "ouvrir un nouvel onglet", "ouvrez un nouvel onglet"], key("cmd+t", "Opened a new tab", browser: true))
        add(["go back", "go back a page", "go back one page", "retour en arriere", "reviens en arriere", "revenir en arriere", "retourne en arriere", "retourner en arriere"],
            menu(["History > Back", "Historique > Page précédente", "Historique > Retour", "Historique > Précédent"], "[", "Went back"))
        add(["go forward", "go forward a page", "go forward one page", "va en avant", "aller en avant", "avance d'une page", "avancer d'une page"],
            menu(["History > Forward", "Historique > Page suivante", "Historique > Avancer", "Historique > Suivant"], "]", "Went forward"))
        add(["reload", "reload the page", "reload this page", "reload page", "refresh", "refresh the page", "refresh this page", "refresh page", "recharge", "recharge la page", "recharge cette page", "recharger la page", "recharger cette page", "actualise", "actualise la page", "actualise cette page", "actualiser", "actualiser la page", "rafraichis", "rafraichis la page", "rafraichir la page"],
            key("cmd+r", "Reloaded", browser: true))
        add(["zoom in", "zoome", "zoomer", "zoom avant", "fais un zoom avant"], key("cmd++", "Zoomed in"))
        add(["zoom out", "dezoome", "dezoomer", "zoom arriere", "fais un zoom arriere"], key("cmd+-", "Zoomed out"))
        add(["undo", "undo that", "undo it", "undo this", "annule ca", "annuler ca", "annule la derniere action", "annuler la derniere action", "defais ca", "defaire"], key("cmd+z", "Undone"))
        return t
    }()
    private static let again: Set<String> = ["again", "once more", "encore", "encore une fois"]
    private static let opening = try! NSRegularExpression(pattern: "^(?:open|launch|ouvre|ouvrir|ouvrez|lance|lancer|lancez) (.+)$")

    /// `browser`: a browser is in front. `last`: a scroll recent enough to repeat. `app`: the bundle id of the one app with exactly this name.
    static func match(_ text: String, browser: Bool, last: Command? = nil, app: (String) -> String? = installed) -> Command? {
        guard let s = plain(text) else { return nil }
        if let c = table[s] { return c.browser && !browser ? nil : c }
        if again.contains(s) { return last }
        guard let m = opening.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s), let id = app(String(s[r])) else { return nil }
        return Command(steps: [["do": "open", "app": id]], said: "Opened \(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? String(s[r]))")
    }

    private static let lock = NSLock()
    private static var known: (stamp: [Date?], ids: [String: Set<String>]) = ([], [:])
    /// Every installed app under its names, as Finder shows it and as the file is called. Read again only when a folder has changed.
    private static func apps() -> [String: Set<String>] {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default, stamp = Engine.appFolders.map { (try? fm.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }
        if stamp == known.stamp { return known.ids }
        var ids: [String: Set<String>] = [:]
        for d in Engine.appFolders {
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") {
                let path = d + "/" + f, id = Bundle(path: path)?.bundleIdentifier ?? ""
                for n in Set([fold(String(f.dropLast(4))), fold(fm.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""))]) { ids[n, default: []].insert(id) }
            }
        }
        known = (stamp, ids); return ids
    }
    /// "Open Notes" may be the start of "open Notes Plus": another installed app's name begins with this one.
    static func goesOn(_ request: String) -> Bool {
        guard let s = plain(request), let m = opening.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { return false }
        return apps().keys.contains { $0.hasPrefix(s[r] + " ") }
    }
    /// Ahead of the first request, so that nobody waits for it.
    static func warm() { DispatchQueue.global(qos: .utility).async { _ = apps() } }

    /// As `installed`, also when the speech model writes one word as two: "text edit". Only where the exact name fits no app.
    static func loosely(_ name: String) -> String? {
        if let id = installed(name) { return id }
        let n = name.filter { $0 != " " }, all = apps(); if all[name] != nil { return nil }
        let ids = all.reduce(into: Set<String>()) { if $1.key.filter({ $0 != " " }) == n { $0.formUnion($1.value) } }
        return ids.count == 1 && ids.first != "" ? ids.first : nil
    }
    /// Exact names only. Two different apps with one name: nil, so Claude can ask.
    static func installed(_ name: String) -> String? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.localizedName.map(fold) == name }.compactMap(\.bundleIdentifier)
        let ids = (apps()[name] ?? []).union(running)
        return ids.count == 1 && ids.first != "" ? ids.first : nil
    }
}
