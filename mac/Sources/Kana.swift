import Foundation

/// Kana tables, romaji parsing, and what each slice of the wheel currently holds.
/// The same tables and rules as Kana.cs in the Windows version.
struct Cell: Equatable {
    var text = "", label = ""
    var enabled = true, quiet = false, hintOnly = false
    var size: CGFloat = 1
}

final class Kana {
    static let rows: [[String]] = ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ", "まみむめも", "や ゆ よ", "らりるれろ", "わ   を", "ゔ    ", "がぎぐげご", "ざじずぜぞ", "だぢづでど", "", "ばびぶべぼ", "ぱぴぷぺぽ", "ぁぃぅぇぉ", "ゃ ゅ ょ", "  っ  "].map { $0.map { $0 == " " ? "" : String($0) } }
    static let sounds: [[String]] = ["a i u e o", "ka ki ku ke ko", "sa shi su se so", "ta chi tsu te to", "na ni nu ne no", "ha hi fu he ho", "ma mi mu me mo", "ya - yu - yo", "ra ri ru re ro", "wa - - - wo", "vu - - - -", "ga gi gu ge go", "za ji zu ze zo", "da ji zu de do", "", "ba bi bu be bo", "pa pi pu pe po", "a i u e o", "ya - yu - yo", "- - tsu - -"].map { $0.split(separator: " ").map(String.init) }
    static let codes = ["", "k", "s", "t", "n", "h", "m", "y", "r", "w", "v", "g", "z", "d", "", "b", "p", "small", "small", "small"]
    static let vowels = ["a", "i", "u", "e", "o"]
    static let symbols = "「！…？」・ー。、〜".map { String($0) }
    static let hints = ["open", "bang", "dots", "ask", "close", "dot", "long", "stop", "comma", "wave"]

    var row = 0, variant = 0
    var kata = false, punctuation = false, afterNN = false
    var pending = ""
    private(set) var map: [String: String] = [:]
    private var prefixes = Set<String>()

    init() {
        let keys = ["", "k", "s", "t", "n", "h", "m", "y", "r", "w", "v", "g", "z", "d", "", "b", "p", "x", "xy", "xt"]
        for (r, line) in Kana.rows.enumerated() {
            for (i, c) in line.enumerated() where c != "" { define(keys[r] + Kana.vowels[i], c) }
        }
        let extras = ["qaくぁ", "qiくぃ", "quく", "qeくぇ", "qoくぉ", "laぁ", "liぃ", "luぅ", "leぇ", "loぉ", "wiうぃ", "weうぇ", "shiし", "chiち", "tsuつ", "fuふ", "jiじ", "nnん", "xtsuっ", "vuゔ", "jaじゃ", "juじゅ", "joじょ", "sheしぇ", "cheちぇ", "jeじぇ", "faふぁ", "fiふぃ", "feふぇ", "foふぉ", "vaゔぁ", "viゔぃ", "veゔぇ", "voゔぉ"]
        for pair in extras {
            let key = String(pair.prefix { $0.isASCII })
            define(key, String(pair.dropFirst(key.count)))
        }
        let combos = ["kyき", "gyぎ", "shし", "syし", "chち", "tyち", "nyに", "hyひ", "byび", "pyぴ", "myみ", "ryり", "zyじ", "jyじ", "dyぢ"]
        for c in combos {
            for (v, small) in zip(["a", "u", "o"], ["ゃ", "ゅ", "ょ"]) { define(String(c.prefix(2)) + v, String(c.dropFirst(2)) + small) }
        }
    }
    private func define(_ key: String, _ value: String) {
        map[key] = value
        for n in 1..<max(2, key.count) where n < key.count { prefixes.insert(String(key.prefix(n))) }
    }

    /// Table index for a row and its marks: 0 plain, 1 dakuten, 2 handakuten, 3 small. Nil if it has none.
    static func index(_ r: Int, _ v: Int) -> Int? {
        switch v {
        case 0: return r
        case 1: return r == 5 ? 15 : r == 0 ? 10 : (1...3).contains(r) ? r + 10 : nil
        case 2: return r == 5 ? 16 : nil
        default: return r == 0 ? 17 : r == 7 ? 18 : r == 3 ? 19 : nil
        }
    }
    var id: Int { Kana.index(row, variant)! }
    var nextVariant: Int {
        var v = variant
        repeat { v = (v + 1) % 4 } while Kana.index(row, v) == nil
        return v
    }
    static func katakana(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { (0x3041...0x3096).contains($0.value) ? Unicode.Scalar($0.value + 0x60)! : $0 }))
    }
    func glyph(_ s: String) -> String { kata ? Kana.katakana(s) : s }
    /// Dictionary convention: hiragana readings are lowercase, katakana readings uppercase.
    func roman(_ s: String) -> String { kata ? s.uppercased() : s }

    /// Slots 0-9 are the outer ring, 10-19 the inner.
    func cell(_ h: Int) -> Cell {
        if h >= 10 {
            let i = h - 10, on = i == row, line = Kana.rows[on ? id : i]
            let label = on && !pending.isEmpty ? pending : Kana.codes[on ? id : i]
            return Cell(text: glyph(line.first { $0 != "" }!), label: roman(label == "" ? "a" : label))
        }
        if punctuation { return Cell(text: Kana.symbols[h], label: Kana.hints[h], hintOnly: true) }
        if h < 5 {
            var c = Cell()
            if !pending.isEmpty {
                let key = pending + Kana.vowels[h]
                if let v = map[key] { c.text = glyph(v); c.label = roman(key) } else { c.enabled = false }
            } else {
                c.text = glyph(Kana.rows[id][h])
                c.enabled = c.text != ""
                if c.enabled { c.label = roman(Kana.sounds[id][h]) }
            }
            if c.text.count > 1 { c.size = 0.72 }
            return c
        }
        switch h {
        case 5: return Cell(text: glyph("ん"), label: roman("n"))
        case 6: return Cell(text: "ー", label: "long", quiet: true, hintOnly: true, size: 0.8)
        case 7: return Cell(text: "!?", label: "symbols", quiet: true, hintOnly: true, size: 0.8)
        case 8: return Cell(text: "、", label: "comma", quiet: true, hintOnly: true)
        default:
            let next = nextVariant
            if next == variant { return Cell(text: "゛", enabled: false, quiet: true, hintOnly: true) }
            if next == 0 { return Cell(text: glyph(Kana.rows[row][0]), label: "plain", quiet: true, hintOnly: true, size: 0.72) }
            return Cell(text: next == 1 ? "゛" : next == 2 ? "゜" : "小", label: next == 3 ? "small" : "marks", quiet: true, hintOnly: true, size: next == 3 ? 0.72 : 1.15)
        }
    }

    func parse(_ ch: Character) -> String {
        var result = ""
        if afterNN {
            if "aiueoy".contains(ch) { pending = "n" }
            afterNN = false
        }
        if pending == "n" && !"aiueoyn".contains(ch) { result = "ん"; pending = "" }
        if pending.count == 1 && pending.first == ch && "kstpgzdbhmrfjc".contains(ch) { return "っ" }
        var seq = pending + String(ch)
        if map[seq] == nil && !prefixes.contains(seq) { seq = String(ch) }
        if let found = map[seq] {
            afterNN = seq == "nn"; pending = ""; result += found
        } else {
            pending = prefixes.contains(seq) ? seq : ""
        }
        return result
    }

    /// Point the wheel at the row the unfinished romaji belongs to.
    func selectPrefix() {
        guard let c = pending.first else { return }
        variant = 0
        row = Array("akstnhmyrw").firstIndex(of: c) ?? 0
        switch c {
        case "q": row = 1
        case "l": variant = 3
        case "c": row = 3
        case "f": row = 5
        case "j", "z": row = 2; variant = 1
        case "g": row = 1; variant = 1
        case "d": row = 3; variant = 1
        case "b": row = 5; variant = 1
        case "p": row = 5; variant = 2
        case "v": variant = 1
        case "x": row = pending.hasPrefix("xy") ? 7 : pending.hasPrefix("xt") ? 3 : 0; variant = 3
        default: break
        }
    }

    /// Move the wheel to a kana that was just typed and return its slot.
    func reveal(_ typed: String) -> Int? {
        var t = typed.drop { $0 == "っ" }.map { String($0) }
        if t.count > 1 { t = Array(t.drop { $0 == "ん" }) }
        guard let first = t.first else { return nil }
        if t == ["ん"] { return 5 }
        if t == ["ー"] { return 6 }
        var slot: Int?
        search: for r in 0..<10 {
            for v in 0..<4 {
                if let id = Kana.index(r, v), let at = Kana.rows[id].firstIndex(of: first) { row = r; variant = v; slot = at; break search }
            }
        }
        if t.count > 1 { for id in 17...18 { if let at = Kana.rows[id].firstIndex(of: t.last!) { slot = at } } }
        return slot
    }

    static let examples = ["suす", "sushiすし", "nekoねこ", "konnichihaこんにちは", "kyaきゃ", "gakkouがっこう", "tsukiつき", "kanjiかんじ", "fuふ", "nnaんな", "konnichiwaこんにちわ", "nihonngoにほんご", "konnbanhaこんばんは", "hiraganaひらがな", "katakanaかたかな", "nnん", "aあ", "paぱ", "chiち", "mizuみず", "oお", "jikanじかん"]
}
