import AppKit
import Security

/// Unix socket the MCP bridge talks to. The app keeps the macOS permissions; a client gets nothing until the person says yes.
final class Server {
    static let defaultPath = Policy.dir.appendingPathComponent("perch.sock").path
    let engine: Engine, path: String
    var admit: (String) -> Bool
    /// Connections made by the panel's own Claude Code process need no question: the person just asked it something.
    var trusted: (pid_t) -> Bool = { _ in false }
    /// Live mode: takes calls of the panel's own Claude Code first. Nil answers go the usual way.
    var live: ((String, String?, [String: Any]) -> (Output, Bool)?)?
    private var fd: Int32 = -1

    init(engine: Engine, path: String, admit: @escaping (String) -> Bool) { self.engine = engine; self.path = path; self.admit = admit }

    func start() throws {
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir, 0o700)
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard Sock.with(path, { Darwin.bind(fd, $0, $1) }) == 0 else { throw Fail("cannot open socket: \(String(cString: strerror(errno)))") }
        chmod(path, 0o600)
        listen(fd, 8)
        let listener = fd
        Thread.detachNewThread { [self] in
            while true {
                let c = accept(listener, nil, nil)
                if c < 0 { if errno == EINTR { continue }; return }
                Thread.detachNewThread { self.serve(c) }
            }
        }
    }

    private func serve(_ c: Int32) {
        defer { close(c) }
        Sock.quiet(c)
        guard let pid = Peer.verified(c) else { return }   // same user AND same code signature as this app
        var admitted = false, mine = false
        let r = LineReader(c)
        while let line = r.next() {
            guard let m = parseObj(line), let tool = m["tool"] as? String else { return }
            if !admitted {
                mine = trusted(pid); admitted = mine || admit(Peer.parentName(pid))
                if !admitted { _ = Sock.send(c, ["ok": false, "text": "The user did not allow this connection. Ask them before trying again."]); return }
            }
            let args = m["args"] as? [String: Any] ?? [:], (out, ok) = (mine ? live?(tool, m["id"] as? String, args) : nil) ?? engine.run(tool, args, panel: mine)
            var reply: [String: Any] = ["ok": ok, "text": out.text]
            if let j = out.jpeg { reply["jpeg"] = j.base64EncodedString() }
            if !Sock.send(c, reply) { return }
        }
    }
}

enum Sock {
    static func with(_ path: String, _ f: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let ok = withUnsafeMutableBytes(of: &a.sun_path) { b -> Bool in
            let u = Array(path.utf8); if u.count >= b.count { return false }
            b.copyBytes(from: u); return true
        }
        guard ok else { errno = ENAMETOOLONG; return -1 }
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }
    static func connect(_ path: String) -> Int32? {
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        if with(path, { Darwin.connect(s, $0, $1) }) == 0 { quiet(s); return s }
        close(s); return nil
    }
    static func quiet(_ s: Int32) { var on: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, 4) }
    static func send(_ s: Int32, _ o: [String: Any]) -> Bool {
        var d = json(o); d.append(10)
        return d.withUnsafeBytes { b in
            var off = 0
            while off < b.count { let n = write(s, b.baseAddress! + off, b.count - off); if n <= 0 { return false }; off += n }
            return true
        }
    }
}

final class LineReader {
    private let fd: Int32
    private var buf = Data()
    init(_ fd: Int32) { self.fd = fd }
    func next() -> Data? {
        var tmp = [UInt8](repeating: 0, count: 65536), from = buf.startIndex
        while true {
            if let i = buf[from...].firstIndex(of: 10) { let l = Data(buf[buf.startIndex..<i]); buf = Data(buf[(i + 1)...]); return l }
            from = buf.endIndex
            let n = read(fd, &tmp, tmp.count)
            if n <= 0 || buf.count > 64_000_000 { return nil }
            buf.append(contentsOf: tmp[0..<n])
        }
    }
}

enum Peer {
    static func verified(_ c: Int32) -> pid_t? {
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { return nil }
        var token = audit_token_t(), len = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(c, 0 /* SOL_LOCAL */, 6 /* LOCAL_PEERTOKEN */, &token, &len) == 0 else { return nil }
        let td = withUnsafeBytes(of: &token) { Data($0) }
        var peer: SecCode?, me: SecCode?, st: SecStaticCode?, req: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: td] as CFDictionary, [], &peer) == errSecSuccess, let peer,
              SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &st) == errSecSuccess, let st,
              SecCodeCopyDesignatedRequirement(st, [], &req) == errSecSuccess, let req,
              SecCodeCheckValidity(peer, [], req) == errSecSuccess else { return nil }
        return pid_t(bitPattern: token.val.5)
    }

    static func ancestors(_ pid: pid_t) -> [pid_t] {
        var p = pid, out: [pid_t] = []
        for _ in 0..<8 {
            var info = proc_bsdinfo()
            guard proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { break }
            p = pid_t(info.pbi_ppid)
            if p <= 1 { break }
            out.append(p)
        }
        return out
    }

    /// Name of the app the bridge was started by, for the question on screen.
    static func parentName(_ pid: pid_t) -> String {
        let names: [String] = ancestors(pid).compactMap { p in
            var b = [CChar](repeating: 0, count: 4096)
            return proc_pidpath(p, &b, 4096) > 0 ? String(cString: b) : nil
        }
        if let app = names.last(where: { $0.contains(".app/") }) { return ((app.components(separatedBy: ".app/")[0]) as NSString).lastPathComponent }
        return names.first.map { ($0 as NSString).lastPathComponent } ?? "An unknown program"
    }
}
