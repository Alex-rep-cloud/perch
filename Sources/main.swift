import AppKit

signal(SIGPIPE, SIG_IGN)     // a closed pipe is an error to handle, not a reason to quit
setvbuf(stdout, nil, _IOLBF, 0)
let argv = CommandLine.arguments
switch argv.dropFirst().first {
case "mcp":
    MCP.run(socket: argv.count > 3 && argv[2] == "--socket" ? argv[3] : Server.defaultPath, live: argv.contains("--live"), panel: argv.contains("--panel"))
case "selftest":
    SelfTest.run(argv.count > 2 ? argv[2] : "ui")
default:
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
