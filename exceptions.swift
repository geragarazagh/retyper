// The Exceptions window, opened from the main window's Exceptions row: the words an undo took back, as tags in the look
// of STT's Dictionary (Return adds a word, Delete removes one). Saved at every change into Exceptions.txt.

import AppKit

@MainActor final class ExceptionsWindow: NSObject, NSTokenFieldDelegate, NSWindowDelegate {
    let panel: NSPanel
    let field = NSTokenField()
    var exceptions = Exceptions()

    override init() {
        let W: CGFloat = 420, H: CGFloat = 250, M: CGFloat = 20
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = L("Exceptions")
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        let v = panel.contentView!
        let note = NSTextField(wrappingLabelWithString: L("Words taken back at once, by ⌘Z, the Retype key or the language key, are no longer fixed automatically. “jr → ок” is a word retyped by hand twice: it is now fixed at once. Return adds a word, Delete removes it."))
        note.font = .systemFont(ofSize: 11); note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: M, y: H - 60, width: W - 2 * M, height: 44)   // three lines in any language
        v.addSubview(note)
        let scroll = NSScrollView(frame: NSRect(x: M, y: M, width: W - 2 * M, height: H - 60 - 8 - M))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        field.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: scroll.contentSize.height)
        field.autoresizingMask = [.width]
        field.tokenizingCharacterSet = CharacterSet(charactersIn: "\n")   // no comma: it is the letter б
        field.tokenStyle = .rounded
        field.isBordered = false
        field.delegate = self
        field.target = self; field.action = #selector(returned)
        field.setAccessibilityLabel(L("Exceptions"))
        (field.cell as? NSTokenFieldCell)?.wraps = true
        scroll.documentView = field
        v.addSubview(scroll)
    }

    // The field grows with its tags and the scroll view scrolls (STT's lesson: a fixed field hid the words past its end).
    func fitField() {
        let w = field.frame.width
        field.preferredMaxLayoutWidth = w
        let min = field.enclosingScrollView?.contentSize.height ?? 150
        let cell = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 100_000)).height ?? 0
        field.frame.size.height = max(min, ceil(max(cell, field.intrinsicContentSize.height)) + 24)
    }

    /// «yt sysctl» becomes two words; a pair that can't be learned («d → в») is refused.
    func tokenField(_ t: NSTokenField, shouldAdd tokens: [Any], at index: Int) -> [Any] {
        let out = tokens.compactMap { $0 as? String }.flatMap(Exceptions.entries)
        if out.isEmpty && !tokens.isEmpty { NSSound.beep() }
        return out
    }

    /// A paste becomes tags, as AppKit itself would make them; what is no list of words (a line over 100 characters) is refused:
    /// an article pasted here by mistake was laid out as one tag again and again and stopped the app for half a minute (found by
    /// imp, 2026-12-23). So is a list that would take the field past 200 words: its layout grows faster than its tags (0.1 s for
    /// 160, 0.6 s for 320, at every key). nil refuses; an empty list would hand the paste back to AppKit (measured on 27.2).
    func tokenField(_ t: NSTokenField, readFrom pboard: NSPasteboard) -> [Any]? {
        let lines = (pboard.string(forType: .string) ?? "").split(whereSeparator: \.isNewline).map(String.init)
        let words = lines.allSatisfy({ $0.utf16.count <= 100 }) ? lines.flatMap(Exceptions.entries) : []
        guard !words.isEmpty, words.count <= 20 || shown.count + words.count <= 200 else { NSSound.beep(); return nil }
        return words
    }

    func controlTextDidChange(_ n: Notification) { fitField(); edited() }
    func windowWillClose(_ n: Notification) {
        panel.makeFirstResponder(nil); edited()
        if !NSApp.windows.contains(where: { $0.isVisible && $0 !== panel && $0.styleMask.contains(.titled) }) { NSApp.hide(nil) }   // window.swift
    }

    // What the field showed when last loaded or saved. The core adds a word to the file at an undo while the window may
    // be open; a save of the whole field would drop it, so only the person's own changes are applied to the file as it
    // is now (security pass before 0.1, left then; fixed 2026-11-13).
    var shown: Set<String> = []

    @objc func edited() {
        guard let list = field.objectValue as? [String] else { return }
        let now = Set(list.map(Exceptions.norm).filter { !$0.isEmpty })
        var added = list.filter { !shown.contains(Exceptions.norm($0)) }
        let removed = shown.subtracting(now)
        if added.isEmpty && removed.isEmpty { return }
        // «jr» and «jr → ок» replace each other in the file while both tags may stand here: with one gone the other holds again.
        func typed(_ s: String) -> String { Learned(line: Exceptions.norm(s))?.typed ?? Exceptions.norm(s) }
        let freed = Set(removed.map(typed))
        added += list.filter { freed.contains(typed($0)) && !added.contains($0) }
        let file = exceptions.list.filter { !removed.contains(Exceptions.norm($0)) }
        if !exceptions.save(file + added) { NSSound.beep(); shown = []; load(); return }   // not written: shown as it is
        shown = now
    }

    @objc func returned() {
        edited()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isKeyWindow else { return }
            if self.field.currentEditor() == nil { self.panel.makeFirstResponder(self.field) }
            if let e = self.field.currentEditor() { e.selectedRange = NSRange(location: e.string.utf16.count, length: 0) }
        }
    }

    func windowDidBecomeKey(_ n: Notification) { load() }

    /// The file as it is now into the field, when it changed since the field was filled.
    func load() {
        let list = exceptions.list
        let set = Set(list.map(Exceptions.norm))
        if set == shown, field.objectValue != nil { return }
        field.objectValue = list; shown = set; fitField()
    }

    func show(beside main: NSWindow?) {
        exceptions.reload()
        field.objectValue = []; shown = []; load()   // emptied: what the field held may be gone from the file since
        if !panel.isVisible, let main {
            let f = main.frame, s = main.screen?.visibleFrame ?? f
            var x = f.maxX + 12
            if x + panel.frame.width > s.maxX { x = f.midX - panel.frame.width / 2 }
            panel.setFrameTopLeftPoint(NSPoint(x: x, y: f.maxY))
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeFirstResponder(field)
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0) }
    }
}
