import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

/// A picture of one window, for a question about something the person is looking at. It stays in memory and is never written anywhere.
struct Sight {
    var jpeg: Data? = nil, note = ""            // `note`: what Claude is told about the picture, or why there is none
    var told: String? = nil, permit = false     // what the person is told; `permit`: only Screen Recording is missing
    var app: String? = nil, text: String? = nil, seen: Seen? = nil      // the same window as text
    var size = CGSize.zero, ms = 0.0
    var crop: Data? = nil, over: Data? = nil, under: String? = nil      // point and ask: around the pointer, the whole one tiny, and what is there

    // MARK: when

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    private static let filler = re("^(?:ok|okay|so|and|now|well|hey|hi|please|perch|then|um|uh|just|can you|could you|would you|will you|can i ask|tell me|i want you to|i'd like you to|alors|et|bon|ben|dis|dis moi|euh|maintenant|stp|svp|s'il te plait|s'il vous plait|peux tu|tu peux|pourrais tu|tu pourrais|pouvez vous|vous pouvez|est ce que tu peux|est ce que vous pouvez|j'aimerais que tu|je veux que tu)\\b ?")
    /// Something to do. The words on screen are enough for it, and what comes after it is about a screen that is not there yet.
    private static let deed = re("^(?:do (?:this|that|it)|click|press|tap|hit|open|close|quit|launch|scroll|type|write|enter|fill|put|set|go|select|choose|pick|send|reply|answer|delete|remove|move|drag|copy|paste|save|play|pause|stop|start|turn|switch|change|make|rename|create|add|undo|redo|search|google|book|buy|order|share|print|download|upload|mark|tick|untick|uncheck|check (?:the |this |that |all |every )?(?:\\w+ )?(?:box|boxes|checkbox|checkboxes|option|options|item|items|in|out of)\\b"
        + "|clique|cliquer|cliquez|appuie|appuyer|ouvre|ouvrir|ferme|fermer|quitte|lance|lancer|defile|descends|descendre|remonte|remonter|tape|taper|ecris|ecrire|remplis|remplir|mets|mettre|va|aller|vas|choisis|choisir|selectionne|selectionner|envoie|envoyer|reponds|repondre|supprime|supprimer|enleve|deplace|copie|copier|colle|coller|enregistre|enregistrer|sauvegarde|arrete|demarre|change|changer|cree|creer|ajoute|ajouter|annule|cherche|chercher|recherche|achete|reserve|commande|partage|imprime|telecharge|coche|cocher|decoche|renomme|fais (?:ca|le|la|defiler))\\b")
    /// Words of time and the like: "this week", "ce soir".
    private static let time = "(?!(?: \\w+)? ?(?:week|weekend|month|year|morning|afternoon|evening|time|summer|winter|quarter|semaine|week end|mois|annee|matin|soir|apres midi|ete|hiver|fois)\\b)"
    private static let thing = "(?:chart|charts|graph|graphs|plot|diagram|image|images|picture|pictures|photo|photos|drawing|map|figure|icon|logo|design|layout|screen|slide|page|window|video|painting|screenshot|interface|table|mockup|poster|colou?rs?|graphique|graphiques|courbe|schema|diagramme|dessin|carte|icone|maquette|mise en page|ecran|diapo|diapositive|fenetre|capture|affiche|tableau|couleurs?)"
    private static let looking: [NSRegularExpression] = [
        // Said outright
        "\\b(?:look|looking|glance|peek) at (?:this|that|it|these|those|here|my|the|what)\\b" , "\\b(?:take|have) a (?:quick )?look\\b", "\\bwhat (?:do|can) you see\\b", "\\bdo you see\\b", "^see (?:this|that|it|these|what|my|the)\\b", "\\b(?:am i|i am|i'm) looking at\\b",
        "\\bregarde[sr]? (?:ca|ceci|cela|ce|cet|cette|ces|mon|ma|mes|le|la|les|l'|un peu|bien|ici|moi)", "\\bjett?er? un (?:coup d')?(?:oeil|œil)", "\\btu vois\\b", "\\bvois tu\\b", "\\bje regarde\\b",
        "^check (?:this|that|it|these|those|my|here|ca|ce|cette|mon|ma)\\b", "^check the \(thing)\\b", "^(?:verifie|verifier|controle) (?:ca|ceci|cela|ce|cet|cette|ces|mon|ma|mes|si)\\b",
        // How something looks
        "\\b(?:does|do|did|how do|how does|what does|what do)\\b.*\\blook\\b", "\\blooks? (?:right|good|ok|okay|fine|off|weird|wrong|bad|nice|like|better|strange|correct)\\b", "\\b(?:what|which) (?:\\w+ )?colou?rs?\\b", "\\bquelles? (?:\\w+ )?couleurs?\\b", "\\bca (?:te |vous )?(?:rend|parait|semble|plait|ressemble)\\b", "\\bca a l'air\\b", "\\bressemble\\b", "\\bl'air (?:bien|bon|correct|juste|bizarre)\\b",
        // A question about this, here
        "^(?:what|who|which|where|why|how|is|are|does|did|was|should|am|do|when)\\b.*\\b(?:this|these|here)\\b\(time)", "^(?:what|who|where|why|how|is|are|does)(?:'s| is| are)? that\\b(?! (?:i|you|we|he|she|they|the|it|there)\\b)\(time)", "^(?:what|who|where|how)'s (?:this|these|wrong|on (?:my|the) screen)\\b\(time)", "\\b(?:of|about|with|in) (?:this|these)\\b.*\\?$", "\\bwhat do you think\\b(?: (?:of|about) (?:this|that|it|these|the|my)\\b.*)?(?: \\?)?$",
        "\\bc'est (?:quoi|qui|ou|bon|correct|bien|normal|juste)\\b", "\\bqu'est ce (?:que |qui )?(?:c'est|tu vois|je vois|ca|cela|ce|cette|cet|s'affiche|ne va pas|cloche|est affiche)\\b\(time)", "\\bque vois\\b", "^(?:est ce que |qu'est ce que |pourquoi |comment |ou |qui |quel |quelle |quels |quelles |a quoi |que |combien ).*\\b(?:ca|ceci|cela|cet|cette|ces|ici)\\b\(time)", "^(?:est ce que |pourquoi |comment |ou est |qui est |quel est |quelle est |que veut dire |que dit |que montre )ce\\b\(time)", "\\b(?:tu en|t'en|qu'en|en) penses\\b",
        // Reading and explaining what is there
        "^(?:read|describe|explain|summari[sz]e|analy[sz]e|interpret|compare|identify|review|translate|critique|count|inspect|examine) (?:me |us |out )?(?:this|that|these|those|it|what|my)\\b\(time)", "^(?:read|describe|explain|summari[sz]e|analy[sz]e|interpret|compare|identify|review|translate|critique|count|inspect|examine)\\b.*\\b\(thing)\\b",
        "^(?:lis|lire|decris|decrire|explique|expliquer|resume|resumer|analyse|analyser|interprete|compare|comparer|identifie|traduis|traduire|commente|compte|examine|examiner|inspecte)(?: moi)? (?:ca|ceci|cela|ce|cet|cette|ces|mon|ma|mes)\\b\(time)", "^(?:lis|lire|decris|decrire|explique|expliquer|resume|resumer|analyse|analyser|interprete|compare|comparer|identifie|traduis|traduire|commente|compte|examine|examiner|inspecte)\\b.*\\b\(thing)\\b",
        "^(?:what|who|which|where|how|is|are|does|why|que|quel|quelle|quels|quelles|qui|ou|combien|est ce|qu'est ce|pourquoi|comment|a quoi)\\b.*\\b(?:the|le|la|l'|les|mon|ma|my|sur|on|in|dans) ?\(thing)\\b", "\\b(?:on|at) (?:my|the|this) screen\\b", "\\b(?:sur|a) (?:mon |l')ecran\\b",
    ].map(re)
    private static let elsewhere = re("\\b(?:home screen|full ?screen|lock screen|screen time|plein ecran|temps d'ecran)\\b")

    /// Whether this is a question about something on screen. Decided here at once; when in doubt no, since Claude can still ask for a picture.
    static func asks(_ text: String) -> Bool {
        // Sentence by sentence; a question keeps its mark.
        for part in (Wake.strip(text) ?? text).replacingOccurrences(of: "?", with: " ?\n").split(whereSeparator: { ".!;\n…".contains($0) }).map(String.init) {
            var s = Instant.fold(part)
            while let r = filler.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).flatMap({ Range($0.range, in: s) }), !r.isEmpty { s.removeSubrange(r) }
            if s.isEmpty || s == "?" { continue }
            if has(deed, s) { return false }
            if !has(elsewhere, s), looking.contains(where: { has($0, s) }) { return true }
        }
        return false
    }

    // MARK: which window

    /// The window under a point, unless that is the desktop, the Dock, the menu bar or a notification. Perch's own are looked through.
    static func window(at p: CGPoint) -> (pid: pid_t, id: CGWindowID)? {
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.contains(p),
                  w[kCGWindowAlpha as String] as? Double ?? 1 > 0.05, let id = w[kCGWindowNumber as String] as? CGWindowID else { continue }
            // A system prompt counts wherever it floats, so that it is refused and not looked through.
            let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
            if (0...8).contains(w[kCGWindowLayer as String] as? Int ?? 0) || (Policy.tier(bundle) == .off && !bundle.isEmpty) { return (pid, id) }
            // The Dock keeps an unseen window over the whole screen, as other tools do. Only something smaller is really there.
            var d = CGDirectDisplayID(0), n: UInt32 = 0; CGGetDisplaysWithPoint(p, 1, &d, &n)
            if n > 0, r.width >= CGDisplayBounds(d).width, r.height >= CGDisplayBounds(d).height { continue }
            return nil
        }
        return nil
    }
    private static let numberOf: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self) }
    /// The window server's number of an accessibility window. Without it, the only window of that app in exactly that place.
    static func number(_ w: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        if let f = numberOf, AX.hop({ f(w, &id) }) == .success, id != 0 { return id }
        guard let f = AX.frame(w) else { return nil }
        let pid = AX.pid(w), same = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { near($0, f) } == true
        }
        return same.count == 1 ? same[0][kCGWindowNumber as String] as? CGWindowID : nil
    }
    static func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2 }

    // MARK: password fields

    private static let attrs = [kAXRoleAttribute, kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXChildrenAttribute] as CFArray
    private static let attrsNoKids = Array((attrs as! [String]).dropLast()) as CFArray
    private static let secret = try! NSRegularExpression(pattern: "\\b(?:pass ?(?:word|code|phrase)|mot de passe|code secret|pin|cvv|cvc|security code|cryptogramme|clé secrète|secret key|api key)\\b", options: .caseInsensitive)
    /// Where the password fields of a window are, also one whose text was made visible. Throws when that is not certain.
    static func secrets(_ w: AXUIElement, ms: Double = 2000) throws -> [CGRect] {
        guard let whole = AX.frame(w) else { throw Fail("its window could not be read") }
        var out: [CGRect] = [], left = 20_000; let end = nowMs() + ms
        func walk(_ e: AXUIElement, _ depth: Int, _ inScroll: Bool) throws {
            left -= 1
            if left < 0 || nowMs() > end || depth > 150 { throw Fail("the window is too large to check for password fields") }
            guard let v = AX.batch(e, inScroll ? attrsNoKids : attrs), v.count >= 7, let role = v[0] as? String else { if depth == 0 { throw Fail("its window could not be read") }; return }
            let words = [v[4], v[5], v[6]].compactMap { $0 as? String }.joined(separator: " ")
            if v[1] as? String == kAXSecureTextFieldSubrole as String || (["AXTextField", "AXTextArea", "AXComboBox"].contains(role) && has(secret, words)) {
                guard let p = AX.point(v[2]), let z = AX.size(v[3]) else { throw Fail("a password field in it could not be located") }
                let r = CGRect(origin: p, size: z)
                if z.width > 1, z.height > 1, r.intersects(whole) { out.append(r.integral) }
                return
            }
            var kids: [AXUIElement] = []
            if ["AXTable", "AXOutline", "AXList", "AXGrid"].contains(role) { kids = AX.elements(e, "AXVisibleRows"); if kids.isEmpty { kids = AX.elements(e, "AXVisibleChildren") } }
            if kids.isEmpty { kids = v.count > 7 ? v[7] as? [AXUIElement] ?? [] : AX.elements(e, kAXChildrenAttribute) }
            if role == "AXWebArea" && kids.isEmpty { throw Fail("the page could not be checked for password fields") }
            for k in kids { try walk(k, depth + 1, role == "AXScrollArea") }
        }
        try walk(w, 0, false); return out
    }
    /// The app someone is typing a password in right now.
    static func passwordTyped(in pid: pid_t) -> Bool {
        guard IsSecureEventInputEnabled() else { return false }
        guard let owner = (CGSessionCopyCurrentDictionary() as? [String: Any])?["kCGSSessionSecureInputPID"] as? pid_t else { return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
        return owner == pid
    }
    /// `rects` painted over, in screen points; `f` is where the window is.
    static func cover(_ i: CGImage, _ f: CGRect, _ rects: [CGRect]) -> CGImage? {
        if rects.isEmpty { return i }
        guard let g = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        g.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); g.setFillColor(CGColor(srgbRed: 0.35, green: 0.35, blue: 0.35, alpha: 1))
        let x = CGFloat(i.width) / f.width, y = CGFloat(i.height) / f.height
        for r in rects.map({ $0.insetBy(dx: -5, dy: -5) }) { g.fill(CGRect(x: (r.minX - f.minX) * x, y: CGFloat(i.height) - (r.maxY - f.minY) * y, width: r.width * x, height: r.height * y)) }
        return g.makeImage()
    }

    // MARK: the picture

    /// One pixel per point keeps the smallest interface text readable; only a very large window is made smaller.
    static func scale(_ z: CGSize) -> CGFloat {
        var s = min(1, 1920 / max(z.width, z.height, 1))
        while ceil(z.width * s / 28) * ceil(z.height * s / 28) > 3000 { s *= 0.98 }
        return s
    }
    struct Raw { let image: CGImage, frame: CGRect }
    /// This window alone: nothing in front of it, none of its pop-ups, no pointer and no desktop.
    static func snap(_ id: CGWindowID, _ size: @escaping (CGSize) -> CGFloat) throws -> Raw {
        let done = DispatchSemaphore(value: 0), lock = NSLock(); var got: Raw?, err = "no window to capture"
        let job = Task.detached {
            defer { done.signal() }
            do {
                let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard let w = c.windows.first(where: { $0.windowID == id }) else { return }
                let cfg = SCStreamConfiguration(), s = size(w.frame.size)
                cfg.width = max(1, Int(w.frame.width * s)); cfg.height = max(1, Int(w.frame.height * s))
                cfg.showsCursor = false; cfg.ignoreShadowsSingleWindow = true; cfg.includeChildWindows = false
                let i = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: cfg)
                lock.lock(); got = Raw(image: i, frame: w.frame); lock.unlock()
            } catch let e { lock.lock(); err = e.localizedDescription; lock.unlock() }
        }
        if done.wait(timeout: .now() + 5) == .timedOut { job.cancel(); throw Fail("screenshot timed out") }
        lock.lock(); defer { lock.unlock() }
        guard let got else { throw Fail(err) }
        return got
    }
    static func jpeg(_ i: CGImage, _ quality: Double) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: quality]) }
}
