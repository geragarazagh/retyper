// Stand-ins for macOS, so that detect.swift and cycle.swift run in tests without Carbon and AppKit (on Linux too): the
// letters and marks of three layouts, typed in by hand from Apple's own (ABC, Russian, Ukrainian-PC). tests/* take the
// Layout class out of detect.swift and put this one in.
import Foundation

final class NSSpellChecker {
    nonisolated(unsafe) static let shared = NSSpellChecker()
    var availableLanguages: [String] = [], automaticallyIdentifiesLanguages = false
    func checkSpelling(of: String, startingAt: Int, language: String?, wrap: Bool, inSpellDocumentWithTag: Int, wordCount: UnsafeMutablePointer<Int>?) -> NSRange { NSRange(location: NSNotFound, length: 0) }
}

public final class Layout {
    public let id: String; public let lang: String?; public let script: Script
    private var table: [Int: String] = [:]
    static let codes = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44,
                        18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 49, 48]
    static let rows: [String: (String, String, String)] = [   // plain, with Shift, language
        "ABC": ("asdfghjkl;'qwertyuiop[]\\zxcvbnm,./1234567890-= \t", "ASDFGHJKL:\"QWERTYUIOP{}|ZXCVBNM<>?!@#$%^&*()_+ \t", "en"),
        "Russian": ("фывапролджэйцукенгшщзхъёячсмитьбю/1234567890-= \t", "ФЫВАПРОЛДЖЭЙЦУКЕНГШЩЗХЪЁЯЧСМИТЬБЮ?!\"№%:,.;()_+ \t", "ru"),
        "Ukrainian": ("фівапролджєйцукенгшщзхїґячсмитьбю.1234567890-= \t", "ФІВАПРОЛДЖЄЙЦУКЕНГШЩЗХЇҐЯЧСМИТЬБЮ,!\"№;%:?*()_+ \t", "uk"),
    ]
    init?(id: String) {
        guard let r = Layout.rows[id] else { return nil }
        self.id = id; lang = r.2; script = r.2 == "en" ? .latin : .cyrillic
        for (i, code) in Layout.codes.enumerated() {
            let p = String(Array(r.0)[i]), s = String(Array(r.1)[i]), letter = Character(p).isLetter
            table[code * 4] = p; table[code * 4 + 1] = s
            table[code * 4 + 2] = letter ? s : p; table[code * 4 + 3] = letter ? p : s   // Caps Lock turns letters only
        }
    }
    static func index(_ k: Key) -> Int { Int(k.code) * 4 + (k.shift ? 1 : 0) + (k.caps ? 2 : 0) }
    public func read(_ keys: [Key]) -> String { keys.map { read($0) }.joined() }
    public func read(_ k: Key) -> String { table[Layout.index(k)] ?? "" }
    public func key(for c: Character) -> Key? {
        for code in Layout.codes { for m in 0..<2 where table[code * 4 + m] == String(c) { return Key(UInt16(code), m == 1) } }
        return nil
    }
    /// The keys that give this text here with Caps Lock on.
    func capsKeys(_ s: String) -> [Key] { s.map { c in for code in Layout.codes { for m in 0..<2 where table[code * 4 + 2 + m] == String(c) { return Key(UInt16(code), m == 1, true) } }; fatalError("\(c)") } }
    func keys(_ s: String) -> [Key] { s.map { key(for: $0)! } }
}
