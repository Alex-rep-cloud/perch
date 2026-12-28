import Foundation

/// What Perch asks before, when it acts on a request in its own panel: paying, secrets and signing in, connecting and allowing, publishing and sending, downloading and installing, deleting.
/// The person chose these; everything else just happens. Words only ever add a question. Other Claudes keep the stricter list in Policy.
extension Policy {
    private static func re(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: .caseInsensitive) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// One spelling: no signs that cannot be seen, plain spaces and apostrophes.
    static func plainly(_ s: String) -> String {
        String(String.UnicodeScalarView(s.precomposedStringWithCanonicalMapping.unicodeScalars.filter { $0.properties.generalCategory != .format }))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "’", with: "'")
    }

    /// These say it wherever they stand.
    private static let anywhere = "(?:"
        // paying
        + "pay|buy|purchase|checkout|check out|subscribe|unsubscribe|donate|(?:place|confirm|complete|submit|cancel|review) (?:an? |the |my |your )?order|place (?:an? |the |my |your )?bid|pre-?order|upgrade|renew|top up|add funds|redeem|(?:free )?trial|payment|transfer|"
        + "payer|acheter|commander|(?:passer|valider|finaliser|confirmer|annuler) (?:la |ma |votre |une )?commande|s'abonner|abonnez-vous|se désabonner|faire un don|enchérir|louer|renouveler|recharger mon|paiement|virement|transférer|réserver|réservez|"
        // secrets, signing in, accounts, permissions
        + "password|passcode|passkey|(?:api|secret|access|private|recovery|security) (?:key|token|code)|verification code|"
        + "sign[ -]?(?:in|out|up)|log[ -]?(?:in|out|off)|create (?:an? |my |your )?account|(?:continue|continuer|se connecter) (?:with|avec) (?:google|apple|facebook|microsoft|github|sso)|allow|authori[sz]e|approve|accept|agree|grant|trust|(?:link|connect|disconnect|unlink|add) (?:an? |the |my |your |this )?(?:\\w+ )?(?:accounts?|devices?|apps?)|"
        + "mot de passe|code (?:de vérification|secret|d'accès)|clé (?:api|secrète|d'accès)|se connecter|connectez-vous|se déconnecter|déconnexion|s'identifier|identifiez-vous|s'inscrire|inscrivez-vous|créer un compte|autoriser|accepter|approuver|faire confiance|jumeler|associer|"
        // publishing and sending
        + "send|submit|publish|share|tweet|repost|upload|attach|(?:choose|select|browse|add) (?:a |the )?files?|go live|(?:start|begin) (?:streaming|broadcast)|invite|rsvp|make (?:it )?public|notify|airdrop|reply all|(?:add|post|leave) (?:a )?comment|add (?:people|guests|collaborators|participants|members|attendees)|"
        + "envoyer|soumettre|publier|partager|téléverser|mettre en ligne|joindre un|joindre des|pièces? jointes?|(?:choisir|sélectionner|ajouter) (?:un |le |des |les )?fichiers?|diffuser|inviter|rendre public|notifier|prévenir|répondre à tous|commenter|ajouter (?:un commentaire|des (?:personnes|invités|participants|membres))|"
        // downloading and installing
        + "download|install|uninstall|reinstall|update (?:now|all|software|and restart)|software update|save (?:image|picture|link|linked file|video|audio|target)(?: as| to\\b)?|"
        + "télécharger|installer|désinstaller|réinstaller|tout mettre à jour|mettre à jour maintenant|enregistrer (?:l'image|la cible|la vidéo|le lien|le fichier lié)|"
        // deleting
        + "delete|remove|erase|trash|(?:to|the|empty|recycle) bin|discard|don'?t save|do not save|without saving|replace|overwrite|reset|wipe|purge|revert (?:to|changes)|force[ -]quit|"
        + "supprimer|effacer|corbeille|vider|retirer|remplacer|écraser|réinitialiser|purger|ne pas enregistrer|sans enregistrer|forcer à quitter|(?:abandonner|ignorer|annuler) (?:les |mes |vos )?modifications|revenir à la version)"
    /// Calls and meetings, wherever they stand, and at the start of a label. Joining lines or cells is not one.
    private static let calls = "(?:(?:re)?join (?:(?:the|this|a|an|my|your|our) )?(?:(?:video|audio|voice|team|group|zoom|online) )?(?:call|meeting|huddle|webinar|conference)|(?:start|begin|make|place|answer|take|return|instant) (?:(?:the|this|a|an|my) )?(?:(?:video|audio|voice|phone|group|instant|new) )*(?:call|meeting|huddle)|(?:video|audio|voice|phone|facetime|group) call|"
        + "(?:rejoindre|participer à) (?:la |l'|cette |cet |une |un )?(?:réunion|appel|visio\\w*|conférence|webinaire)|(?:passer|démarrer|lancer|commencer|prendre|répondre à) (?:un |l'|une |la )?(?:nouvel |nouvelle )?(?:appel|réunion|visio\\w*)|appel (?:vidéo|audio|vocal))(?! (?:notes?|history|logs?|settings|quality|duration|recordings?|summary|agenda|terminé|ended))"
    private static let called = re("\\b\(calls)\\b|^(?:call(?! (?:to action|history|logs?|lists?|stack|sheets?|numbers?|types?|settings|duration|quality|notes?|out|it|off|cent(?:er|re))\\b)|(?:re)?join(?= (?:now|anyway|as|with|without|from|by|via|again)\\b|[ .!…]*$)|dial|redial|facetime(?= )|appeler(?! (?:une )?fonction)|appel(?=[ .!…]*$)|rappeler(?! (?:plus|ce|cette|de|dans|le|la|les|à)\\b)|décrocher|(?:rejoindre|participer)(?= (?:maintenant|quand même|avec|sans|en tant)\\b|[ .!…]*$))(?![\\w-])")
    private static let shapes = re("\\b(?:paths?|objects?|arrange|modify|shapes?|lines?|cells?|table|layout|edit|format|tracés?|objets?|disposition|édition|formes?|tableau) > ")
    private static let sure = re("\\b\(anywhere)\\b")
    /// These are an action only where a label, or a part of it, begins: "Post", not "Next post"; "Order now", not "Sort order".
    private static let first = re("^(?:(?:please|and|to|&|click to|tap to) )?(?:"
        + "post(?! (?:titles?|types?|office|status|dates?|settings|previews?|options|formats?|its?\\b(?! now))\\b)|order(?! (?:by|numbers?|history|details|list|of|status)\\b)|bid|tip|rent|comment|connect(?! (?:the|shapes?|points?|lines?|dots?|objects?)\\b)|disconnect|pair(?: |$)|register|empty|clear|transf[eé]r|connexion|connecter|déconnecter|book(?: (?:now|it|this|here|online|again|with|for|an?|my|your|the|tickets?|tables?|rooms?|flights?|hotels?|appointments?|seats?|stay|trip)\\b.*)?$|reserve(?: .*)?$"
        + ")(?![\\w-])|\\b(?:and|et|&) (?:post|order|pay)\\b|^[$€£]\\s?\\d[\\d.,]*$|^\\d[\\d.,]*\\s?[$€£]$")
    /// Said of something else. Only these very words are left out of account, never what stands around them.
    private static let harmlessWords = re("\\b(?:"
        + "send (?:to )?(?:the )?back(?:wards?)?|send behind|envoyer (?:à|vers|en) (?:l')?arrière(?:-plan)?|envoyer derrière|find (?:and|&) replace|rechercher et remplacer|undo (?:send|delete|remove|erase|replace|clear)|redo (?:delete|remove|erase|replace|clear)|(?:don't|do not) (?:send|share|delete|remove)|ne pas (?:envoyer|partager|supprimer)|"
        + "(?:remove|clear|reset|delete|supprimer|effacer|réinitialiser|retirer) (?:all |the |le |la |les |tous les |toutes les )?(?:filters?|formatting|search(?: field| text)?|selection|highlight(?:s|ing)?|zoom|view|filtres?|mise en forme|recherche|sélection|surlignage|vue)|(?:market )?share price"
        + ")(?![\\w-])")
    static func kept(_ label: String) -> Bool {
        plainly(label).components(separatedBy: " / ").flatMap { $0.components(separatedBy: " > ") }.contains { p in
            let s = harmlessWords.stringByReplacingMatches(in: p, range: NSRange(p.startIndex..., in: p), withTemplate: "·").trimmingCharacters(in: .whitespaces)
            return has(sure, s) || has(first, s) || (has(called, s) && !has(shapes, plainly(label)))
        }
    }

    // MARK: "OK", "Continue": what is around them decides

    private static let more = re("^(?:(?:quit|leave|exit|restart|save|update|open|choose|select|move|create|add|import|keep|enable|turn on|finish|get started|quitter|enregistrer|mettre à jour|ouvrir|choisir|déplacer|créer|ajouter|importer|activer)(?: .*)?|close anyway|fermer quand même)[ .!…>→]*$")
    private static let confirms = re("^(?:confirm|valider|confirmer|je confirme|i confirm)\\b"), files = re("^(?:open|choose|select|save|ouvrir|choisir|sélectionner|enregistrer)[ .!…]*$"), saving = re("^(?:save|enregistrer)\\b"), noes = re("^(?:no|non)\\b")
    private static func leads(_ r: NSRegularExpression, _ label: String) -> Bool { plainly(label).components(separatedBy: " / ").contains { has(r, $0) } }
    static func isGeneric(_ l: String) -> Bool { isGoAhead(l) || leads(more, l) || leads(confirms, l) || leads(noes, l) }
    static func confirms(_ l: String) -> Bool { leads(confirms, l) }
    /// In a browser's own box: hands the page a file, or saves one from it.
    static func picksFile(_ l: String) -> Bool { leads(files, l) }

    private static let stakes = re("\\b\(anywhere)\\b|\\b\(calls)\\b|\\b(?:want|like) to (?:call|join)\\b|\\b(?:voulez-vous|souhaitez-vous) (?:appeler|rejoindre)\\b|"
        + "\\b(?:download|install|upload|notif|delet|remov|eras|overwrit|publish|subscri|purchas|supprim|install|télécharg|envoy|publi|partag|remplac|effac)(?:ed|ing|es|ied|ying|ée?s?|ion|ions|er[ao]?n?t?|era|eront)\\b|\\b(?:your|the|this|this|place|cancel|complete) order\\b|\\b(?:votre|la) commande\\b|\\bpost(?:ed|ing)?\\b|\\bcomments?\\b")
    private static let losing = re("\\bunsaved\\b|\\b(?:not|never|n't) (?:be |been )?saved\\b|\\b(?:lose|lost|losing)\\b|\\bsave (?:the |your |these |any )?changes\\b|\\bwant to save\\b|\\bnon enregistré|\\bpas (?:été |être )?(?:enregistré|sauvegardé)|\\bperd(?:re|u|ue|us|ues|rez)\\b|\\benregistrer (?:les |vos |ces )?modifications")
    private static let guests = re("\\b(?:guests?|attendees?|invitees?|invitations?|invités?|participants?)\\b|\\b(?:notify|notified|notifier|prévenir)\\b")
    /// The passage around a generic button that a person should see first, or nil.
    static func stake(_ text: String, for label: String) -> String? {
        let s = plainly(text)
        if leads(noes, label) { return passage(s, [losing]) }
        // A save panel lists files, whose names say nothing about what happens.
        if leads(saving, label) { return passage(s, [guests, re("\\b(?:replace|overwrite|remplacer|écraser|already exists|existe déjà)\\b")]) }
        return passage(s, [stakes, money, losing, guests])
    }
    static func passage(_ s: String, _ by: [NSRegularExpression]) -> String? {
        guard let r = by.compactMap({ $0.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.range }).min(by: { $0.location < $1.location }).flatMap({ Range($0, in: s) }) else { return nil }
        var from = s.index(r.lowerBound, offsetBy: -70, limitedBy: s.startIndex) ?? s.startIndex, to = s.index(r.upperBound, offsetBy: 90, limitedBy: s.endIndex) ?? s.endIndex
        if from > s.startIndex, let sp = s[from..<r.lowerBound].firstIndex(of: " ") { from = s.index(after: sp) }
        if to < s.endIndex, let sp = s[r.upperBound..<to].lastIndex(of: " ") { to = sp }
        return (from > s.startIndex ? "…" : "") + s[from..<to] + (to < s.endIndex ? "…" : "")
    }

    // MARK: pages, fields and places

    private static let grave = re("check-?out|payment|paiement|billing|\\bpay\\b|\\b(?:sign|log)[-_ ]?in\\b|oauth|authori[sz]e|consent|connexion|identification|passer-commande|delete-account|unsubscribe|two-?factor|\\b2fa\\b")
    /// A page for paying or signing in, by its address without the query, or by its title.
    static func isGrave(_ url: URL?, _ title: String) -> Bool { has(grave, plainly(title)) || (url.map { has(grave, "\($0.host ?? "") \($0.path)") } ?? false) }
    private static let message = re("\\b(?:messages?|comments?|reply|replies|chat|tweet|what's happening|what's on your mind|ask|email|e-mail|subject|prompt|commentaires?|répondre|réponse|courriel|objet|demandez|écrivez|discussion)\\b")
    static func takesMessage(_ field: String) -> Bool { has(message, plainly(field)) }
    static func replies(_ l: String) -> Bool { leads(re("^(?:reply|répondre)\\b"), l) }
    private static let drop = re("\\b(?:drop|drag) (?:\\w+ ){0,4}(?:files?|images?|photos?|here)\\b|\\bdropzone\\b|\\buploads?\\b|\\battachments?\\b|\\b(?:glissez|déposez|glisser|déposer)\\b|\\bpièces? jointes?\\b"), shared = re("\\b(?:shared|partagée?s?|public|airdrop|guests?|attendees?|invités?)\\b"), trash = re("^(?:trash|bin|recycle bin|deleted items|corbeille|poubelle)$"), programs = re("^applications$")
    /// Why something let go on a place with this name has to be asked about.
    static func landing(_ name: String) -> String? {
        let all = plainly(name).components(separatedBy: " / "), s = all.joined(separator: " / ")
        if all.contains(where: { has(trash, $0) }) { return "That deletes it." }
        if has(drop, s) { return "That may upload it." }
        if has(shared, s) { return "Others may see it there." }
        if all.contains(where: { has(programs, $0) }) { return "That may install it." }
        return kept(name) ? "It may do what it says there." : nil
    }
    static func hasGuests(_ s: String) -> Bool { has(guests, plainly(s)) }
    /// In a store "Get" and "Update" download and install.
    static func isStore(_ bundle: String) -> Bool { bundle.lowercased() == "com.apple.appstore" }
    static func fetches(_ l: String) -> Bool { leads(re("^(?:get|update|open in|obtenir|mettre à jour)\\b"), l) }
}
