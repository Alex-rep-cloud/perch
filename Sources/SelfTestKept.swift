import AppKit

/// What asks and what does not, when Perch works on something the person asked for.
extension SelfTest {
    static func kept(_ fx: Fixture) {
        func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
        // MARK: labels
        let yes: [(String, [String])] = [
            ("paying", ["Pay", "Pay now", "Buy", "Buy $4.99", "Purchase", "Checkout", "Proceed to checkout", "Place order", "Order now", "Order", "Confirm order", "Cancel order", "Subscribe", "Start free trial", "Upgrade to Pro", "Donate", "Place bid", "Book now", "Reserve a table", "Transfer", "$4.99", "9,99 €", "Payer", "Acheter", "Commander", "Passer la commande", "Valider ma commande", "S’abonner", "Réserver", "Faire un don", "Renouveler", "Effectuer un virement", "Procéder au paiement"]),
            ("signing in and connecting", ["Sign in", "Log in", "Login", "Sign up", "Sign out", "Log out", "Create account", "Continue with Google", "Allow", "Always allow", "Authorize", "Approve", "Accept", "I agree", "Grant access", "Trust This Computer", "Connect", "Connect account", "Link a device", "Disconnect", "Change password", "Copy API key", "Se connecter", "Se déconnecter", "S'identifier", "S’inscrire", "Créer un compte", "Continuer avec Apple", "Autoriser", "Accepter", "Connecter", "Jumeler", "Connexion", "Mot de passe oublié"]),
            ("publishing and sending", ["Send", "Send Message", "Send invitations", "Submit", "Publish", "Post", "Post now", "Share", "File > Share", "Share…", "Tweet", "Upload", "Upload files", "Choose File", "Attach", "Invite people", "Go live", "Comment", "Add a comment", "Reply all", "Make public", "Notify guests", "Send and archive", "Save and send", "Add guests", "Envoyer", "Envoyer à tous", "Soumettre", "Publier", "Partager", "Téléverser", "Choisir un fichier", "Joindre un fichier", "Inviter", "Commenter", "Ajouter un commentaire", "Répondre à tous", "Mettre en ligne", "Rendre public"]),
            ("downloading and installing", ["Download", "Download PDF", "Install", "Install Now", "Uninstall", "Update Now", "Update All", "Save Image As…", "Save image to “Downloads”", "Télécharger", "Télécharger le PDF", "Installer", "Désinstaller", "Tout mettre à jour", "Enregistrer l’image sous…"]),
            ("deleting", ["Delete", "Delete Row", "Edit > Delete", "Remove", "Erase", "Move to Trash", "Move to Bin", "Empty Trash", "Discard", "Discard changes", "Don’t Save", "Don't save", "Replace", "Overwrite", "Reset", "Clear", "Clear canvas", "Clear History…", "Revert to Saved", "Close without saving", "Force Quit", "Supprimer", "Effacer", "Effacer tout", "Placer dans la corbeille", "Vider la corbeille", "Ne pas enregistrer", "Remplacer", "Retirer", "Réinitialiser", "Quitter sans enregistrer", "De\u{AD}lete", "Delete\u{A0}all", "Pencil / Delete drawing"]),
            ("calls and meetings", ["Call", "Call Ana", "Call +44 20 7946 0000", "Video call", "Start a video call", "Start meeting", "Answer call", "Dial", "FaceTime Ana", "Join", "Join now", "Join meeting", "Join the call", "Join with computer audio", "Rejoin", "Meeting > Join", "Appeler", "Appeler Ana", "Appel vidéo", "Passer un appel", "Démarrer la réunion", "Rappeler", "Décrocher", "Rejoindre", "Rejoindre la réunion", "Participer", "Participer à la réunion", "Lancer un appel vidéo"]),
        ]
        let no = ["Calls", "Call history", "Call to action", "Callout", "Call-out", "Recent calls", "Video call settings", "Meetings", "New meeting", "Meeting notes", "Start meeting notes", "Leave call", "Hang up", "Mute", "Join lines", "Join Paths", "Object > Path > Join", "Table > Join", "Line join", "Joined", "Join group", "Appels", "Appels récents", "Historique des appels", "Réunions", "Raccrocher", "Quitter la réunion", "Rejoindre les tracés", "Tracé > Rejoindre", "Participants", "Me le rappeler plus tard", "Rappeler plus tard", "Brush", "Pencil", "Eraser", "Draw", "Fill", "Bold", "Undo", "Redo", "Undo Delete", "Undo Send", "Save", "Save As…", "File > Save", "File > Export…", "File > Duplicate", "File > New", "Close", "Close Tab", "Cancel", "Quit", "File > Quit Safari", "OK", "Continue", "Next", "Done", "Apply", "Yes", "Move", "Move to…", "Rename", "Resize", "Copy", "Paste", "Cut", "Select All", "Play", "Pause", "Next post", "View post", "Edit post", "Post title", "Post-its", "Blog posts", "Sort order", "Order by date", "Order history", "Reading order", "Send to Back", "Send Backward", "Arrange > Send to Back", "Bring to Front", "Find and Replace…", "Clear filters", "Clear search", "Remove formatting", "Clear selection", "Reset zoom", "Shared with me", "Share price", "Downloads", "Show Downloads", "Installed", "Comments", "Payments", "Payroll", "Address Book", "Bookmarks", "Add Bookmark…", "Connect the dots", "Connect shapes", "Don't send", "Don’t delete", "Trashcan drawing", "Like", "Follow", "Add to cart", "Print…",
                  "Pinceau", "Gomme", "Dessiner", "Annuler", "Rétablir", "Enregistrer", "Enregistrer sous…", "Fermer", "Quitter", "Suivant", "Continuer", "Terminer", "Déplacer", "Renommer", "Copier", "Coller", "Mettre à l’arrière-plan", "Envoyer à l’arrière-plan", "Rechercher et remplacer", "Effacer les filtres", "Supprimer la mise en forme", "Trier par date", "Partagés avec moi", "Téléchargements", "Commentaires", "Réservations", "Signets", "Ne pas envoyer", "Ajouter au panier", "Imprimer…"]
        for (what, l) in yes { check("\(what): \(l.count) labels ask", l.allSatisfy(Policy.kept), "\(l.filter { !Policy.kept($0) })") }
        check("\(no.count) ordinary labels do not, near misses too", !no.contains(where: Policy.kept), "\(no.filter(Policy.kept))")
        let old = yes.flatMap(\.1).filter { Policy.isRisky($0) && !Policy.kept($0) }; check("nothing in those kinds that asked before is lost", old.isEmpty, "\(old)")
        // MARK: what is around a generic button
        let ask: [(String, String)] = [("OK", "Your card will be charged €49."), ("Continue", "You are about to delete 3 notes."), ("Yes", "Do you want to publish this page?"), ("Next", "Total: $12"), ("Confirm", "This will send the form to 12 people."), ("Continue", "Enter the verification code we sent you."), ("OK", "The file will be downloaded."), ("Leave", "Changes you made may not be saved."), ("Quit", "You have unsaved changes."), ("No", "Do you want to save the changes?"), ("Save", "Notify your guests about the change?"), ("Save", "“a.txt” already exists. Do you want to replace it?"),
                                       ("Oui", "Voulez-vous vraiment supprimer ce fichier ?"), ("Continuer", "Votre carte sera débitée."), ("Valider", "Le message sera envoyé à 4 personnes."), ("Non", "Voulez-vous enregistrer les modifications ?"), ("OK", "Le logiciel sera installé."), ("Suivant", "Saisissez votre mot de passe."), ("Enregistrer", "Prévenir les invités du changement ?"), ("OK", "Do you want to call +44 20 7946 0000?"), ("Oui", "Voulez-vous rejoindre la réunion ?")]
        let go: [(String, String)] = [("OK", "Your changes are ready."), ("Continue", "Choose a colour in order to go on."), ("Yes", "Make the brush larger?"), ("Quit", "Do you want to quit?"), ("No", "Will be deleted for good."), ("Save", "invoice payment.pdf  delete me.txt"), ("Confirm", "Resize the canvas to 800 by 600?"), ("Oui", "Agrandir le pinceau ?"), ("Quitter", "Voulez-vous quitter ?"), ("Valider", "Redimensionner la toile ?")]
        check("\(ask.count) dialogs that make a generic button ask", ask.allSatisfy { Policy.isGeneric($0.0) && Policy.stake($0.1, for: $0.0) != nil }, "\(ask.filter { !Policy.isGeneric($0.0) || Policy.stake($0.1, for: $0.0) == nil })")
        check("\(go.count) that do not", !go.contains { Policy.stake($0.1, for: $0.0) != nil }, "\(go.filter { Policy.stake($0.1, for: $0.0) != nil })")
        // MARK: where a drag ends
        let on = ["Trash", "Corbeille", "Bin", "Drop files here to upload", "Drag and drop an image", "Déposez vos fichiers ici", "Attachments", "Pièces jointes", "Shared folder", "Dossier partagé", "AirDrop", "Public", "Applications", "Drop here to delete", "Send", "Publish"], off = ["Canvas", "Done", "In progress", "Desktop", "Documents", "Layer 2", "Tuesday 14", "Archive", "Toile", "À faire", "Trashcan drawing"]
        check("\(on.count) places that ask", on.allSatisfy { Policy.landing($0) != nil }, "\(on.filter { Policy.landing($0) == nil })"); check("\(off.count) that do not", !off.contains { Policy.landing($0) != nil }, "\(off.filter { Policy.landing($0) != nil })")
        let u = { URL(string: $0) }
        check("pages for paying and signing in", ["https://shop.example/checkout/2", "https://example.com/login", "https://accounts.example/oauth/authorize?x=1", "https://exemple.fr/paiement"].allSatisfy { Policy.isGrave(u($0), "") } && Policy.isGrave(nil, "Sign in – Example") && !["https://paint.example/draw", "https://example.com/blog?next=checkout", "https://example.com/logistics"].contains { Policy.isGrave(u($0), "Sketch") })

        // MARK: through the engine
        let e = Engine(), c = Counter(); e.onlyPid = getpid(); var asked: [String] = [], boxes: [NSView] = []; e.approve = { asked.append($0); return false }
        let live = CommandLine.arguments.last?.hasSuffix("+") == true
        func act(_ s: [[String: Any]], panel: Bool = true) -> (String, Bool) { asked = []; e.wished("Do it", new: true); let r = panel ? e.drive(["steps": s]) : e.run("act", ["steps": s], panel: false); return (r.0.text, r.1) }
        func id(_ w: String) -> Int { Int(e.run("look", ["find": w]).0.text.split(separator: "\n").last?.split(separator: " ").first ?? "") ?? -1 }
        func button(_ t: String) -> NSView { NSButton(title: t, target: c, action: #selector(Counter.hit)) }
        func field(_ hint: String) -> NSView { let f = NSTextField(); f.placeholderString = hint; return f }
        func box(_ role: String, _ sub: String?, _ words: [String], page: Bool = false, _ views: @escaping () -> [NSView]) {
            e.focusId = nil
            main {
                boxes.forEach { $0.removeFromSuperview() }; let b = Box(role, sub, NSRect(x: 100, y: 100, width: 500, height: 300)), outer = page ? Box("AXWebArea", nil, NSRect(x: 100, y: 100, width: 500, height: 300)) : b; boxes = [outer]
                if page { b.frame.origin = .zero; outer.addSubview(b) }
                var y = 260.0; for v in words.map({ NSTextField(labelWithString: $0) }) + views() { v.frame = NSRect(x: 10, y: y, width: 480, height: 26); y -= 30; b.addSubview(v) }
                fx.w.contentView!.addSubview(outer)
            }
        }
        /// `asks` nil: it just happens. Otherwise a part of the question; answered with no, so nothing happens.
        func click(_ name: String, _ role: String, _ sub: String?, _ words: [String], _ label: String, _ asks: String?, page: Bool = false) {
            box(role, sub, words, page: page) { [button(label)] }; let n = c.n, i = id("button \(label.lowercased())"), r = act([["do": "click", "id": i]])
            check(name, asks.map { asked.count == 1 && asked[0].contains($0) && !r.1 && c.n == n } ?? (asked.isEmpty && r.1 && c.n == n + 1), "\(asked) \(r.0)")
        }
        for l in ["Pay now", "Se connecter", "Publier", "Download", "Supprimer"] { click("\(l): asks", "AXGroup", nil, [], l, l); click("\(l): asks in a page", "AXGroup", nil, [], l, l, page: true) }
        for l in ["Save", "Quit", "Brush", "Envoyer à l’arrière-plan", "OK", "Continue"] { click("\(l): just happens", "AXGroup", nil, [], l, nil); click("\(l): in a page too", "AXGroup", nil, [], l, nil, page: true) }
        click("OK in a sheet that deletes", "AXSheet", nil, ["This will permanently delete 3 notes."], "OK", "delete 3 notes")
        click("Oui in a dialog that sends", "AXGroup", "AXApplicationDialog", ["Le message sera envoyé à 4 personnes."], "Oui", "envoyé")
        click("Quit in a dialog about unsaved work", "AXSheet", nil, ["You have unsaved changes."], "Quit", "unsaved")
        click("OK in a dialog that cannot be read", "AXSheet", nil, (1...3).map { "Line \($0)" }, "OK", nil)
        click("OK in a harmless dialog", "AXSheet", nil, ["Your changes are ready."], "OK", nil)
        click("Continue in a form with a price, in no dialog", "AXGroup", nil, ["Total: €49"], "Continue", "€49", page: true)
        click("Confirm that says nothing", "AXGroup", nil, [], "Confirm", "what for", page: true)
        box("AXSheet", nil, []) { [button("OK")] + (1...700).map { NSTextField(labelWithString: "Line \($0)") } }; _ = act([["do": "click", "id": id("button ok")]]); check("a dialog too long to read asks", asked.count == 1, "\(asked)")
        box("AXGroup", nil, []) { [field("Post title")] }; let r0 = act([["do": "click", "id": id("post title")]]); check("a click into a field is only that", asked.isEmpty, "\(asked) \(r0.0)")

        // Keys. In a test no key is ever sent, so what does not ask fails later on.
        func key(_ k: String) -> Int { _ = act([["do": "key", "keys": k]]); return asked.count }
        box("AXSheet", nil, ["This will permanently delete 3 notes."]) { [button("OK")] }; e.focusId = id("button ok")
        check("Return and Space on it ask as well", key("return") == 1 && asked[0].contains("delete 3 notes") && key("space") == 1, "\(asked)")
        for (what, hint, words, extra, asks) in [("a comment", "Write a comment", [], "", true), ("a message", "Message", [], "", true), ("a form that is sent", "Name", [], "Submit", true), ("a form that signs in", "Name", [], "Se connecter", true), ("a form that pays", "Name", ["Total: €49"], "Next", true), ("a filter", "Filter rows", [], "", false), ("a size", "Width", ["Canvas"], "Apply", false)] as [(String, String, [String], String, Bool)] {
            box("AXGroup", nil, words, page: true) { [field(hint)] + (extra.isEmpty ? [] : [button(extra)]) }; e.focusId = id(hint.lowercased())
            // A plain Return would reach the window, so the harmless ones are tried as text, which a test refuses to type.
            if asks { check("Return in \(what)", key("return") == 1, "\(asked)") }
            _ = act([["do": "type", "value": "12\n"]]); check("a typed line break in \(what)", asked.isEmpty != asks, "\(asked)")
        }
        box("AXGroup", nil, [], page: true) { [field("Name"), button("Brush")] }; e.focusId = id("button brush"); check("Delete with something selected asks", key("delete") == 1 && asked[0].contains("delete what is selected") && key("cmd+delete") == 1 && key("forwarddelete") == 1, "\(asked)")
        e.focusId = id("name"); check("in a text it takes away letters", key("delete") == 0, "\(asked)")
        main { boxes.forEach { $0.removeFromSuperview() } }; composers(fx, e, c, live, { asked }) { asked = []; e.wished("Do it", new: true); let r = e.drive(["steps": $0]); return (r.0.text, r.1) }
        // Menus
        let had = main { () -> NSMenu? in
            let old = NSApp.mainMenu, bar = NSMenu()
            for (t, items) in [("Fixture", [("Quitter Fixture", "q")]), ("File", [("Save", "s"), ("Share…", ""), ("Move to Trash", "")]), ("Message", [("Send", "D")]), ("Arrange", [("Send to Back", "")])] {
                let top = NSMenuItem(title: t, action: nil, keyEquivalent: ""), m = NSMenu(title: t); for (i, k) in items { let it = NSMenuItem(title: i, action: #selector(Counter.hit), keyEquivalent: k); it.target = c; m.addItem(it) }
                top.submenu = m; bar.addItem(top)
            }
            NSApp.mainMenu = bar; return old
        }
        for (path, asks) in [("File > Share…", true), ("File > Move to Trash", true), ("Message > Send", true), ("File > Save", false), ("Arrange > Send to Back", false)] { let n = c.n, r = act([["do": "menu", "path": path]]); check("\(path): \(asks ? "asks" : "just happens")", asks ? asked.count == 1 && !r.1 && c.n == n : asked.isEmpty && r.1 && c.n == n + 1, "\(asked) \(r.0)") }
        check("its shortcut asks as well", key("cmd+shift+d") == 1 && asked[0].contains("Send"), "\(asked)")
        // MARK: other Claudes
        for (l, was) in [("Quit", true), ("Delete", true), ("Save", false)] { box("AXGroup", nil, []) { [button(l)] }; let n = c.n; _ = act([["do": "click", "id": id("button \(l.lowercased())")]], panel: false); check("another Claude, \(l): as before", was ? asked.count == 1 && c.n == n : asked.isEmpty && c.n == n + 1, "\(asked)") }
        _ = act([["do": "menu", "path": "Fixture > Quitter Fixture"]], panel: false); let q0 = asked.count; _ = act([["do": "key", "keys": "cmd+q"]], panel: false); check("another Claude, quitting: as before", asked.count == 1, "\(q0) \(asked)")
        e.granted(); asked = []; box("AXGroup", nil, []) { [button("Quit")] }; _ = e.drive(["steps": [["do": "click", "id": id("button quit")]]]); check("and in the panel when nobody asked for anything", asked.count == 1, "\(asked)")
        // MARK: live
        if live {
            box("AXGroup", nil, []) { [button("Brush"), button("Delete")] }; let early = Early(stops: { e.stops }) { e.run("act", $0, feed: $1) }, w = Writer(early), n = c.n; asked = []; e.wished("Do it", new: true)
            let args: [String: Any] = ["app": "SelfTest", "steps": [["do": "click", "id": id("button brush")], ["do": "click", "id": id("button delete")]]]
            w.start("k1"); w.write(args); w.stop(); let end = nowMs() + 3000; while nowMs() < end, asked.isEmpty { usleep(5000) }; usleep(200_000); check("live mode: the ordinary step runs early, the other waits for the answer", c.n == n + 1 && asked.count == 1, "\(c.n - n) \(asked)"); _ = early.call("k1", args)
        }
        main { NSApp.mainMenu = had; boxes.forEach { $0.removeFromSuperview() } }
    }
}
