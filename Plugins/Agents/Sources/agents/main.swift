import AgentsCore
import Foundation

// Agents — a resident uDeck plugin. uDeck starts it, writes events to its stdin
// (one JSON object per line) and draws whatever card it prints. It runs until
// uDeck closes its stdin.

// `agents keep …`: a keeper of one `claude` (`Keeper`), not the plugin.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "keep" {
    Keeper.main(Array(CommandLine.arguments.dropFirst(2)))
}

// `agents mcp --socket <path>`: uDeck's MCP server in a session (`UDeckMCP`),
// started by the session's `claude`, not the plugin.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "mcp" {
    UDeckMCP.main(Array(CommandLine.arguments.dropFirst(2)))
}

// `agents hook --socket <path>`: the reminder to say what the model does
// (`UDeckMCP.hookMain`), run by the session's `claude` after each step.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "hook" {
    UDeckMCP.hookMain(Array(CommandLine.arguments.dropFirst(2)))
}

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)

let home = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir), isDirectory: true)

@MainActor
func run() async {
    let app = AgentsApp(home: home) { line in
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
    app.keeperExecutable = Bundle.main.executableURL?.resolvingSymlinksInPath()
    // Folders of one account made one, losing nothing (Q255).
    app.mergeAccounts()
    app.startMCP()
    // Every account's sign-in, every hour (Q254) — by the plugin, not by the
    // tests' apps, which would start a run of `claude` each.
    app.watchSignIns()
    app.watchListeners()
    app.render()
    // Each open chat in a group by what it is for (Q276 «1», Q281): once the
    // chats are back, Haiku sorts them all at once, the first time; then it
    // places the ones nobody has placed. No whole answer: asked again later.
    Task { @MainActor in
        for wait in [30, 600, 3600] {
            try? await Task.sleep(for: .seconds(wait))
            if await app.sortIntoGroups() { break }
        }
    }
    // Stopped by uDeck's helper — SIGTERM, an update of uDeck — every session
    // is closed first: before, this process died at once and each `claude` it
    // ran lived on alone (11-27).
    signal(SIGTERM, SIG_IGN)
    signal(SIGHUP, SIG_IGN)
    let stops = [SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler {
            Task { @MainActor in
                await app.closeAll()
                exit(0)
            }
        }
        source.resume()
        return source
    }
    defer { stops.forEach { $0.cancel() } }
    // The conversation changes on its own (streaming, a question arriving):
    // the card is looked at five times a second and written when it changed.
    let ticker = Task { @MainActor in
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
            app.render()
        }
    }
    do {
        for try await line in FileHandle.standardInput.bytes.lines {
            await app.handle(line)
        }
    } catch {}
    ticker.cancel()
    // Stopped by uDeck — an update, most often: all at once and briefly, as
    // on SIGTERM. Five seconds for each CLI held an update that long (11-27).
    await app.closeAll()
}

await run()
