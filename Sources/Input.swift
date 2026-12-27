import AppKit
import Carbon.HIToolbox

enum Input {
    static let mark: Int64 = 0x50524348      // tells Perch's own clicks from the person's
    private static let named: [String: CGKeyCode] = [
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "forwarddelete": 117, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]

    /// Looks characters up in the CURRENT keyboard layout. With fixed US codes, cmd+a on AZERTY would be cmd+q.
    private static func layoutLookup(_ ch: Character) -> (CGKeyCode, Bool)? {
        let find: () -> (CGKeyCode, Bool)? = {
            guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
            return data.withUnsafeBytes { raw in
                let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!
                for shift in [false, true] {
                    for code in 0..<UInt16(127) {
                        var dead: UInt32 = 0, len = 0
                        var chars = [UniChar](repeating: 0, count: 4)
                        let st = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), shift ? UInt32(shiftKey >> 8) & 0xFF : 0,
                                                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
                        if st == noErr, len > 0, String(utf16CodeUnits: chars, count: len) == String(ch) { return (CGKeyCode(code), shift) }
                    }
                }
                return nil
            }
        }
        return Thread.isMainThread ? find() : DispatchQueue.main.sync(execute: find)
    }

    /// What a key types on this keyboard. macOS moves shortcuts such as cmd+[ to the key in the same place: cmd+^ on AZERTY.
    static func character(of code: CGKeyCode) -> String? {
        let find: () -> String? = {
            guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
            let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
            return data.withUnsafeBytes { raw in
                var dead: UInt32 = 0, len = 0, chars = [UniChar](repeating: 0, count: 4), st = noErr
                // An accent key gives nothing until the next key; a space then brings out the accent itself.
                for c in [code, 49] where len == 0 { st = UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!, c, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()), 0, &dead, 4, &len, &chars) }
                return st == noErr && len > 0 ? String(utf16CodeUnits: chars, count: len) : nil
            }
        }
        return Thread.isMainThread ? find() : DispatchQueue.main.sync(execute: find)
    }

    static func parse(_ combo: String) -> (CGKeyCode, CGEventFlags)? {
        var flags: CGEventFlags = [], key: String?
        var parts = combo.lowercased().split(separator: "+").map(String.init)
        if combo == "+" || combo.hasSuffix("++") { parts.append("+") }      // "cmd++"
        for p in parts {
            switch p {
            case "cmd", "command", "meta": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "opt", "option", "alt": flags.insert(.maskAlternate)
            case "ctrl", "control": flags.insert(.maskControl)
            default: if key != nil { return nil }; key = p
            }
        }
        guard let key else { return nil }
        if let c = named[key] { return (c, flags) }
        guard key.count == 1, let (c, shift) = layoutLookup(key.first!) else { return nil }
        if shift { flags.insert(.maskShift) }
        return (c, flags)
    }

    /// Counts key presses and clicks, so that a test can prove there were none.
    private(set) static var posted = 0
    static func press(_ code: CGKeyCode, _ flags: CGEventFlags, pid: pid_t) {
        posted += 1
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.postToPid(pid)
        }
    }

    static func type(_ text: String, pid: pid_t) {
        posted += 1
        var chunk: [UniChar] = []
        func flush() {
            guard !chunk.isEmpty else { return }
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                e?.flags = []
                e?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                e?.postToPid(pid)
            }
            chunk.removeAll(); usleep(1500)
        }
        for ch in text {
            if ch.isNewline { flush(); press(36, [], pid: pid); continue }
            let u = Array(String(ch).utf16)
            if chunk.count + u.count > 20 { flush() }
            chunk += u
        }
        flush()
    }

    static func click(_ p: CGPoint, right: Bool = false, count: Int = 1) {
        posted += 1
        let back = CGEvent(source: nil)?.location
        let (d, u, b): (CGEventType, CGEventType, CGMouseButton) = right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
        for i in 1...count {
            for t in [d, u] {
                let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: b)
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(i))
                e?.setIntegerValueField(.eventSourceUserData, value: mark)
                e?.post(tap: .cghidEventTap)
            }
        }
        if let back { usleep(8000); CGWarpMouseCursorPosition(back) }   // give the pointer back
    }

    static let linePoints = 40.0      // how far one line moves a page
    /// Goes to whatever is on top at `p`, so check that first. Sent to a process instead (`only`), it names no window and most apps drop it.
    static func scroll(_ lines: Int, at p: CGPoint, only pid: pid_t? = nil) {
        let back = CGEvent(source: nil)?.location
        let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(-lines), wheel2: 0, wheel3: 0)
        e?.location = p
        if let pid { e?.postToPid(pid); return }
        e?.setIntegerValueField(.eventSourceUserData, value: mark)
        e?.post(tap: .cgSessionEventTap)
        if let back { usleep(8000); CGWarpMouseCursorPosition(back) }
    }
}
