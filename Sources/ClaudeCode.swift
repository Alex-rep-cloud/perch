import Foundation

protocol Assistant: AnyObject {
    func warm()
    func send(_ ask: Ask, emit: @escaping (Agent.Event) -> Void) async
    /// Adds to the task that is running now.
    /// False: that task has just ended, so this has to begin a new one.
    @discardableResult func say(_ ask: Ask) -> Bool
    /// Stops the task but keeps the conversation.
    func interrupt()
    func reset()
}

/// Runs the panel through the official, unmodified Claude Code tool, on the person's own Claude plan.
/// One process is kept open, so only the first question pays for its start.
final class ClaudeCode: Assistant {
    static var binary: String? {
        [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    private static let idleSeconds = 600.0      // then it quits, freeing its memory

    private let config: Config, socket: String, lock = NSLock()
    private var proc: Process?, input: Int32 = -1, stdinPipe: Pipe?
    private var handler: ((Agent.Event) -> Void)?, finished: (() -> Void)?
    private var lastUse = nowMs()
    /// Live mode; does nothing while that is off.
    var live: Live? { didSet { live?.pending = { [weak self] in self.map { s in s.lock.lock(); defer { s.lock.unlock() }; return s.waiting > 0 || s.stopping || s.handler == nil } ?? true } } }
    /// Self-test only: another home and a stand-in for the Claude API on this Mac.
    static var stage: [String: String]?
    var running: Bool { lock.lock(); defer { lock.unlock() }; return proc?.isRunning == true }
    private func current(_ p: Process) -> Bool { lock.lock(); defer { lock.unlock() }; return proc === p }
    private var waiting = 0, stopping = false      // messages sent that Claude has not taken up yet
    private var ending = false                     // the last result is in and nothing was waiting: what is said from here on is a new request

    private let quick: Bool         // point and ask's small one: pictures and words only, no tools at all
    init(config: Config = .load(), socket: String = Server.defaultPath, quick: Bool = false) { self.config = config; self.socket = socket; self.quick = quick }

    /// True when `pid` was started by our own Claude Code process. The kernel supplies the ancestry.
    func owns(_ pid: pid_t) -> Bool {
        lock.lock(); let mine = proc?.isRunning == true ? proc!.processIdentifier : -1; lock.unlock()
        return mine > 0 && Peer.ancestors(pid).contains(mine)
    }

    func warm() { lock.lock(); lastUse = nowMs(); _ = start(); lock.unlock() }

    /// Call with the lock held.
    private func start() -> Bool {
        if proc?.isRunning == true { return true }
        guard let bin = Self.binary else { return false }
        let dir = Policy.dir.appendingPathComponent("panel")     // empty folder: no project files or settings get loaded
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: bin); p.currentDirectoryURL = dir
        let mcp = json(["mcpServers": ["perch": ["command": Bundle.main.executablePath!, "args": ["mcp", "--socket", socket, "--panel"] + (live?.on == true ? ["--live"] : [])]]])
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--replay-user-messages",
                       "--model", config.model, "--effort", config.effort, "--system-prompt", Tools.guide + Agent.panelNote + (live?.note ?? ""),
                       "--tools", "", "--strict-mcp-config", "--mcp-config", String(decoding: mcp, as: UTF8.self),
                       "--allowedTools", "mcp__perch__look,mcp__perch__act,mcp__perch__shot,mcp__perch__apps",
                       "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"]
        if quick { p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--replay-user-messages", "--model", config.model, "--effort", config.effort, "--system-prompt", PointAndAsk.guide,
                                  "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"] }
        if live?.on == true { p.arguments! += ["--settings", Finish.settings] }
        // Nothing from the environment may turn this into paid API use.
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ANTHROPIC_") && !$0.key.hasPrefix("CLAUDE") }
        env["ENABLE_TOOL_SEARCH"] = "false"
        if let s = Self.stage { env.merge(s) { $1 } }
        p.environment = env
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        proc = p; stdinPipe = i; input = i.fileHandleForWriting.fileDescriptor
        Thread.detachNewThread { [weak self] in
            let r = LineReader(o.fileHandleForReading.fileDescriptor)
            while let l = r.next() {
                let m = parseObj(l)
                if let self, let live = self.live, self.current(p) { if let m { live.heard(m) } else { live.lost() } }
                if let m { self?.receive(m) }
            }
            withExtendedLifetime(o) {}
            self?.exited(p)
        }
        scheduleIdleExit(p)
        return true
    }

    private func scheduleIdleExit(_ p: Process) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { [weak self] in
            guard let self, p.isRunning else { return }
            self.lock.lock()
            let idle = self.handler == nil && nowMs() - self.lastUse > Self.idleSeconds * 1000
            self.lock.unlock()
            if idle { p.terminate() } else { self.scheduleIdleExit(p) }
        }
    }

    private func finish(_ e: Agent.Event) {
        lock.lock(); let h = handler, f = finished; handler = nil; finished = nil; lastUse = nowMs(); lock.unlock()
        if h != nil { live?.over() }
        h?(e); f?()
    }

    private func exited(_ p: Process) {
        lock.lock(); let current = proc === p; if current { proc = nil; stdinPipe = nil; input = -1 }; lock.unlock()
        if current { live?.ended(); finish(.failed("Claude Code stopped. Ask again to restart it.")) }
    }

    private func receive(_ m: [String: Any]) {
        lock.lock(); let h = handler; lock.unlock()
        switch m["type"] as? String {
        case "stream_event":
            guard let e = m["event"] as? [String: Any] else { return }
            if e["type"] as? String == "content_block_delta", let t = (e["delta"] as? [String: Any])?["text"] as? String { h?(.text(t)) }
        case "assistant":
            for b in (m["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] where b["type"] as? String == "tool_use" {
                h?(.text("\n"))
                h?(.step(Agent.describe((b["name"] as? String ?? "").replacingOccurrences(of: "mcp__perch__", with: ""), b["input"] as? [String: Any] ?? [:])))
            }
        case "user" where m["isReplay"] as? Bool == true:
            lock.lock(); waiting = max(0, waiting - 1); lock.unlock()
        case "result":
            let bad = m["is_error"] as? Bool ?? false
            lock.lock(); let more = waiting > 0, stopped = stopping; stopping = false; ending = !more; lock.unlock()
            let closing = m["terminal_reason"] as? String == "hook_stopped" ? live?.closed(told: !more && !stopped) : nil
            if more { h?(.text("\n")); return }          // something said meanwhile comes next
            if let closing { if !stopped { h?(.text(closing)) }; finish(stopped ? .failed("Stopped.") : .done); return }
            if bad && stopped { finish(.failed("Stopped.")); return }
            finish(bad ? .failed(m["result"] as? String ?? "Claude Code could not finish (\(m["subtype"] as? String ?? "error")).") : .done)
        default: break
        }
    }

    @discardableResult func say(_ ask: Ask) -> Bool {
        lock.lock(); let fd = input; if live?.on == true && (handler == nil || ending) { lock.unlock(); return false }; if fd >= 0 { waiting += 1; lastUse = nowMs() }; lock.unlock()
        if fd >= 0 { _ = Sock.send(fd, Self.message(live?.adding(ask, new: false) ?? ask)) }
        return true
    }
    func interrupt() {
        live?.halt()
        lock.lock(); let fd = input, busy = handler != nil; if busy { stopping = true }; lock.unlock()
        if busy && fd >= 0 { _ = Sock.send(fd, ["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]]) }
    }
    private static func message(_ a: Ask) -> [String: Any] { ["type": "user", "message": ["role": "user", "content": Agent.userContent(a)]] }

    func send(_ ask: Ask, emit: @escaping (Agent.Event) -> Void) async {
        let ask = live?.adding(ask, new: true) ?? ask
        await withTaskCancellationHandler {
            await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
                lock.lock()
                guard start() else { lock.unlock(); emit(.failed("Claude Code is not installed.")); k.resume(); return }
                handler = emit; finished = { k.resume() }; lastUse = nowMs(); waiting = 1; stopping = false; ending = false
                let fd = input
                lock.unlock()
                if !Sock.send(fd, Self.message(ask)) { finish(.failed("Claude Code stopped. Ask again to restart it.")) }
                if Task.isCancelled { reset() }
            }
        } onCancel: { reset() }
    }

    /// Ends the process, and with it whatever it was doing and the conversation.
    func reset() {
        lock.lock(); let p = proc; proc = nil; stdinPipe = nil; input = -1; lock.unlock()
        live?.ended()
        p?.terminate()
        finish(.failed("Stopped."))
    }
}
