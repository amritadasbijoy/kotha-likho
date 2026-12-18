import Foundation

/// Word suggestions for phonetic Bangla typing.
/// Words in the list are matched by a loose "sound key" (শ/ষ/স, ন/ণ, ি/ী, ু/ূ, ত/ট, দ/ড … count as the same),
/// so "shobai" finds সবাই and "bhalo" finds ভালো even when the strict Avro spelling differs.
/// The words the user picks are remembered and come first next time.
final class Suggest {
    static let shared = Suggest()

    private struct Entry { let key: String; let word: String; let freq: Int }
    private var entries: [Entry] = []          // sorted by key
    private var loaded = false
    private let queue = DispatchQueue(label: "kotha.suggest")

    private static let learnedKey = "learnedWords"
    private var learned: [String: String] = Bridge.defaults.dictionary(forKey: Suggest.learnedKey) as? [String: String] ?? [:]

    /// Loads the word list in the background (about 45,000 words).
    func preload() {
        queue.async { [self] in
            guard !loaded,
                  let url = Bundle(for: Suggest.self).url(forResource: "bn_words", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            var list: [Entry] = []
            list.reserveCapacity(46000)
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t")
                guard parts.count == 2, let f = Int(parts[1]) else { continue }
                let w = String(parts[0])
                list.append(Entry(key: Suggest.soundKey(w), word: w, freq: f))
            }
            list.sort { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }  // byte order: Swift's own String order treats conjuncts as one letter
            DispatchQueue.main.async { self.entries = list; self.loaded = true }
        }
    }

    /// The word space will type for these Roman letters: the user's earlier pick, or the plain Avro spelling.
    func defaultWord(for roman: String) -> String {
        learned[roman.lowercased()] ?? Avro.convert(roman)
    }

    /// Up to `limit` other words that sound like `roman`, most common first.
    func candidates(for roman: String, limit: Int = 3) -> [String] {
        let first = defaultWord(for: roman)
        var out: [String] = []
        func add(_ w: String) { if w != first && !out.contains(w) && out.count < limit { out.append(w) } }
        let plain = Avro.convert(roman)
        if plain != first { add(plain) }
        guard loaded, !roman.isEmpty else { return out }

        let key = Suggest.soundKey(Avro.convert(roman.lowercased()))
        guard !key.isEmpty else { return out }
        // Words with exactly this sound, then longer words that start with it.
        var lo = 0, hi = entries.count
        while lo < hi { let mid = (lo + hi) / 2; if entries[mid].key.utf8.lexicographicallyPrecedes(key.utf8) { lo = mid + 1 } else { hi = mid } }
        var exact: [Entry] = [], longer: [Entry] = []
        var i = lo
        while i < entries.count, entries[i].key.utf8.starts(with: key.utf8), i - lo < 4000 {
            if entries[i].key.utf8.elementsEqual(key.utf8) { exact.append(entries[i]) } else { longer.append(entries[i]) }
            i += 1
        }
        for e in exact.sorted(by: { $0.freq > $1.freq }) { add(e.word) }
        if key.unicodeScalars.count >= 3 { for e in longer.sorted(by: { $0.freq > $1.freq }).prefix(10) { add(e.word) } }
        return out
    }

    /// Remember that these Roman letters should give this word.
    func learn(_ roman: String, _ word: String) {
        let r = roman.lowercased()
        if word == Avro.convert(roman) { learned.removeValue(forKey: r) } else { learned[r] = word }
        if learned.count > 3000 { learned.removeAll() }   // keep it small
        Bridge.defaults.set(learned, forKey: Suggest.learnedKey)
    }

    /// Loose sound key used to match typed words against the list.
    /// Works on Unicode scalars, because Swift treats a whole Bangla conjunct as one character.
    static func soundKey(_ bn: String) -> String {
        let s = Array(bn.unicodeScalars).map { $0.value }
        let map: [UInt32: UInt32] = [
            0x09B6: 0x09B8, 0x09B7: 0x09B8,   // শ ষ -> স
            0x09A3: 0x09A8,                   // ণ -> ন
            0x09AF: 0x099C,                   // য -> জ
            0x09C0: 0x09BF, 0x09C2: 0x09C1,   // ী -> ি, ূ -> ু
            0x0988: 0x0987, 0x098A: 0x0989,   // ঈ -> ই, ঊ -> উ
            0x099F: 0x09A4, 0x09CE: 0x09A4,   // ট ৎ -> ত
            0x09A0: 0x09A5, 0x09A1: 0x09A6, 0x09A2: 0x09A7, // ঠ ড ঢ -> থ দ ধ
            0x099B: 0x099A,                   // ছ -> চ
            0x0999: 0x0982,                   // ঙ -> ং
            0x0993: 0x0985,                   // ও -> অ
            0x09DC: 0x09B0, 0x09DD: 0x09B0,   // ড় ঢ় -> র
            0x09DF: 0x09DF,                   // য় stays
        ]
        let drop: Set<UInt32> = [0x09CB, 0x09CD, 0x0981, 0x0983, 0x09BC, 0x200C, 0x200D] // ো ্ ঁ ঃ ় ZWNJ ZWJ
        var out: [UInt32] = []
        var i = 0
        while i < s.count {
            let c = s[i], next = i + 1 < s.count ? s[i + 1] : 0
            // ক্ষ -> খ
            if c == 0x0995, next == 0x09CD, i + 2 < s.count, s[i + 2] == 0x09B7 { out.append(0x0996); i += 3; continue }
            // য-ফলা (্য) is dropped: ধন্যবাদ ~ ধন্নবাদ
            if c == 0x09CD, next == 0x09AF { i += 2; continue }
            // ড/ঢ/য + nukta -> ড়/ঢ়/য়
            if next == 0x09BC, c == 0x09A1 || c == 0x09A2 { out.append(0x09B0); i += 2; continue }
            if next == 0x09BC, c == 0x09AF { out.append(0x09DF); i += 2; continue }
            if drop.contains(c) { i += 1; continue }
            out.append(map[c] ?? c)
            i += 1
        }
        // Doubled letters count as one.
        var key = String.UnicodeScalarView()
        var last: UInt32 = 0
        for v in out where v != last { if let u = Unicode.Scalar(v) { key.append(u) }; last = v }
        return String(key)
    }
}
