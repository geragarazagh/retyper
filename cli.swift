// Command line interface for Retyper: fix wrong-layout text with Retyper's measured detector, manage Exceptions.txt, and check status.
// Run as retyper-cli (symlink to Retyper.app/Contents/MacOS/Retyper) or as Retyper with subcommands:
//
//   retyper-cli fix [--from en|ru|uk] [--to en|ru|uk] [TEXT... | -]
//   retyper-cli exceptions list [--json]
//   retyper-cli exceptions add WORD...
//   retyper-cli exceptions remove WORD...
//   retyper-cli status [--json]
//   retyper-cli --version | --help

import AppKit
import ApplicationServices

private let retyperCliName = "retyper-cli"

private let rtAppBundle: Bundle = {
    // executableURL, not argv[0]: run by name from PATH (the Homebrew symlink) argv[0] is the bare name, and the bundle
    // three levels above it is the current folder's, not the app's (measured 2026-11-23: version 0, settings unread).
    let real = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
    let appURL = real.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return Bundle(url: appURL) ?? .main
}()

private func retyperAnswersForItself() -> Bool {
    typealias Lookup = @convention(c) (pid_t) -> pid_t
    let me = getpid()
    if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") {
        let r = unsafeBitCast(f, to: Lookup.self)(me)
        if r > 0 { return r == me }
    }
    return getppid() == 1
}

private func rtFail(_ s: String) -> Never {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    exit(1)
}

private func rtJSON(_ obj: Any) -> Never {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
          let text = String(data: data, encoding: .utf8) else { rtFail("Could not encode JSON.") }
    print(text)
    exit(0)
}

private func rtRunning() -> Bool {
    guard let id = rtAppBundle.bundleIdentifier else { return false }
    return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0.processIdentifier != getpid() }
}

private func layoutKeys(_ word: String, in layout: Int, of d: Detector) -> [Key]? {
    let keys = d.keys(of: word[...], in: layout)
    return keys.contains(nil) ? nil : keys.compactMap { $0 }
}

@MainActor private func runFix(_ args: [String], usage: String) -> Never {
    var fromLang: String? = nil, toLang: String? = nil
    var textParts: [String] = []
    var i = 0, literal = false   // literal: after --, a lone «-» is text too
    while i < args.count {
        switch args[i] {
        case "--from":
            guard i + 1 < args.count else { rtFail(usage) }
            fromLang = args[i + 1]; i += 2
        case "--to":
            guard i + 1 < args.count else { rtFail(usage) }
            toLang = args[i + 1]; i += 2
        case "--":   // what follows is text, whatever it looks like
            textParts += args[(i + 1)...]; i = args.count; literal = true
        case let a where a.hasPrefix("--") && a.dropFirst(2).first?.isLetter == true:
            rtFail("Unknown flag \(a) (put -- before a text that begins with it).\n\(usage)")
        default:
            textParts.append(args[i]); i += 1
        }
    }
    for l in [fromLang, toLang].compactMap({ $0 }) where !["en", "ru", "uk"].contains(l) { rtFail("No such language: \(l). Use en, ru or uk.") }
    if toLang != nil && fromLang == nil { rtFail("--to needs --from: which layout was the text typed in?") }
    let input: String
    let piped = textParts.isEmpty || textParts == ["-"] && !literal
    if piped {
        guard let s = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) else { rtFail("The input is not UTF-8 text.") }
        input = s
    } else {
        input = textParts.joined(separator: " ")
    }

    guard let dataDir = rtAppBundle.resourceURL?.appendingPathComponent("data") else { rtFail("Language data missing from bundle.") }
    var models: [String: LangModel] = [:]
    for l in ["en", "ru", "uk"] { models[l] = LangModel(lang: l, dir: dataDir) }
    var opt = Options(); opt.autoCyrillicPair = true
    let detector = Detector(layoutIDs: Core.enabledLayoutIDs(), dataDir: dataDir, options: opt, shared: models)
    guard !detector.layouts.isEmpty else { rtFail("No keyboard layouts found.") }

    for l in [fromLang, toLang].compactMap({ $0 }) where !detector.layouts.contains(where: { $0.lang == l }) {
        rtFail("No keyboard layout for \(l) is switched on in System Settings > Keyboard.")
    }

    // Direct conversion when --from and --to are both specified.
    if let fl = fromLang, let tl = toLang {
        guard let fIdx = detector.layouts.firstIndex(where: { $0.lang == fl }),
              let tIdx = detector.layouts.firstIndex(where: { $0.lang == tl }) else {
            rtFail("Layout not installed for --from \(fl) or --to \(tl).")
        }
        let out = detector.convert(input, fIdx, tIdx)
        print(out, terminator: piped ? "" : "\n")
        exit(0)
    }

    // Automatic word-by-word fix preserving whitespace, respecting Exceptions.txt.
    var exc = Exceptions()
    var ctx = Detector.Context()
    var tokens: [(isSpace: Bool, text: String)] = []
    var cur = "", inSpace = false
    for ch in input {
        let sp = ch.isWhitespace
        if cur.isEmpty { inSpace = sp; cur.append(ch) }
        else if sp == inSpace { cur.append(ch) }
        else { tokens.append((inSpace, cur)); inSpace = sp; cur = String(ch) }
    }
    if !cur.isEmpty { tokens.append((inSpace, cur)) }

    var wordIdxHistory: [Int] = []
    var lastLayout: Int? = nil
    for idx in tokens.indices {
        if tokens[idx].isSpace {
            if tokens[idx].text.contains(where: { $0.isNewline || $0 == "\t" }) { ctx.prevRun = []; wordIdxHistory = []; lastLayout = nil }
            continue
        }
        let word = tokens[idx].text
        if exc.contains(word) { ctx.prevScreen = word; ctx.prevRun = []; wordIdxHistory = []; continue }
        // Pick the layout that can type this word (preferring --from if given, else matching script).
        var typedIdx: Int? = nil
        var keys: [Key]? = nil
        if let fl = fromLang, let i = detector.layouts.firstIndex(where: { $0.lang == fl }), let ks = layoutKeys(word, in: i, of: detector) {
            typedIdx = i; keys = ks
        } else {
            let hasCyr = word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
            let ordered = detector.layouts.indices.sorted { a, b in
                let ma = (detector.layouts[a].script == (hasCyr ? .cyrillic : .latin)) ? 0 : 1
                let mb = (detector.layouts[b].script == (hasCyr ? .cyrillic : .latin)) ? 0 : 1
                return ma < mb
            }
            for i in ordered {
                if let ks = layoutKeys(word, in: i, of: detector) { typedIdx = i; keys = ks; break }
            }
        }
        guard let t = typedIdx, let ks = keys else {
            ctx.prevScreen = word; ctx.prevRun = []; wordIdxHistory = []; lastLayout = nil
            continue
        }
        let bare = detector.bare(ks), plain = detector.layouts[t].read(bare)
        if exc.has(plain) || exc.has(detector.trimmed(ks, in: t)) { ctx.prevScreen = word; ctx.prevRun = []; wordIdxHistory = []; continue }   // «yt!» for «yt»
        if lastLayout != nil && lastLayout != t { ctx.prevRun = []; wordIdxHistory = [] }
        lastLayout = t

        // «пРИВЕТ»: Caps Lock left on, as the app sees it (caps.swift). In a text it shows as the case of each letter turned over.
        let turned = ks.map { k in Key(k.code, detector.layouts[t].read(k).contains(where: \.isLetter) ? !k.shift : k.shift, true) }
        // Not from Latin to Latin: whether Caps Lock was on a finished text does not say, and «iOS» or «eBAY» is meant. Nor
        // capitals with no vowel among them: «мРНК» is an abbreviation, though «мрнк» stands in the word list.
        if let slip = detector.capsSlip(turned, typed: t, ctx), detector.layouts[slip.target].script == .cyrillic || detector.layouts[t].script == .cyrillic,
           detector.layouts[slip.target].read(slip.keys).lowercased().contains(where: { "аеёиоуыэюяіїєaeiouy".contains($0) }) {
            tokens[idx].text = detector.layouts[slip.target].read(slip.keys)
            ctx.prevScreen = tokens[idx].text; ctx.prevRun = []; wordIdxHistory = []; lastLayout = slip.target
            if detector.layouts[slip.target].script == .cyrillic { ctx.lastCyrillic = slip.target }
            continue
        }

        var verdict = detector.decide(ks, typed: t, ctx, cyrillicPair: false)
        // The app's own order (core.swift, boundary): Latin ↔ Cyrillic, Russian ↔ Ukrainian, then the words learned.
        var wrong = false
        if case .wrong = verdict { wrong = true }
        if !wrong { verdict = detector.decide(ks, typed: t, ctx, cyrillicPair: true); if case .wrong = verdict { wrong = true } }
        if !wrong, let w = exc.written(plain), Learned.fits(after: ctx.prevScreen, typedIn: detector.layouts[t].script),
           let to = detector.layouts.indices.first(where: { $0 != t && Learned.norm(detector.layouts[$0].read(bare)) == w }) { verdict = .wrong(target: to, back: 0) }
        switch verdict {
        case .wrong(let target, let back):
            let fixed = detector.layouts[target].read(ks)
            tokens[idx].text = fixed
            if back > 0 {
                let n = min(back, min(ctx.prevRun.count, wordIdxHistory.count))
                for k in 0..<n {
                    let prevTokIdx = wordIdxHistory[wordIdxHistory.count - 1 - k]
                    let prevKeys = ctx.prevRun[ctx.prevRun.count - 1 - k]
                    tokens[prevTokIdx].text = detector.layouts[target].read(prevKeys)
                }
            }
            ctx.prevScreen = fixed
            if detector.layouts[target].script == .cyrillic { ctx.lastCyrillic = target }
            ctx.prevRun = []; wordIdxHistory = []; lastLayout = target
        case .unsure:
            ctx.prevScreen = word
            ctx.prevRun.append(ks); wordIdxHistory.append(idx)
        case .right:
            ctx.prevScreen = word
            if detector.layouts[t].script == .cyrillic { ctx.lastCyrillic = t }
            ctx.prevRun.append(ks); wordIdxHistory.append(idx)   // «d 5 vfhnf»: the number rides along, as in the app
        }
    }
    let result = tokens.map(\.text).joined()
    print(result, terminator: piped ? "" : "\n")
    exit(0)
}

@MainActor private func runExceptions(_ args: [String], usage: String) -> Never {
    guard let sub = args.first else { rtFail(usage) }
    let tail = Array(args.dropFirst())
    var exc = Exceptions()
    switch sub {
    case "list":
        let json = tail == ["--json"]
        guard tail.isEmpty || json else { rtFail(usage) }
        let list = exc.list
        if json { rtJSON(list) }
        for w in list { print(w) }
        exit(0)
    case "add":
        guard !tail.isEmpty else { rtFail(usage) }
        if Exceptions.unreadable { rtFail("\(Exceptions.file.path) can't be read as UTF-8 text; left as it is.") }
        var cur = exc.list
        var added: [String] = []
        for raw in tail where Exceptions.entries(raw).isEmpty && !Exceptions.norm(raw).isEmpty { rtFail("Not a pair to learn: \(raw). Two letters at least on both sides, like «jr → ок».") }
        for w in tail.flatMap(Exceptions.entries) {
            guard !w.isEmpty else { continue }
            if !cur.map(Exceptions.norm).contains(w) { cur.append(w); added.append(w) }
        }
        guard exc.save(cur) else { rtFail("\(Exceptions.file.path) could not be written; nothing was added.") }
        print(added.isEmpty ? "Already in exceptions." : "Added: \(added.joined(separator: ", "))")
        exit(0)
    case "remove":
        guard !tail.isEmpty else { rtFail(usage) }
        if Exceptions.unreadable { rtFail("\(Exceptions.file.path) can't be read as UTF-8 text; left as it is.") }
        let drop = Set(tail.map(Exceptions.norm) + tail.flatMap(Exceptions.entries))
        let before = exc.list
        // A learned word («jr → ок») goes by its line or by either of its two words.
        let after = before.filter { w in
            if drop.contains(Exceptions.norm(w)) { return false }
            guard let l = Learned(line: w) else { return true }
            return !drop.contains(l.typed) && !drop.contains(l.written) && !tail.contains { Learned(line: $0) == l }
        }
        guard exc.save(after) else { rtFail("\(Exceptions.file.path) could not be written; nothing was removed.") }
        let n = before.count - after.count
        print(n == 0 ? "None removed." : "Removed \(n) \(n == 1 ? "word" : "words").")
        exit(0)
    default:
        rtFail(usage)
    }
}

@MainActor private func runStatus(_ args: [String], usage: String) -> Never {
    let json = args == ["--json"]
    guard args.isEmpty || json else { rtFail(usage) }
    let version = rtAppBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    let running = rtRunning()
    // The grant of the terminal running this command, not Retyper's: macOS credits a child of a terminal to the terminal
    // (its responsible process), and the running app has no control channel to ask. Said so in the name and the text, so an
    // agent never reads "yes" as "the app can type" (2026-11-24: the key was called accessibility).
    let access = AXIsProcessTrusted()
    let layouts = Core.enabledLayoutIDs()
    let exc = Exceptions().list
    if json {
        rtJSON([
            "version": version,
            "running": running,
            "terminalAccessibility": access,
            "layouts": layouts,
            "exceptionsCount": exc.count,
            "exceptionsFile": Exceptions.file.path,
        ])
    }
    print("version: \(version)")
    print("running: \(running ? "yes" : "no")")
    print("terminalAccessibility: \(access ? "yes" : "no") (this terminal's grant, not Retyper's; Retyper's is in System Settings > Privacy & Security > Accessibility, on macOS 27 «Device Control and Data Access»)")
    print("layouts: \(layouts.joined(separator: ", "))")
    print("exceptions: \(exc.count) (\(Exceptions.file.path))")
    exit(0)
}

@MainActor func runRetyperCLI(_ rawArgs: [String]) -> Bool {
    let exe = rtAppBundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String ?? "Retyper"
    let named = URL(fileURLWithPath: rawArgs[0]).lastPathComponent != exe
    let rest = Array(rawArgs.dropFirst())
    let usage = """
    Usage: \(retyperCliName) fix [--from en|ru|uk] [--to en|ru|uk] [TEXT... | -]
           \(retyperCliName) exceptions list [--json]
           \(retyperCliName) exceptions add WORD...
           \(retyperCliName) exceptions remove WORD...
           \(retyperCliName) status [--json]
           \(retyperCliName) --version | --help
    """
    let guiFlags: Set<String> = ["--login", "--background", "--shot", "--exceptions", "--dark", "--light"]
    guard let cmd = rest.first else {
        if named { print(usage); exit(0) }
        return false
    }
    switch cmd {
    case "--help", "-h":
        print(usage); exit(0)
    case "--version", "-V":
        let v = rtAppBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let n = rtAppBundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Retyper"
        print("\(n) \(v)"); exit(0)
    case "fix", "exceptions", "status":
        break
    default:
        // macOS passes the app only flags: a word is a mistyped command, also through the app's full path.
        if named || !cmd.hasPrefix("-") || (cmd.hasPrefix("--") && !guiFlags.contains(cmd)) { rtFail(usage) }
        return false
    }
    if retyperAnswersForItself() {
        rtFail("\(retyperCliName) runs from a terminal or script, not launched as an app or launchd job.")
    }
    let tail = Array(rest.dropFirst())
    switch cmd {
    case "fix": runFix(tail, usage: usage)
    case "exceptions": runExceptions(tail, usage: usage)
    case "status": runStatus(tail, usage: usage)
    default: rtFail(usage)
    }
}
