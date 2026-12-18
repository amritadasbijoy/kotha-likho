import Foundation

/// A small Avro-style phonetic converter: "ami banglay likhi" -> "আমি বাংলায় লিখি".
/// Works one word at a time. Case matters only for the letters Avro uses it for
/// (O I U T D N R S J Z Y G); every other capital is read as a small letter.
enum Avro {
    private static let caseSensitive = Set("OIUTDNRSJZYG")

    /// Independent form, and the sign (kar) used after a consonant.
    private static let vowels: [String: (String, String)] = [
        "rri": ("ঋ", "ৃ"), "OI": ("ঐ", "ৈ"), "OU": ("ঔ", "ৌ"), "ee": ("ঈ", "ী"), "oo": ("উ", "ু"),
        "a": ("আ", "া"), "i": ("ই", "ি"), "I": ("ঈ", "ী"), "u": ("উ", "ু"), "U": ("ঊ", "ূ"),
        "e": ("এ", "ে"), "O": ("ও", "ো"),
    ]

    private static let consonants: [String: String] = [
        "kh": "খ", "gh": "ঘ", "Ng": "ঙ", "ch": "ছ", "jh": "ঝ", "NG": "ঞ", "Th": "ঠ", "Dh": "ঢ",
        "th": "থ", "dh": "ধ", "ph": "ফ", "bh": "ভ", "sh": "শ", "Sh": "ষ", "Rh": "ঢ়",
        "k": "ক", "g": "গ", "G": "গ", "c": "চ", "j": "জ", "J": "য", "T": "ট", "D": "ড", "N": "ণ",
        "t": "ত", "d": "দ", "n": "ন", "p": "প", "f": "ফ", "b": "ব", "v": "ভ", "m": "ম", "z": "য",
        "r": "র", "l": "ল", "S": "শ", "s": "স", "h": "হ", "R": "ড়", "q": "ক", "x": "ক্স", "Y": "য়",
    ]

    /// Joined letters (juktakkhor) and r/l-phola made from typed letter groups.
    private static let conjuncts: [String: String] = [
        "kkh": "ক্ষ", "kSh": "ক্ষ", "kk": "ক্ক", "kT": "ক্ট", "kt": "ক্ত", "km": "ক্ম", "kr": "ক্র", "kl": "ক্ল", "ks": "ক্স",
        "khr": "খ্র", "gg": "জ্ঞ", "gdh": "গ্ধ", "gn": "গ্ন", "gm": "গ্ম", "gr": "গ্র", "gl": "গ্ল", "ghr": "ঘ্র",
        "Ngk": "ঙ্ক", "Ngg": "ঙ্গ", "ngk": "ঙ্ক", "ngg": "ঙ্গ",
        "cc": "চ্চ", "cch": "চ্ছ", "jj": "জ্জ", "jjh": "জ্ঝ", "NGc": "ঞ্চ", "NGch": "ঞ্ছ", "NGj": "ঞ্জ",
        "TT": "ট্ট", "DD": "ড্ড", "NT": "ণ্ট", "NTh": "ণ্ঠ", "ND": "ণ্ড", "NN": "ণ্ণ", "Nm": "ণ্ম",
        "tt": "ত্ত", "tth": "ত্থ", "tm": "ত্ম", "tn": "ত্ন", "tr": "ত্র", "thr": "থ্র",
        "dd": "দ্দ", "ddh": "দ্ধ", "dbh": "দ্ভ", "dm": "দ্ম", "dr": "দ্র", "dhr": "ধ্র",
        "nt": "ন্ত", "nth": "ন্থ", "nd": "ন্দ", "ndh": "ন্ধ", "nn": "ন্ন", "nm": "ন্ম", "ntr": "ন্ত্র", "ndr": "ন্দ্র",
        "pt": "প্ত", "pp": "প্প", "pr": "প্র", "pl": "প্ল", "phr": "ফ্র", "phl": "ফ্ল", "fr": "ফ্র", "fl": "ফ্ল",
        "bb": "ব্ব", "bd": "ব্দ", "bdh": "ব্ধ", "br": "ব্র", "bl": "ব্ল", "bhr": "ভ্র", "vr": "ভ্র",
        "mp": "ম্প", "mb": "ম্ব", "mbh": "ম্ভ", "mm": "ম্ম", "ml": "ম্ল",
        "lk": "ল্ক", "lp": "ল্প", "ll": "ল্ল", "lm": "ল্ম",
        "shc": "শ্চ", "shch": "শ্ছ", "shr": "শ্র", "shl": "শ্ল", "Sr": "শ্র",
        "Shk": "ষ্ক", "ShT": "ষ্ট", "ShTh": "ষ্ঠ", "ShN": "ষ্ণ", "Shp": "ষ্প", "Shm": "ষ্ম",
        "sk": "স্ক", "st": "স্ত", "sth": "স্থ", "str": "স্ত্র", "sp": "স্প", "sph": "স্ফ", "sm": "স্ম", "sn": "স্ন", "sl": "স্ল", "sr": "স্র",
        "hm": "হ্ম", "hn": "হ্ন", "hr": "হ্র", "hl": "হ্ল",
    ]

    static let digits: [Character: String] = [
        "0": "০", "1": "১", "2": "২", "3": "৩", "4": "৪", "5": "৫", "6": "৬", "7": "৭", "8": "৮", "9": "৯",
    ]

    private enum Prev { case none, consonant, vowel }

    static func convert(_ input: String) -> String {
        let s: [Character] = input.map { caseSensitive.contains($0) ? $0 : Character($0.lowercased()) }
        var out = ""
        var prev = Prev.none
        var i = 0
        func isVowelLetter(_ c: Character) -> Bool { "aeiouAEIOU".contains(c) }

        while i < s.count {
            let c = s[i]
            if c == "`" { prev = .none; i += 1; continue }
            if let d = digits[c] { out += d; prev = .none; i += 1; continue }

            // Phola: y / Z / w right after a consonant.
            if prev == .consonant, c == "y" || c == "Z" { out += "্য"; i += 1; continue }
            if prev == .consonant, c == "w" { out += "্ব"; i += 1; continue }
            if c == "y" { out += "য়"; prev = .consonant; i += 1; continue }
            if c == "Z" { out += "য"; prev = .consonant; i += 1; continue }
            if c == "w" { out += "ও"; prev = .vowel; i += 1; continue }

            // rr before a consonant: reph (র্).
            if c == "r", i + 2 < s.count, s[i + 1] == "r", !isVowelLetter(s[i + 2]) {
                out += "র্"; prev = .none; i += 2; continue
            }
            // ng: ং, but ঙ before a vowel (bangali -> বাঙালি). ngg / ngk are conjuncts.
            if c == "n", i + 1 < s.count, s[i + 1] == "g",
               !(i + 2 < s.count && (s[i + 2] == "g" || s[i + 2] == "k")) {
                if i + 2 < s.count, isVowelLetter(s[i + 2]) { out += "ঙ"; prev = .consonant } else { out += "ং"; prev = .none }
                i += 2; continue
            }

            var matched = false
            for len in stride(from: min(4, s.count - i), through: 1, by: -1) {
                let key = String(s[i..<(i + len)])
                if let j = conjuncts[key] {
                    out += j; prev = .consonant
                } else if let v = vowels[key] {
                    out += prev == .consonant ? v.1 : v.0; prev = .vowel
                } else if key == "o" {
                    // অ at the start, ও after another vowel, nothing after a consonant.
                    if prev == .vowel { out += "ও" } else if prev == .none { out += "অ" }
                    prev = .vowel
                } else if let k = consonants[key] {
                    out += k; prev = .consonant
                } else { continue }
                i += len; matched = true; break
            }
            if !matched { out.append(c); prev = .none; i += 1 }
        }
        return out
    }
}
