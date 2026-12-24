// The app: one small window set once (Open at Login, Exceptions), nothing in the Dock or the menu bar; the work is core.swift.
// The only permission is Accessibility (macOS 27: «Device Control and Data Access»), for the event tap and for posting
// the retyped keys. No network except Sparkle's daily look at the update feed; no logs; the one file kept is Exceptions.txt.

import AppKit
import ApplicationServices
import Carbon.HIToolbox

startInBackgroundIfAtLogin()
if CommandLine.arguments.dropFirst() == ["--has-access"] { exit(AXIsProcessTrusted() ? 0 : 1) }   // access.swift; before the commands, which refuse it
_ = MainActor.assumeIsolated { runRetyperCLI(CommandLine.arguments) }

handOverToRunningCopy()

private var tapPort: CFMachPort?
private weak var tapCore: Core?

@MainActor func startTap(_ core: Core) -> Bool {
    tapCore = core
    let mask = [CGEventType.keyDown, .flagsChanged, .scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { proxy, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Switched off for being slow, or because the permission is gone: made anew, which only works with it. Keys
            // pressed meanwhile are missing from the word, and a fix would delete the wrong letters.
            MainActor.assumeIsolated { tapCore?.reset("tap switched off"); onMain { (NSApp.delegate as? App)?.remakeTap() } }
            return Unmanaged.passUnretained(event)
        }
        // The callback runs on the main run loop, where the tap was added.
        // nil from handle swallows the key; `tapCore?.handle(...) ?? pass` would have passed it anyway.
        return MainActor.assumeIsolated {
            guard let core = tapCore else { return Unmanaged.passUnretained(event) }
            return core.handle(type, event, proxy)
        }
    }, userInfo: nil) else { return false }
    tapPort = port
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    return true
}

@MainActor func stopTap() {
    guard let port = tapPort else { return }
    tapPort = nil
    CFMachPortInvalidate(port)   // takes its run loop source with it; a tapEnable(false) would be told to the callback
}

@MainActor final class App: NSObject, NSApplicationDelegate {
    var core: Core!
    var window: AppWindow?
    let exceptionsWindow = ExceptionsWindow()
    var tapOn = false { didSet { keyRow?.listening = tapOn } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let data = Bundle.main.resourceURL!.appendingPathComponent("data")
        core = Core(dataDir: data)
        window = AppWindow(name: Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Retyper",
                           github: Bundle.main.object(forInfoDictionaryKey: "GitHubURL") as? String ?? "https://github.com/geragarazagh",
                           extra: rows())
        window?.onShow = { [weak self] in self?.askAccess(); self?.keyRow?.note() }
        Access.shared.windowShown = { [weak self] in self?.window?.panel.isVisible == true }
        // A key being recorded swallows plain keys everywhere: recording ends with the window (and on an app switch).
        window?.onClose = { [weak self] in self?.core.stopRecording() }
        // And when the keyboard leaves the window: a click into the app already in front changes no app.
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window?.panel, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.core.stopRecording() }
        }
        #if TRACE
        // --shot <file>: the window drawn off screen and written as a picture, then quit (pictures of every window
        // without anything on the screen). --exceptions picks that window.
        if let i = CommandLine.arguments.firstIndex(of: "--shot"), i + 1 < CommandLine.arguments.count {
            let out = CommandLine.arguments[i + 1]
            let panel: NSWindow = CommandLine.arguments.contains("--exceptions") ? exceptionsWindow.panel : window!.panel
            if panel === exceptionsWindow.panel { exceptionsWindow.exceptions.reload(); exceptionsWindow.field.objectValue = ["yt", "j,y", "sysctl"]; exceptionsWindow.fitField() }
            panel.setFrameOrigin(NSPoint(x: -6000, y: -6000)); panel.orderFrontRegardless(); panel.makeFirstResponder(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                let f = unsafeBitCast(dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage"), to: F.self)
                if let img = f(.null, 1 << 3, UInt32(panel.windowNumber), 1 | 8)?.takeRetainedValue() {
                    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil)!
                    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
                }
                exit(0)
            }
            return
        }
        #endif
        Access.shared.needed = { [weak self] in self?.tapOn == false }
        core.load { [weak self] in self?.tryTap(); self?.keyRow?.note() }

        // Delivered at once: by default a background app gets distributed notifications coalesced, late or never
        // (measured on 26: a ⌥Space switch brought none in 1.5 s, a switch from the menu one after 0.56 s).
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(self, selector: #selector(sourceChanged), name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                       object: nil, suspensionBehavior: .deliverImmediately)
        dn.addObserver(self, selector: #selector(sourcesChanged), name: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
                       object: nil, suspensionBehavior: .deliverImmediately)
        // queue nil: posted on the main thread as it is, while .main is the queue an open alert holds (onMain).
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak self] n in
            let mine = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier == getpid()
            let pid = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { if !mine { self?.core.stopRecording() }; self?.core.appChanged(pid) }
        }
        // A swipe to another full-screen window of the same app: no app comes to the front, the caret is elsewhere.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.core.reset("another Space") }
        }
        // Some app's Accessibility changed, perhaps this one's. The notification comes a moment before the change holds.
        dn.addObserver(self, selector: #selector(accessChanged), name: Access.changed, object: nil, suspensionBehavior: .deliverImmediately)
        if !AXIsProcessTrusted() { askAccess() }
        #if TRACE
        if CommandLine.arguments.contains("--exceptions") { editExceptions() }   // test pictures of that window
        #endif
    }

    @objc func sourceChanged() {
        core.sourceChanged()
    }

    @objc func sourcesChanged() { core.rebuild(); keyRow?.note() }

    // macOS's own question, which leads to Privacy & Security; asked again whenever the window is opened without the grant.
    func askAccess() {
        Access.shared.ask()
        if looks > 0 { tryTap() }
    }

    // Quit, or an update putting itself in, within two seconds of pasted lines: the clipboard is still the person's.
    func applicationWillTerminate(_ n: Notification) { core.giveBack() }

    // Accessibility can be granted at any moment: look every two seconds while the answer is awaited (access.swift), else
    // twice a minute; macOS's news of a change, and the question asked again, bring a look at once.
    private var looks = 0
    func tryTap() {
        guard !tapOn else { return }
        looks += 1
        let n = looks
        if AXIsProcessTrusted() && startTap(core) { tapOn = true; UserDefaults.standard.removeObject(forKey: Access.restarted); keyRow?.note(); return }
        keyRow?.note()
        Access.shared.look()
        onMain(after: Access.shared.expecting ? 2 : 30) { [weak self] in if self?.looks == n { self?.tryTap() } }
    }

    @objc func accessChanged() {
        onMain(after: 0.5) { [weak self] in
            guard let self else { return }
            Access.shared.changedNow()
            if self.tapOn { self.remakeTap() } else if self.looks > 0 { self.tryTap() }   // 0: the language models still load
        }
    }

    func remakeTap() {
        guard tapOn else { return }
        stopTap()
        core.reset("tap made anew")
        tapOn = startTap(core)
        if !tapOn { tryTap(); keyRow?.note() }
    }

    var keyRow: KeyRow?

    // Retype (its key), then Exceptions, above Open at Login.
    func rows() -> NSView {
        let k = KeyRow(core: core); k.listening = AXIsProcessTrusted(); keyRow = k; k.note()
        let e = exceptionsRow()
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: KeyRow.height + e.frame.height))
        e.frame.origin = .zero; k.view.frame.origin = NSPoint(x: 0, y: e.frame.height)
        v.addSubview(e); v.addSubview(k.view)
        return v
    }

    func exceptionsRow() -> NSView {
        let W: CGFloat = 340, M: CGFloat = 20
        let row = NSView(frame: NSRect(x: 0, y: 0, width: W, height: 34))
        let l = NSTextField(labelWithString: L("Exceptions"))
        l.font = .systemFont(ofSize: 13); l.frame = NSRect(x: M, y: 9, width: 180, height: 18)
        row.addSubview(l)
        let b = NSButton(title: L("Edit…"), target: self, action: #selector(editExceptions))
        b.bezelStyle = .rounded; b.controlSize = .small; b.font = .systemFont(ofSize: 11)
        b.setAccessibilityLabel(L("Edit Exceptions"))
        b.sizeToFit(); b.frame.origin = NSPoint(x: W - M - b.frame.width, y: 7)
        row.addSubview(b)
        return row
    }

    @objc func editExceptions() { core.stopRecording(); exceptionsWindow.show(beside: window?.panel) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { window?.show(); return false }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.mainMenu = hiddenMenu()
    #if TRACE
    // Test builds: --dark draws the app dark, for pictures of every window in both themes on a machine whose system
    // theme can't be switched over ssh (HoldQ's way).
    if CommandLine.arguments.contains("--dark") { app.appearance = NSAppearance(named: .darkAqua) }
    if CommandLine.arguments.contains("--light") { app.appearance = NSAppearance(named: .aqua) }
    #endif
    app.run()
}
