import AppKit

/// `prompt` is for the Claude app alone: read, open chats, write a message, and send it once the person has approved it. See ClaudeWindow.
enum Tier: String { case off, view, prompt, click, full }

/// What Perch may do in each app. Enforced here, in the app that holds the permission, not by the model.
enum Policy {
    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Perch")
    static var file: URL { dir.appendingPathComponent("policy.json") }

    /// Never controllable, whatever policy.json says: these are where a person approves things.
    private static let locked: Set<String> = [
        "com.apple.securityagent", "com.apple.localauthentication.uiagent", "com.apple.coreservices.uiagent",
        "com.apple.usernotificationcenter", "local.perch.app",
    ]
    private static let off = ["1password", "bitwarden", "lastpass", "dashlane", "keepass", "com.apple.passwords", "com.apple.keychainaccess"]
    private static let view = [
        "com.apple.safari", "com.google.chrome", "org.mozilla", "com.microsoft.edgemac", "company.thebrowser", "com.brave",
        "com.operasoftware", "com.vivaldi", "com.openai.atlas", "com.apple.systempreferences",
    ]
    private static let click = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty",
        "com.github.wez.wezterm", "com.microsoft.vscode", "com.todesktop", "dev.zed", "com.jetbrains", "com.apple.dt.xcode",
        "com.sublimetext", "com.apple.scripteditor2", "com.apple.automator",
    ]
    private static let messaging = [
        "com.apple.mobilesms", "com.tinyspeck", "com.hnc.discord", "net.whatsapp", "ru.keepcoder.telegram", "org.telegram",
        "com.microsoft.teams", "org.whispersystems", "com.facebook", "us.zoom", "com.apple.mail", "com.readdle", "com.microsoft.outlook",
    ]

    private static func saved() -> [String: String] {
        guard let d = try? Data(contentsOf: file), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return j["apps"] as? [String: String] ?? [:]
    }

    /// `changes` is the person's policy.json; the self-test passes its own.
    static func tier(_ bundle: String, changes: [String: String]? = nil) -> Tier {
        let b = bundle.lowercased()
        if locked.contains(b) { return .off }
        let chosen = (changes ?? saved()).first(where: { $0.key.lowercased() == b }).flatMap({ Tier(rawValue: $0.value) })
        // People approve what other Claudes do in there, so it can be closed further but never opened wider.
        if b == ClaudeWindow.bundle { return chosen == .off || chosen == .view ? chosen! : .prompt }
        if let t = chosen, t != .prompt { return t }
        if off.contains(where: b.contains) { return .off }
        if view.contains(where: b.hasPrefix) { return .view }
        if click.contains(where: b.hasPrefix) { return .click }
        return .full
    }

    // Labels whose effect leaves the Mac, costs money, grants access or loses data. English and French.
    private static let risky = try! NSRegularExpression(pattern:
        "\\b(send|delete|remove|erase|trash|pay|buy|purchase|order|checkout|check out|submit|publish|post|share|transfer|confirm|discard|don.t save|replace|sign out|log out|unsubscribe|uninstall|install|reset|allow|authorize|approve|accept|agree|empty|sign[ -]?in|log[ -]?in|subscribe|quit|"
        + "envoyer|supprimer|effacer|corbeille|payer|acheter|commander|valider|soumettre|publier|partager|virement|confirmer|ne pas enregistrer|remplacer|déconnexion|désinstaller|installer|réinitialiser|autoriser|accepter|vider|"
        + "se connecter|connectez-vous|s.identifier|identifiez-vous|s.abonner|abonnez-vous|réserver|réservez|quitter)\\b",
        options: .caseInsensitive)

    /// Words that are an action only when they lead the label: "Book now", not "Address Book" or "Bookmarks".
    private static let leading = try! NSRegularExpression(pattern:
        "(?:^|\\b(?:to|and|&) )(?:book|reserve)(?: (?:now|it|this|here|online|again|with|for|an?|my|your|the|tickets?|tables?|rooms?|flights?|hotels?|appointments?|seats?|stay|trip)\\b.*)?$|^connexion$", options: .caseInsensitive)
    private static let goAhead = try! NSRegularExpression(pattern:
        "^(?:(?:yes|yep|ok|okay|oui)\\b.*|(?:continue|next|proceed|done|apply|finish|got it|i understand|understood|go ahead|let.s go|start|continuer|suivant|poursuivre|d.accord|terminer|terminé|appliquer|compris|j.ai compris|c.est parti|commencer|démarrer)(?:[ ,]+(?:anyway|now|to|with|without|and|quand même|maintenant|vers|avec|sans|et)\\b.*)?)[ .!…>→]*$",
        options: .caseInsensitive)
    // What a dialog says, in sentences: "will be deleted" matters as much as "delete".
    static let money = try! NSRegularExpression(pattern:
        "[$€£¥]\\s?\\d|\\d\\s?(?:[$€£¥]|(?:usd|eur|gbp|chf)\\b)|"
        + "\\b(?:charged|charges|payments?|paid|price|cost|costs|fees?|billed|billing|invoice|refund|credit card|debit card|subscription|free trial|renews|dollars?|euros?|"
        + "paiements?|payant|payante|prix|coût|coûte|coûtera|montant|frais|facture|facturé|facturée|facturation|débité|débitée|prélevé|prélevée|prélèvement|remboursement|carte bancaire|carte de crédit|abonnement|essai gratuit)\\b|"
        + "\\b(?:be|être|sera|seront|serez) (?:\\w+ment |\\w+ly )?(?:deleted|removed|erased|sent|submitted|published|posted|shared|transferred|purchased|installed|uninstalled|overwritten|replaced|discarded|lost|undone|reversed|signed out|logged out|"
        + "(?:supprimé|effacé|envoyé|publié|partagé|remplacé|perdu|annulé|installé|désinstallé|déconnecté|écrasé|transféré)e?s?)\\b", options: .caseInsensitive)

    private static func hit(_ re: NSRegularExpression, _ s: String) -> NSRange? { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.range }
    /// A label can carry a tooltip or identifier (" / ") or be a menu path (" > "); each part counts on its own.
    private static func parts(_ label: String) -> [String] {
        label.precomposedStringWithCanonicalMapping.components(separatedBy: " / ").flatMap { $0.components(separatedBy: " > ") }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    static func isRisky(_ label: String) -> Bool { hit(risky, label.precomposedStringWithCanonicalMapping) != nil || parts(label).contains { hit(leading, $0) != nil } }
    /// "OK", "Continue": says nothing by itself, so what the dialog around it says decides.
    static func isGoAhead(_ label: String) -> Bool { parts(label).contains { hit(goAhead, $0) != nil } }
    /// The passage of a dialog that a person should see before going ahead, or nil when nothing in it stands out.
    static func concern(_ text: String) -> String? {
        let s = text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: "in order (to|that|for)\\b", with: "so $1", options: [.regularExpression, .caseInsensitive])
        guard let r = [risky, money].compactMap({ hit($0, s) }).min(by: { $0.location < $1.location }).flatMap({ Range($0, in: s) }) else { return nil }
        var from = s.index(r.lowerBound, offsetBy: -70, limitedBy: s.startIndex) ?? s.startIndex, to = s.index(r.upperBound, offsetBy: 90, limitedBy: s.endIndex) ?? s.endIndex
        if from > s.startIndex, let sp = s[from..<r.lowerBound].firstIndex(of: " ") { from = s.index(after: sp) }
        if to < s.endIndex, let sp = s[r.upperBound..<to].lastIndex(of: " ") { to = sp }
        return (from > s.startIndex ? "…" : "") + s[from..<to] + (to < s.endIndex ? "…" : "")
    }
    /// Return, in any spelling: a line break in typed text can press the button of a form.
    static func hasLineBreak(_ s: String) -> Bool { s.unicodeScalars.contains { CharacterSet.newlines.contains($0) || $0.value == 3 } }
    /// Browsers with tabs. Web apps made from them have none.
    static func isBrowser(_ bundle: String) -> Bool {
        let b = bundle.lowercased()
        return (isChromium(b) || ["com.apple.safari", "org.mozilla.firefox", "org.mozilla.nightly", "com.openai.atlas"].contains(where: b.hasPrefix)) && !b.contains(".webapp.") && !b.contains(".app.")
    }
    /// Browsers, and web apps made from them: what they show is a page.
    static func showsPages(_ bundle: String) -> Bool { isChromium(bundle) || ["com.apple.safari", "org.mozilla.", "com.openai.atlas"].contains(where: bundle.lowercased().hasPrefix) }
    /// claude.ai and everything under it. claude.ai.example.com is somebody else.
    static func isClaude(_ u: URL?) -> Bool {
        guard var u else { return false }
        if u.scheme?.lowercased() == "blob" { guard let inner = URL(string: String(u.absoluteString.dropFirst(5))) else { return false }; u = inner }
        var h = (u.host ?? "").lowercased(); while h.hasSuffix(".") { h.removeLast() }
        return h == "claude.ai" || h.hasSuffix(".claude.ai")
    }
    /// The browser's own shortcuts, for tabs, going back and reloading. On claude.ai no other key is pressed.
    static func isBrowserKey(_ code: CGKeyCode, _ flags: CGEventFlags) -> Bool { browserKeys.contains { $0.0 == code && $0.1.rawValue == flags.rawValue } }
    private static let browserKeys = ["cmd+t", "cmd+shift+t", "cmd+w", "cmd+n", "cmd+l", "cmd+r", "cmd+shift+r", "cmd++", "cmd+-", "cmd+[", "cmd+]", "cmd+shift+[", "cmd+shift+]", "cmd+opt+left", "cmd+opt+right", "ctrl+tab", "ctrl+shift+tab", "cmd+q"].compactMap(Input.parse)
    static func isBrowserMenu(_ path: String) -> Bool {
        let top = path.split(separator: ">").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        return ["file", "view", "history", "tab", "window", "fichier", "présentation", "affichage", "historique", "onglet", "fenêtre"].contains(top)
    }
    static func isChromium(_ bundle: String) -> Bool {
        ["com.google.chrome", "com.brave.browser", "com.microsoft.edgemac", "com.vivaldi", "com.operasoftware", "company.thebrowser"].contains(where: bundle.lowercased().hasPrefix)
    }
    /// A button that sends what is written in its window.
    static func sends(_ label: String) -> Bool { label.range(of: "\\b(send|reply|post|publish|submit|envoyer|répondre|publier|soumettre)\\b", options: [.regularExpression, .caseInsensitive]) != nil }
    /// The real mouse reaches whatever lies under it, so both ends of a drag need an app with full access.
    static func drags(_ t: Tier) -> Bool { t == .full }
    /// Whether the person asks for a screenshot to be saved. Only their own words are ever asked about. "What's in this screenshot?" is not one.
    static func wantsShot(_ said: String) -> Bool {
        Instant.fold(said).split(whereSeparator: { ".!?;\n…".contains($0) }).contains { part in
            let s = String(part)
            return hit(noShot, s) == nil && (hit(shotWords, s) != nil || hit(shotKeys, s) != nil)
        }
    }
    /// How many files that comes to: one for each time they ask, more when they speak of more.
    static func shots(_ said: [String]) -> Int { let of = said.filter(wantsShot); return of.contains { let s = Instant.fold($0); return hit(many, theKeys.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")) != nil } ? 20 : of.count }
    private static let many = try! NSRegularExpression(pattern: "\\b(?:both|each|every|all|several|two|three|four|five|six|[2-9]|screen ?shots|pictures|photos|images|(?:screen )?captures|les deux|chaque|tous|toutes|plusieurs|deux|trois|quatre|cinq)\\b", options: .caseInsensitive)
    private static let noShot = try! NSRegularExpression(pattern: "\\b(?:don't|do not|never|no more|without)\\b|\\bn(?:e |')(?:\\w+ ){0,3}(?:pas|plus|jamais)\\b|\\b(?:prends|fais|capture) (?:pas|plus)\\b|\\bfais (?:moi )?voir\\b|^(?:how|why|when|comment|pourquoi|quand)\\b|^(?:what|which|does|did|is|are|there|que|qu'|quel|quelle|c'est|est ce|il y a)\\b(?=.*(?:shift|maj|⇧))", options: .caseInsensitive)
    /// ⌘⇧4 as people say or write it, and asked for: "press command shift 4 and select the picture".
    private static let keys = { let c = "(?:\\b(?:command|commande|cmd)\\b|⌘)", s = "(?:\\b(?:shift|maj|majuscule)\\b|⇧)", and = " ?(?:\\+|\\bplus\\b|\\bet\\b|\\band\\b)? ?"; return "(?:\(c)\(and)\(s)|\(s)\(and)\(c))\(and)(?:4|four|quatre)\\b" }()
    private static let theKeys = try! NSRegularExpression(pattern: keys, options: .caseInsensitive)
    private static let shotKeys = try! NSRegularExpression(pattern:
        "(?:^|\\b(?:press|hit|use|do|try|push|type|take|grab|select|capture|with|using|appuie|appuies|appuyer|appuyez|utilise|utiliser|utilisez|fais|faire|faites|tape|taper|tapez|prends|prendre|prenez|selectionne|selectionner|selectionnez|avec|essaie|essaye|lance|please|perch) (?:[^ ]+ ){0,6}?)\(keys)", options: .caseInsensitive)
    private static let shotWords: NSRegularExpression = {
        let noun = "(?:screen ?shots?|screen ?(?:captures?|grabs?)|snapshots?|captures?|copies? d'ecran)\\b"
        return try! NSRegularExpression(pattern:
            "\\b(?:take|grab|snap|prends?|prendre|prenez|fais|faire|faites)\\b(?: [^ ]+){0,6}? \(noun)|"
            + "\\b(?:make|get|do|want|need|give me|save|enregistrer?|enregistrez|sauvegarder?|sauvegardez|veux|voudrais)(?: me)? (?:an?|another|one|une?)(?: \\w+){0,2}? \(noun)|\\b(?:another|one more|encore une|une autre) \(noun)|"
            + "\\b(?:take|save|prends?|prendre|prenez|enregistrer?|sauvegarder?) (?:(?:an?|une|the|la|this|cette) |l')?(?:picture|photo|image) (?:of|de|du|des)\\b|"
            + "\\b(?:get|make|give|want|need|have|like|veux|voudrais|donne|fais)(?:[ -](?:me|moi))? (?:an?|another|une?|une autre) (?:\\w+ ){0,2}?(?:picture|photo|image|png) (?:of|de|du|des|d')|"
            + "\\b(?:save|enregistrer?|enregistrez|sauvegarder?|sauvegardez)(?: [^ ]+){0,6}? (?:pictures?|photos?|images?|png)\\b|\\b(?:get|make|give|take|want|need|prends?|fais)(?:[ -](?:me|moi))? (?:[^ ]+ ){0,3}?(?:pictures|photos|images) (?:of|de|du|des)\\b|\\b(?:prends?|prendre|prenez)(?: [^ ]+){1,6}? en photo\\b|"
            + "(?:^|\\b(?:please|now|and|then|just|you|to|et|puis|peux tu|tu peux|s'il te plait|perch) )(?:screen ?shot|capturer?|capturez|snap) (?:l'|(?:the|this|that|only|just|my|part|an?|it|of|top|bottom|left|right|le|la|les|ce|cet|cette|juste|seulement|ca|une?|en haut|en bas)\\b)", options: .caseInsensitive)
    }()
    static func isRecipient(_ label: String) -> Bool { label.range(of: "^\\s*(to|recipients?|à|destinataires?)\\s*:?\\s*$", options: [.regularExpression, .caseInsensitive]) != nil }
    static func isMessaging(_ bundle: String) -> Bool { messaging.contains(where: bundle.lowercased().hasPrefix) }
}
