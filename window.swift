// The app's whole interface: one small window of a fixed size, the same as in the hot key apps (#HEX, OCR) without
// the shortcut rows: icon, name, version, Check for Updates…, the app's own row if it has one, Open at Login, links, Quit. Opening the
// app shows it, closing it leaves the app working in the background, with nothing in the Dock or the menu bar.
// The same file is used by every background app with no hot key of its own.

import AppKit
import ServiceManagement

// Open at Login is a launchd agent (Contents/Library/LaunchAgents in the bundle) that passes --login:
// an app started as a login item can't otherwise tell that from being opened by hand, and only the
// second should show the window. The agent's copy only starts the app through `open` and exits,
// because launchd kills what it started when the agent is unregistered, and that would take the
// running app down with the switch.
func startInBackgroundIfAtLogin() {
    guard Array(CommandLine.arguments.dropFirst()) == ["--login"] else { return }   // exactly what the LaunchAgent passes: `retyper-cli fix --login` must not start the app instead
    let me = ProcessInfo.processInfo.processIdentifier
    // At login macOS may still be too busy to open anything: asked again, since nobody would see that the app is missing.
    for i in 0..<5 {
        if i > 0 { sleep(2) }
        // Opened meanwhile by somebody else: another `open` would only bring up its window.
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: { $0.processIdentifier != me }) { exit(0) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-g", Bundle.main.bundlePath, "--args", "--background"]
        if (try? p.run()) != nil { p.waitUntilExit(); if p.terminationStatus == 0 { exit(0) } }
    }
    exit(1)
}

// A second copy (the binary run by its path, the app in another folder) would fix every word a second time: it has the running
// one show its window and exits. Whether a window came up is looked at, not guessed from its files: the CLI edition has
// none, a copy whose bundle was moved can't be opened, a hung one shows nothing. Such a copy is quit and this one goes on.
func handOverToRunningCopy() {
    // An app opened as one is launchd's child; a command run in a terminal is the shell's.
    func launched(_ pid: pid_t) -> Bool {
        var i = proc_bsdinfo()
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 && i.pbi_ppid == 1
    }
    let me = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        .filter { $0.processIdentifier != me && !$0.isTerminated && kill($0.processIdentifier, 0) == 0 && launched($0.processIdentifier) }
    guard !others.isEmpty else { return }
    if CommandLine.arguments.contains("--background") { exit(0) }   // nobody opened it: the one that runs is enough
    let mine = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    func shows(_ pid: pid_t) -> Bool {   // an ordinary window on screen; owner and layer need no permission
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
    }
    for running in others {
        // An older one is not shown to somebody who has just opened the newer.
        let its = running.bundleURL.flatMap { Bundle(url: $0) }?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? mine
        if let path = running.bundleURL?.path, mine.compare(its, options: .numeric) != .orderedDescending {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = [path]
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil {
                p.waitUntilExit()
                for _ in 0..<30 where p.terminationStatus == 0 { if shows(running.processIdentifier) { exit(0) }; usleep(100_000) }
            }
        }
        running.terminate()
        for _ in 0..<50 where kill(running.processIdentifier, 0) == 0 { usleep(100_000) }
        if kill(running.processIdentifier, 0) == 0 { running.forceTerminate() }
        for _ in 0..<20 where kill(running.processIdentifier, 0) == 0 { usleep(100_000) }
    }
}

// The interface is in English only (2026-11-15; ru and uk from 2026-11-08 to then): L() returns its English key.
// Wording of macOS's own terms (Open at Login, Quit, Privacy & Security) is copied from its .loctable files.
func L(_ s: String) -> String { NSLocalizedString(s, comment: "") }

func report(_ title: String, _ details: String) {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = title
    let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 120))
    field.string = details; field.isEditable = false; field.isSelectable = true
    field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    let scroll = NSScrollView(frame: field.frame); scroll.documentView = field; scroll.hasVerticalScroller = true
    a.accessoryView = scroll
    a.addButton(withTitle: "OK")
    a.addButton(withTitle: L("Copy"))
    if a.runModal() == .alertSecondButtonReturn {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString("\(title)\n\(details)", forType: .string)
    }
}

// The app's own icon, as Finder shows it now: on macOS 26+ the icon follows the theme (Assets.car), so it is fetched
// again whenever the window's appearance changes; NSApp.applicationIconImage keeps the one from launch.
final class AppIconView: NSImageView {
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }
    // NSWorkspace gives the icon at 32 pt and an image view never enlarges it by itself (seen at a third of the frame).
    private func refresh() {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.size = bounds.size
        imageScaling = .scaleProportionallyUpOrDown
        image = icon
    }
}

/// A menu nobody sees (an app without a Dock icon has no menu bar): it carries ⌘X, ⌘C, ⌘V, ⌘A, ⌘Z for a text field, ⌘W and ⌘Q,
/// and AppKit finds them in every keyboard layout.
@MainActor func hiddenMenu() -> NSMenu {
    let main = NSMenu()
    func add(_ title: String, _ items: [(String, Selector, String)]) {
        let m = NSMenu(title: title), top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        for (t, a, k) in items { m.addItem(withTitle: t, action: a, keyEquivalent: k) }
        top.submenu = m; main.addItem(top)
    }
    add("App", [("Quit", #selector(NSApplication.terminate(_:)), "q")])
    add("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut(_:)), "x"),
                 ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
    add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
    return main
}

@MainActor final class AppWindow: NSObject, NSWindowDelegate {
    let name: String
    let github: String
    let extra: NSView?       // an app's own row, between the version and Open at Login
    let panel: NSPanel
    let loginSwitch = NSSwitch()
    private let loginQueue = DispatchQueue(label: "login", qos: .userInitiated)
    private var loginClicks = 0   // a status read begun before a click is stale
    var onShow: (() -> Void)?
    var onClose: (() -> Void)?
    // The monitor's token is kept: thrown away, AppKit's observer is unreachable and `leaks` reports it (stress matrix
    // 2026-11-27). The window lives as long as the app, so it is never removed.
    private var keyMonitor: Any?

    init(name: String, github: String, extra: NSView? = nil) {
        self.name = name
        self.github = github
        self.extra = extra
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 260 + (extra?.frame.height ?? 0)),
                        styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        build()
        _ = Updates.shared   // starts the daily check
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.panel else { return e }
            let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
            if e.keyCode == 53 && f.isEmpty { self.panel.performClose(nil); return nil }   // ⌘W, ⌘Q: hiddenMenu()
            return e
        }
        // Open at Login stays off until a person turns it on: an app adds nothing to their login items by itself.
        // The switch is in this window, which the first launch shows.
        let d = UserDefaults.standard
        let first = !d.bool(forKey: "launched")
        if first { d.set(true, forKey: "launched") }
        if first || !CommandLine.arguments.contains("--background") { show() }
    }

    func build() {
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.title = name   // for VoiceOver; the window itself shows the name under the icon
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        let v = panel.contentView!
        let W: CGFloat = 340, M: CGFloat = 20
        let up = extra?.frame.height ?? 0
        // Rows go 34 pt apart, #HEX's own pitch between its two shortcut rows; the app's row sits one pitch above Open at
        // Login (label 59 -> 93), and everything above moves up by the row, so the version keeps its 19 pt to the top row.
        if let extra { extra.frame.origin = NSPoint(x: 0, y: 84); v.addSubview(extra) }

        func text(_ s: String, _ font: NSFont, _ color: NSColor, _ frame: NSRect, _ align: NSTextAlignment) {
            let l = NSTextField(labelWithString: s)
            l.font = font; l.textColor = color; l.alignment = align; l.frame = frame
            v.addSubview(l)
        }
        // Icon, name, version and Check for Updates… keep #HEX's spacing: the button 32 pt under the version.
        let icon = AppIconView(frame: NSRect(x: (W - 64) / 2, y: 170 + up, width: 64, height: 64))
        icon.setAccessibilityElement(false)
        v.addSubview(icon)
        text(name, .boldSystemFont(ofSize: 15), .labelColor, NSRect(x: M, y: 144 + up, width: W - 2 * M, height: 20), .center)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        text(version, .systemFont(ofSize: 11), .secondaryLabelColor, NSRect(x: M, y: 128 + up, width: W - 2 * M, height: 14), .center)
        let updates = NSButton(title: L("Check for Updates…"), target: Updates.shared, action: #selector(Updates.check))
        updates.bezelStyle = .rounded
        updates.controlSize = .small
        updates.font = .systemFont(ofSize: 11)
        updates.sizeToFit()
        updates.frame.origin = NSPoint(x: (W - updates.frame.width) / 2, y: 96 + up)
        v.addSubview(updates)

        text(L("Open at Login"), .systemFont(ofSize: 13), .labelColor, NSRect(x: M, y: 59, width: 236, height: 18), .left)
        loginSwitch.controlSize = .small
        loginSwitch.sizeToFit()
        loginSwitch.frame.origin = NSPoint(x: W - M - loginSwitch.frame.width + 5, y: 58)   // the switch draws 5 pt inside its frame
        loginSwitch.target = self; loginSwitch.action = #selector(loginChanged)
        loginSwitch.setAccessibilityLabel(L("Open at Login"))
        v.addSubview(loginSwitch)

        var x = M
        for (label, url) in [(L("Herman Harazha"), "https://geragaraza.com"), (L("GitHub"), github)] {
            let b = NSButton(title: label, target: self, action: #selector(openLink(_:)))
            b.isBordered = false
            b.attributedTitle = NSAttributedString(string: label, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.linkColor])
            b.toolTip = url
            b.setAccessibilityRole(.link)
            b.sizeToFit()
            b.frame.origin = NSPoint(x: x, y: 20)
            v.addSubview(b)
            x += b.frame.width + 12
        }
        // A background app with no menu has no other way to be stopped.
        let quit = NSButton(title: L("Quit"), target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quit.bezelStyle = .rounded
        quit.controlSize = .small
        quit.font = .systemFont(ofSize: 11)
        quit.sizeToFit()
        quit.frame.origin = NSPoint(x: W - M - quit.frame.width, y: 16)
        v.addSubview(quit)
    }

    func show() {
        refreshLogin()
        onShow?()
        if !panel.isVisible { panel.center() }
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)   // no control is marked until Tab is pressed
        NSApp.activate(ignoringOtherApps: true)
        Updates.shared.appOpened()
    }

    /// With only a hidden panel left this app stayed frontmost, and typing went nowhere until a click (measured on HoldQ's
    /// same window, 13 and 27, 2026-12-17). The Exceptions window, an alert or Sparkle's window keeps it.
    func windowWillClose(_ n: Notification) {
        onClose?()
        if !NSApp.windows.contains(where: { $0.isVisible && $0 !== panel && $0.styleMask.contains(.titled) }) { NSApp.hide(nil) }
    }
    func windowDidBecomeKey(_ n: Notification) { refreshLogin(); onShow?() }

    /// `status` is a synchronous XPC call to smd: on the main thread it stalled the window 1.1 s (38 s under ASan) on a
    /// test machine each time it became key (stress matrix 2026-11-27). Asked off the main thread, the switch set after.
    func refreshLogin() {
        let plist = "\(Bundle.main.bundleIdentifier ?? "").login.plist", clicks = loginClicks
        loginQueue.async { [weak self] in
            let on = SMAppService.agent(plistName: plist).status == .enabled
            DispatchQueue.main.async { if let self, self.loginClicks == clicks { self.loginSwitch.state = on ? .on : .off } }
        }
    }

    @objc func openLink(_ b: NSButton) {
        if let s = b.toolTip, let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }

    /// Off the main thread like the status: register and unregister are calls to the same smd, and every key waits on main.
    /// When macOS wants the person's approval, its own list in System Settings opens, where that is given.
    @objc func loginChanged() {
        loginClicks += 1
        let clicks = loginClicks, want = loginSwitch.state == .on, plist = "\(Bundle.main.bundleIdentifier ?? "").login.plist"
        loginQueue.async { [weak self] in
            let login = SMAppService.agent(plistName: plist)
            var failure: String?
            do {
                if !want { try login.unregister() } else if login.status != .requiresApproval { try login.register() }
            } catch { failure = "\(error.localizedDescription)\n\n\(error)" }   // the second for a report
            let status = login.status
            DispatchQueue.main.async {
                guard let self, self.loginClicks == clicks else { return }
                self.loginSwitch.state = status == .enabled ? .on : .off
                if want && status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                else if let failure { report("\(self.name): \(L("Open at Login"))", failure) }
            }
        }
    }
}
