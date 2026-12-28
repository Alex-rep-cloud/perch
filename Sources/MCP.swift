import Foundation

/// `perch mcp`: speaks MCP on stdin/stdout and forwards to the running app.
enum MCP {
    static func run(socket: String, live: Bool = false, panel: Bool = false) -> Never {
        let input = LineReader(0)
        var conn: (fd: Int32, r: LineReader)?

        func open() -> (fd: Int32, r: LineReader)? {
            if let s = Sock.connect(socket) { return (s, LineReader(s)) }
            guard socket == Server.defaultPath, let r = Bundle.main.bundlePath.range(of: ".app") else { return nil }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-g", String(Bundle.main.bundlePath[..<r.upperBound])]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run()
            for _ in 0..<150 { usleep(20_000); if let s = Sock.connect(socket) { return (s, LineReader(s)) } }
            return nil
        }
        func reply(_ id: Any, _ body: [String: Any]) { _ = Sock.send(1, body.merging(["jsonrpc": "2.0", "id": id]) { a, _ in a }) }
        func call(_ tool: String, _ args: [String: Any], _ id: String?) -> [String: Any] {
            func text(_ t: String) -> [String: Any] { ["content": [["type": "text", "text": t]], "isError": true] }
            if conn == nil { conn = open() }
            guard let c = conn else { return text("Perch is not running. Ask the user to open Perch.app.") }
            guard Sock.send(c.fd, ["tool": tool, "args": args].merging(id.map { ["id": $0] } ?? [:]) { a, _ in a }), let l = c.r.next(), let m = parseObj(l) else {
                close(c.fd); conn = nil
                // Not repeated automatically: the steps may already have run.
                return text("Lost the connection to Perch, so it is not known whether this ran. Look before trying again.")
            }
            var content: [[String: Any]] = [["type": "text", "text": m["text"] as? String ?? ""]]
            if let j = m["jpeg"] as? String { content.append(["type": "image", "data": j, "mimeType": "image/jpeg"]) }
            return ["content": content, "isError": !(m["ok"] as? Bool ?? false)]
        }

        while let line = input.next() {
            guard let m = parseObj(line), let method = m["method"] as? String, let id = m["id"] else { continue }
            let p = m["params"] as? [String: Any] ?? [:]
            switch method {
            case "initialize":
                reply(id, ["result": ["protocolVersion": p["protocolVersion"] as? String ?? "2025-06-18", "capabilities": ["tools": [String: Any]()],
                                      "serverInfo": ["name": "perch", "version": "0.1.0"], "instructions": Tools.guide]])
            case "tools/list":
                reply(id, ["result": ["tools": Tools.list(live: live, panel: panel).map { t in
                    let ro = t["name"] as? String != "act"
                    return ["name": t["name"]!, "description": t["description"]!, "inputSchema": t["input_schema"]!, "annotations": ["readOnlyHint": ro]]
                }]])
            case "tools/call": reply(id, ["result": call(p["name"] as? String ?? "", p["arguments"] as? [String: Any] ?? [:], (p["_meta"] as? [String: Any])?["claudecode/toolUseId"] as? String)])
            case "ping": reply(id, ["result": [String: Any]()])
            default: reply(id, ["error": ["code": -32601, "message": "unknown method"]])
            }
        }
        exit(0)
    }
}
