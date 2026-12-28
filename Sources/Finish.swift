import AppKit

/// What was seen around a call of act, for deciding whether its task may end without another turn of Claude. Collected in live mode only.
struct Trace {
    var start: Snapshot?            // before the first step in this app; nil when the app was opened on the way
    var before: Snapshot?           // just before the last step that does something
    var after = Snapshot()
    var kind = ""                   // that step
    var asked = false, claude = false, settled = true
    var note: String?               // a remark of the engine that leaves something open
    var opened = false              // open: the app was not in front before, and is now
    var strayed = false             // another app came to the front, such as a system question
}

/// Live mode: ends a task when Claude said beforehand that these are the last steps, and they visibly worked. In any doubt Claude takes its turn.
enum Finish {
    /// Steps that do nothing by themselves.
    static let idle: Set<String> = ["wait", "focus"]
    /// Why Claude has to look for itself, or nil when nothing speaks against ending here.
    static func doubt(_ t: Trace) -> String? {
        if t.asked { return "a step needed the user's approval" }
        if t.claude { return "it was about Claude" }
        if let n = t.note { return "a step left something open: \(n)" }
        if t.strayed { return "another app came to the front" }
        if !t.settled { return "the app was still changing" }
        if t.after.truncated || t.after.nodes.count < 4 { return "the window could not be read well enough" }
        let old = Set(t.start?.dialogs ?? [])
        if t.after.dialogs.contains(where: { !old.contains($0) }) { return "a dialog, menu or alert opened" }
        let had = count(t.start, digits: true), news = t.after.nodes.filter { had[body($0, digits: true)] == nil }
        if news.contains(where: { ["AXProgressIndicator", "AXBusyIndicator"].contains($0.role) || hit(waiting, $0.line) }) { return "the app was still at work" }
        if news.contains(where: { hit(trouble, $0.line) }) || (t.start?.title != t.after.title && hit(trouble, t.after.title)) { return "there is text that may be an error" }
        switch t.kind {
        case "open": return t.opened ? nil : "the app was already in front"
        case "click", "double_click", "set", "type", "key", "menu", "scroll": break
        default: return "the last step shows nothing by itself"
        }
        guard let b = t.before else { return "nothing was read just before the last step" }
        // Numbers that count by themselves, such as a clock, are no sign that a step worked.
        let n = changes(b, t.after, digits: ["set", "type", "scroll"].contains(t.kind))
        return n >= (t.kind == "scroll" ? 3 : 1) ? nil : "the screen shows no change"
    }

    /// A line without its number and without where the keyboard is: a click moves that, whatever else it does.
    private static func body(_ n: Node, digits: Bool) -> String {
        var s = String(n.line.drop { $0 != " " })
        if s.hasSuffix(" focused") { s.removeLast(8) }; s = s.replacingOccurrences(of: "\" focused", with: "\"")
        return digits ? s : s.replacingOccurrences(of: "\\d+", with: "#", options: .regularExpression)
    }
    private static func count(_ s: Snapshot?, digits: Bool) -> [String: Int] { (s?.nodes ?? []).reduce(into: [:]) { $0[body($1, digits: digits), default: 0] += 1 } }
    /// Lines that came or went. By what they say, because pages make their elements anew without changing anything.
    static func changes(_ a: Snapshot, _ b: Snapshot, digits: Bool) -> Int {
        let x = count(a, digits: digits), y = count(b, digits: digits)
        func plain(_ s: String) -> String { digits ? s : s.replacingOccurrences(of: "\\d+", with: "#", options: .regularExpression) }
        return Set(x.keys).union(y.keys).reduce(plain(a.title) == plain(b.title) ? 0 : 1) { $0 + abs((x[$1] ?? 0) - (y[$1] ?? 0)) }
    }

    private static func re(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: .caseInsensitive) }
    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool {
        let s = s.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "’", with: "'"); return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    private static let trouble = re("\\b(?:errors?|fail(?:ed|ure|s)?|can(?:no|')t|couldn't|could not|unable|won't|didn't|did not|invalid|incorrect|wrong|not (?:found|allowed|available|valid|supported|possible|saved|sent)|no (?:results?|matches|connection|internet)|denied|refused|required|try again|offline|expired|unavailable|problem|warning|oops|unsaved|"
        + "erreurs?|échec|échoué|impossible|introuvable|invalides?|incorrecte?s?|refusée?s?|obligatoires?|requise?s?|réessaye[rz]|hors ligne|expirée?s?|indisponibles?|problème|attention|avertissement|aucun résultat|n'a pas pu|n'est pas|ne peut pas|"
        + "fehler|fehlgeschlagen|ungültig|nicht (?:gefunden|möglich|verfügbar)|errore|errori|no se (?:pudo|puede)|inválido|non (?:riuscito|valido|trovato))\\b")
    private static let waiting = re("\\b(?:loading|please wait|one moment|saving|sending|processing|connecting|uploading|downloading|searching|chargement|veuillez patienter|patientez|un instant|enregistrement en cours|envoi en cours|en cours|connexion en cours|recherche en cours|wird geladen|bitte warten|cargando|caricamento)\\b")

    // MARK: what is asked

    /// Would the person be left without an answer? A request in the form of a question, such as "can you open Notes?", is not a question.
    static func wantsAnswer(_ text: String) -> Bool {
        var s = text.precomposedStringWithCanonicalMapping.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        if hit(telling, s) || Sight.asks(text) { return true }
        let polite = s.range(of: "^(?:(?:hey |ok |please |perch,? |s'il te plaît,? |s'il vous plaît,? )*)(?:(?:can|could|would|will) you|est-ce que tu (?:peux|pourrais)|est-ce que vous (?:pouvez|pourriez)|peux-tu|pourrais-tu|tu peux|tu pourrais|pouvez-vous|pourriez-vous|vous pouvez)\\b", options: .regularExpression)
        if let polite { s = String(s[polite.upperBound...]) }
        while let l = s.last, l == "?" || l == " " || l == "\u{A0}" || l == "\u{202F}", polite != nil { s.removeLast() }
        return s.contains("?") || hit(asking, s)
    }
    private static let telling = re("\\b(?:tell (?:me|us)|let me know|explain|describe|summari[sz]e|summary|translate|compare|check|verify|make sure|find out|look (?:at|into)|see (?:if|what|whether)|read (?:me|it|this|that|out)|show me (?:what|how|why)|count|how (?:many|much)|what(?:'s| is| are| does| do)|which|why|"
        + "dis-moi|dites-moi|dis moi|explique|expliquer|décris|décrire|résume|résumer|résumé|traduis|traduire|compare|comparer|vérifie|vérifier|assure-toi|regarde|regarder|lis|lire|combien|pourquoi|qu'est-ce|c'est quoi|quel(?:le)?s?)\\b")
    private static let asking = re("^(?:(?:and|so|but|et|mais|alors) )?(?:what|who|whom|whose|when|where|how|is|are|was|were|do|does|did|has|have|should|qui|que|quoi|quand|où|comment|est-ce|y a-t-il|as-tu|avez-vous)\\b")

    // MARK: what is shown

    /// Claude wrote `done` before it could know the outcome. It is shown only when it names no more than what was done; else the steps are.
    static func said(_ done: String?, _ steps: [[String: Any]]) -> String {
        let d = (done ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let numbers = { (s: String) in Set(s.split { !$0.isNumber }.map(String.init)) }, known = numbers(steps.map { String(decoding: json($0), as: UTF8.self) }.joined(separator: " "))
        let modest = !d.isEmpty && d.count <= 90 && !d.contains(where: \.isNewline) && !d.unicodeScalars.contains(where: ClaudeWindow.hidden) && !d.contains("?") && !hit(claims, d) && !hit(trouble, d) && !Policy.isRisky(d) && numbers(d).isSubset(of: known)
        return modest ? d : plain(steps)
    }
    private static let claims = re("\\b(?:sent|deleted|removed|erased|saved|paid|bought|purchased|ordered|booked|reserved|submitted|published|posted|shared|uploaded|downloaded|installed|updated|confirmed|completed?|fixed|solved|resolved|success|successful|successfully|works|working|now|all|every|everything|verified|checked|found|cancell?ed|signed|logged|ready|"
        + "(?:envoyé|supprimé|effacé|enregistré|sauvegardé|payé|acheté|commandé|réservé|publié|partagé|téléchargé|installé|confirmé|corrigé|résolu|vérifié|trouvé|annulé|connecté|déconnecté)e?s?|soumise?s?|mise? à jour|réussie?s?|succès|tout|tous|toutes?|maintenant|prête?s?|fonctionne|"
        + "gesendet|gelöscht|gespeichert|bezahlt|gebucht|erfolgreich|alles|enviado|eliminado|guardado|pagado|reservado|todo|inviato|eliminato|salvato|pagato|prenotato|tutto)\\b")
    static func plain(_ steps: [[String: Any]]) -> String {
        func name(_ s: [String: Any], _ k: String) -> String? { (s[k] as? String).flatMap { $0.isEmpty ? nil : String(Reader.clean($0, 40).prefix(41)) } }
        let did = steps.compactMap { s -> String? in
            let at = name(s, "text").map { " “\($0)”" } ?? ""
            switch s["do"] as? String {
            case "click", "double_click", "right_click", "click_at": return "clicked" + (at.isEmpty ? " an item" : at)
            case "set": return "filled in" + (at.isEmpty ? " a field" : at)
            case "type": return "typed"
            case "key": return "pressed " + (name(s, "keys") ?? "a key")
            case "menu": return "chose " + (name(s, "path").map { "“\($0)”" } ?? "a menu command")
            case "scroll": return "scrolled"
            case "open": return "opened " + (name(s, "app") ?? "an app")
            default: return nil
            }
        }
        let some = did.count > 3 ? did.prefix(2) + ["\(did.count - 2) more steps"] : did[...]
        return "Done: " + some.joined(separator: ", ")
    }

    // MARK: the hook

    /// Claude Code asks Perch after every round of calls, over the connection it already has. The answer can end the turn and nothing else.
    static let tool = "finish"
    static var settings: String {
        String(decoding: json(["hooks": ["PostToolBatch": [["hooks": [["type": "mcp_tool", "server": "perch", "tool": tool, "timeout": 2,
                                                                       "input": ["id": "${tool_calls.0.tool_use_id}", "other": "${tool_calls.1.tool_use_id}"]]]]]]]), as: UTF8.self)
    }
}
