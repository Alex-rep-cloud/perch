import AppKit
import ApplicationServices

struct Node {
    let id: Int
    let el: AXUIElement
    let role: String
    let label: String
    let secure: Bool
    let depth: Int
    let line: String      // text shown to the model, without indentation
}

struct Snapshot {
    var nodes: [Node] = []
    var title = ""
    var visited = 0
    var truncated = false
    var ms = 0.0, at = 0.0
    var dialogs: [ElKey] = []                         // dialogs, menus and alerts in it, named or not
    var unless: (() -> Bool)?, givenUp = false        // live mode: a reading that gives way
    var text: String {
        nodes.map { String(repeating: " ", count: min($0.depth, 12)) + $0.line }.joined(separator: "\n")
    }
}

/// Reads a window into short lines such as `12 button "Save"`. Ids are stable across snapshots.
final class Reader {
    private var ids: [ElKey: Int] = [:]
    private var els: [Int: AXUIElement] = [:]
    private var next = 1
    private let lock = NSLock()      // ids are also handed out for what the person points at

    static let maxVisited = 6000, maxNodes = 1200, maxMs = 2500.0
    private static let attrs = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
        kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXFocusedAttribute, kAXSelectedAttribute,
        kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXChildrenAttribute,
    ] as CFArray
    /// Same without children. Lists sit directly in scroll areas, and asking a list for its children makes the
    /// app build every row (50,000 of them, about 90 ms); so there we learn the role first.
    private static let attrsNoKids = Array((attrs as! [String]).dropLast()) as CFArray
    private static let lists: Set<String> = ["AXTable", "AXOutline", "AXList", "AXGrid"]

    private static let quiet: Set<String> = [   // structure only: emitted when labelled, else skipped
        "AXGroup", "AXSplitGroup", "AXScrollArea", "AXLayoutArea", "AXLayoutItem", "AXUnknown", "AXRow", "AXCell",
        "AXColumn", "AXWebArea", "AXGenericElement", "AXImage", "AXList", "AXTable", "AXOutline", "AXToolbar",
        "AXTabGroup", "AXRadioGroup", "AXBrowser",
    ]
    private static let skip: Set<String> = [
        "AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler", "AXRulerMarker", "AXValueIndicator", "AXMenuBar", "AXColumn",
    ]
    static let apart: Set<String> = ["AXSheet", "AXDialog", "AXPopover", "AXMenu", "AXSystemDialog", "AXApplicationDialog", "AXApplicationAlertDialog", "AXApplicationAlert"]
    private static let toggles: Set<String> = ["AXCheckBox", "AXRadioButton", "AXSwitch", "AXToggle"]

    func element(_ id: Int) -> AXUIElement? { lock.lock(); defer { lock.unlock() }; return els[id] }

    func id(for e: AXUIElement) -> Int {
        lock.lock(); defer { lock.unlock() }
        let k = ElKey(el: e)
        if let i = ids[k] { return i }
        let i = next; next += 1
        ids[k] = i; els[i] = e
        return i
    }

    /// Forget elements that are gone, so a long session does not grow without bound.
    private func prune(keeping snap: Snapshot) {
        lock.lock(); defer { lock.unlock() }
        guard els.count > 8000 else { return }
        let keep = Set(snap.nodes.map(\.id))
        els = els.filter { keep.contains($0.key) }
        ids = ids.filter { keep.contains($0.value) }
    }

    func read(_ window: AXUIElement, unless: (() -> Bool)? = nil) -> Snapshot {
        let t0 = nowMs()
        var s = Snapshot(); s.at = t0; s.unless = unless
        s.title = AX.string(window, kAXTitleAttribute) ?? ""
        walk(window, depth: 0, clip: AX.frame(window) ?? .infinite, parentLabel: "", inScroll: false, deadline: t0 + Self.maxMs, &s)
        s.ms = nowMs() - t0
        if unless == nil { prune(keeping: s) }; s.unless = nil
        return s
    }

    private func walk(_ e: AXUIElement, depth: Int, clip: CGRect, parentLabel: String, inScroll: Bool, deadline: Double, _ s: inout Snapshot) {
        if s.visited >= Self.maxVisited || s.nodes.count >= Self.maxNodes || nowMs() > deadline || depth > 80 {
            s.truncated = true; return
        }
        s.visited += 1
        if s.givenUp || s.unless?() == true { s.givenUp = true; return }
        guard let v = AX.batch(e, inScroll ? Self.attrsNoKids : Self.attrs), v.count >= 12, let role = v[0] as? String, !Self.skip.contains(role) else { return }

        if Self.apart.contains(role) || Self.apart.contains(v[1] as? String ?? "") { s.dialogs.append(ElKey(el: e)) }
        var clip = clip
        if let p = AX.point(v[5]), let z = AX.size(v[6]), z.width > 0, z.height > 0 {
            let f = CGRect(origin: p, size: z)
            if !f.intersects(clip) { return }            // scrolled out of view
            if role == "AXScrollArea" { clip = clip.intersection(f) }
        }

        let secure = (v[1] as? String) == (kAXSecureTextFieldSubrole as String)
        let label = [v[2], v[3], v[10], v[11]].lazy.compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        var value = ""
        if secure { value = "(hidden)" }
        else if Self.toggles.contains(role), let n = v[4] as? NSNumber { value = n.intValue == 0 ? "off" : n.intValue == 1 ? "on" : "mixed" }
        else if let t = v[4] as? String { value = t }
        else if let n = v[4] as? NSNumber, role != "AXWindow" { value = n.stringValue }

        var childLabel = parentLabel, childDepth = depth
        let isText = role == "AXStaticText"
        let shown = isText ? (value.isEmpty ? label : value) : label
        let redundant = isText && (shown.isEmpty || shown == parentLabel)
        let structural = Self.quiet.contains(role) && label.isEmpty && !(role == "AXRow" && (v[9] as? Bool) == true)
        if !redundant && !structural {
            let i = id(for: e)
            var line = "\(i) \(Self.name(role, v[1] as? String))"
            if !shown.isEmpty { line += " \"\(Self.clean(shown, isText ? 400 : 120))\"" }
            if !isText && !value.isEmpty && value != label { line += " = \"\(Self.clean(value, 400))\"" }
            if (v[7] as? Bool) == false { line += " disabled" }
            if (v[8] as? Bool) == true { line += " focused" }
            if (v[9] as? Bool) == true { line += " selected" }
            s.nodes.append(Node(id: i, el: e, role: role, label: shown, secure: secure, depth: depth, line: line))
            childLabel = shown; childDepth = depth + 1
        }

        // Only visible rows: a 50,000-row list costs the same as a 20-row one.
        var kids: [AXUIElement] = []
        if Self.lists.contains(role) {
            kids = AX.elements(e, "AXVisibleRows")
            if kids.isEmpty { kids = AX.elements(e, "AXVisibleChildren") }
        }
        if kids.isEmpty { kids = v.count > 12 ? (v[12] as? [AXUIElement] ?? []) : AX.elements(e, kAXChildrenAttribute) }
        for k in kids { walk(k, depth: childDepth, clip: clip, parentLabel: childLabel, inScroll: role == "AXScrollArea", deadline: deadline, &s) }
    }

    static func name(_ role: String, _ sub: String?) -> String {
        if sub == "AXCloseButton" || sub == "AXMinimizeButton" || sub == "AXFullScreenButton" || sub == "AXZoomButton" {
            return "window-" + sub!.dropFirst(2).replacingOccurrences(of: "Button", with: "").lowercased()
        }
        switch role {
        case "AXStaticText": return "text"
        case "AXTextField": return sub == "AXSecureTextField" ? "password" : sub == "AXSearchField" ? "search" : "field"
        case "AXTextArea": return "textarea"
        case "AXPopUpButton": return "popup"
        default: return String(role.dropFirst(role.hasPrefix("AX") ? 2 : 0)).lowercased()
        }
    }
    static func clean(_ s: String, _ n: Int) -> String {
        let t = s.prefix(n + 1).replacingOccurrences(of: "\n", with: "⏎")
        return s.count > n ? String(t.prefix(n)) + "…(\(s.count) chars)" : t
    }

    /// Only what changed. Falls back to the whole window when most of it is new.
    static func diff(_ old: Snapshot, _ new: Snapshot) -> String {
        let before = Dictionary(old.nodes.map { ($0.id, $0.line) }, uniquingKeysWith: { a, _ in a })
        let after = Set(new.nodes.map(\.id))
        var out: [String] = []
        for n in new.nodes {
            if let b = before[n.id] { if b != n.line { out.append("~ " + n.line) } } else { out.append("+ " + n.line) }
        }
        let gone = old.nodes.map(\.id).filter { !after.contains($0) }
        if out.count > 12 && out.count * 10 > new.nodes.count * 7 { return "window \"\(new.title)\" (full)\n" + new.text }
        if !gone.isEmpty { out.append("- gone: " + gone.prefix(60).map(String.init).joined(separator: ",") + (gone.count > 60 ? "…" : "")) }
        if old.title != new.title { out.insert("window is now \"\(new.title)\"", at: 0) }
        return out.isEmpty ? "no visible change" : out.joined(separator: "\n")
    }
}
