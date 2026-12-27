import AppKit
import ApplicationServices

/// Hashable wrapper so elements keep the same id from one snapshot to the next.
struct ElKey: Hashable {
    let el: AXUIElement
    static func == (a: ElKey, b: ElKey) -> Bool { CFEqual(a.el, b.el) }
    func hash(into h: inout Hasher) { h.combine(CFHash(el)) }
}

enum AX {
    /// Self-test only: reading our OWN window must happen on the main thread. Other apps answer from their own process.
    static var onMain = false
    @inline(__always) static func hop<T>(_ f: () -> T) -> T { onMain && !Thread.isMainThread ? DispatchQueue.main.sync(execute: f) : f() }

    static func copy(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return hop { AXUIElementCopyAttributeValue(e, attr as CFString, &v) } == .success ? v : nil
    }
    static func string(_ e: AXUIElement, _ attr: String) -> String? { copy(e, attr) as? String }
    static func element(_ e: AXUIElement, _ attr: String) -> AXUIElement? { asElement(copy(e, attr)) }
    static func elements(_ e: AXUIElement, _ attr: String) -> [AXUIElement] { copy(e, attr) as? [AXUIElement] ?? [] }

    static func asElement(_ v: CFTypeRef?) -> AXUIElement? {
        guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    /// Many attributes in ONE round trip to the target app. This is what makes reading fast.
    static func batch(_ e: AXUIElement, _ attrs: CFArray) -> [CFTypeRef?]? {
        var out: CFArray?
        guard hop({ AXUIElementCopyMultipleAttributeValues(e, attrs, [], &out) }) == .success,
              let arr = out as? [CFTypeRef] else { return nil }
        return arr.map { v in
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
            if CFGetTypeID(v) == CFNullGetTypeID() { return nil }
            return v
        }
    }

    static func point(_ v: CFTypeRef?) -> CGPoint? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }
    static func size(_ v: CFTypeRef?) -> CGSize? {
        guard let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = point(copy(e, kAXPositionAttribute)), let s = size(copy(e, kAXSizeAttribute)) else { return nil }
        return CGRect(origin: p, size: s)
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var a: CFArray?
        return hop { AXUIElementCopyActionNames(e, &a) } == .success ? (a as? [String] ?? []) : []
    }
    static func settable(_ e: AXUIElement, _ attr: String) -> Bool {
        var b: DarwinBoolean = false
        return hop { AXUIElementIsAttributeSettable(e, attr as CFString, &b) } == .success && b.boolValue
    }
    @discardableResult
    static func set(_ e: AXUIElement, _ attr: String, _ v: CFTypeRef) -> AXError {
        hop { AXUIElementSetAttributeValue(e, attr as CFString, v) }
    }
    static func pid(_ e: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(e, &p); return p }
}

func nowMs() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
