import AppKit

/// `--test <folder>` checks the logic and saves pictures of the wheel.
enum SelfTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL \(what)") } }
    static func run(_ folder: String) -> Int32 {
        let c = Controller(), k = c.kana
        for e in Kana.examples {
            let key = String(e.prefix { $0.isASCII || $0 == "'" }), want = String(e.dropFirst(key.count))
            k.pending = ""; k.afterNN = false
            var got = ""
            for ch in key {
                if ch == "'" { got += k.pending == "n" ? "ん" : ""; k.pending = ""; k.afterNN = false } else { got += k.parse(ch) }
            }
            if k.pending == "n" { got += "ん" } // the wheel shows a final n as waiting until the next key
            check(got == want, "romaji \(key): \(got) not \(want)")
        }
        k.pending = ""; k.afterNN = false
        _ = k.parse("s"); k.selectPrefix(); check(k.row == 2 && k.parse("u") == "す", "su")
        check(k.reveal("じゃ") == 0 && k.row == 2 && k.variant == 1, "reveal ja")
        check(k.reveal("ん") == 5 && k.reveal("ぽ") == 4 && k.row == 5 && k.variant == 2, "reveal po")
        check(k.reveal("っ") == nil, "reveal small tsu")
        for i in 0..<10 {
            k.row = 2; k.variant = 1; c.act(7)
            check(k.punctuation && k.cell(i).text == Kana.symbols[i], "symbol \(i)")
            c.act(i); check(!k.punctuation && k.row == 2 && k.variant == 1, "symbol return")
        }
        k.pending = "n"; check(c.finishSymbol("！") == "ん！", "n before symbol")
        check(Ring.hit(.zero) == nil && Ring.hit(CGPoint(x: -159, y: -159)) == nil, "open centre")
        for h in 0..<20 { check(Ring.hit(Ring.mid(h)) == h, "slot \(h)") }
        for kata in [false, true] {
            k.kata = kata
            var set = Set<String>()
            for r in 0..<10 { k.row = r; k.variant = 0; for h in 0..<6 where k.cell(h).enabled { set.insert(k.cell(h).text) } }
            check(set.count == 46, "kana \(set.count)")
        }
        k.kata = false
        for w in 0..<10 {
            c.testArrows(w); c.setRow(0)
            for _ in 0..<10 { c.stepRow(1); check(c.canUse(c.view.hot!), "arrow row"); if w < 5 { check(c.view.hot! < 5, "arrow column") } }
            check(k.row == 0, "arrow wrap")
        }
        c.testArrows(nil); c.setRow(5)
        for v in [1, 2, 0] { c.act(15); check(k.variant == v, "row again \(v)") }

        for d in Combo.defaults { check(Combo(saved: d.saved) == d, "saved shortcut") }
        check(Combo.defaults[0].label == "⌃⌥H", "shortcut label")
        check(Combo.from(code: 101, mods: 0, typed: "") != nil, "F9 alone")
        for (code, mods) in [(0, 0), (0, 256), (8, 256), (53, 6144), (36, 6144), (49, 0), (0, 768)] { check(Combo.from(code: code, mods: UInt32(mods), typed: "a") == nil, "unsafe shortcut \(code) \(mods)") }
        let name = "KanaOrbitTest", d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        let s = Settings(); s.load(d); s.theme = "light"; s.size = 125; s.follow = false; s.combos[0] = Combo.from(code: 101, mods: 0, typed: "")!; s.save()
        let t = Settings(); t.load(d); check(t.theme == "light" && t.size == 125 && !t.follow && t.combos[0].name == "F9", "saved settings")
        d.set(s.combos[0].saved, forKey: "katakana"); t.load(d); check(t.combos == Combo.defaults, "clashing shortcuts fall back")
        d.removePersistentDomain(forName: name)
        check(Speech.isJapanese("漢字") && Speech.isJapanese("aカ") && !Speech.isJapanese("hello, 1"), "japanese text")
        check(Kana.katakana("きゃ") == "キャ" && Kana.katakana("は") == "ハ", "sounded kana")
        print("voices: \(c.speech.voices.map { "\($0.name)/\($0.quality.rawValue)/\($0.gender == .female ? "f" : "-")" })")
        print("fonts: \(WheelView.faces.map { "\($0.font) \(NSFont(name: $0.font, size: 12) != nil)" })")

        let v = c.view
        let blue = RGB(0, 122, 255)
        func shot(_ name: String, light: Bool = false, grey: Bool = false, hot: Int? = nil) {
            v.palette = Palette(light: light, accent: grey ? nil : blue); v.hot = hot; v.open = true; v.reset(); v.sync(instant: true); _ = v.step(99); v.settle()
            let data = Artwork.png(640) { g in
                g.setFillColor(light ? CGColor(gray: 0.86, alpha: 1) : CGColor(gray: 0.3, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 640, height: 640))
                g.translateBy(x: 320, y: 320); g.scaleBy(x: 2, y: -2); v.paint(g)
            }
            do { try data.write(to: URL(fileURLWithPath: "\(folder)/\(name).png")) } catch { check(false, "save \(name)") }
        }
        v.glassy = false
        c.setRow(2); shot("dark", hot: 2)
        k.row = 0; k.pending = "ky"; k.selectPrefix(); shot("romaji")
        k.pending = ""; k.kata = true; c.setRow(7); shot("katakana-light", light: true)
        k.kata = false; c.setRow(2); k.punctuation = true; shot("symbols-grey", grey: true, hot: 1)
        print(failures == 0 ? "PASS" : "\(failures) FAILED")
        return failures == 0 ? 0 : 1
    }
}

/// `--live <folder>` opens a text window, drives the wheel with real key and mouse events, and photographs it.
final class LiveTest: NSObject, NSApplicationDelegate {
    private let folder: String, c = Controller()
    private var window: NSWindow!, text: NSTextView!, failures = 0
    init(_ folder: String) { self.folder = folder }
    private func check(_ ok: Bool, _ what: String) { print("\(ok ? "ok  " : "FAIL") \(what)"); fflush(stdout); if !ok { failures += 1 } }
    private func wait(_ s: Double) {
        // Hand events to the app while waiting, as its own loop would.
        let end = Date(timeIntervalSinceNow: s)
        while Date() < end { if let e = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(e) } }
    }
    private func press(_ code: CGKeyCode, shift: Bool = false) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: down)!
            e.flags = shift ? .maskShift : []
            e.post(tap: .cghidEventTap); wait(0.03)
        }
    }
    private func mouse(_ h: Int, _ kinds: [CGEventType], hold: Double = 0.05) {
        let f = c.panel.frame, m = Ring.mid(h), top = NSScreen.screens[0].frame.maxY
        let p = CGPoint(x: f.midX + m.x, y: top - f.midY + m.y)
        for k in kinds {
            CGEvent(mouseEventSource: nil, mouseType: k, mouseCursorPosition: p, mouseButton: k == .rightMouseDown || k == .rightMouseUp ? .right : .left)!.post(tap: .cghidEventTap)
            wait(hold)
        }
    }
    private func photo(_ name: String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "\(folder)/\(name).png"]
        try? p.run(); p.waitUntilExit()
    }
    private func expect(_ s: String, _ what: String) { wait(0.25); check(text.string == s, "\(what): \(text.string)"); text.string = "" }

    func applicationDidFinishLaunching(_ note: Notification) { Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in self.go() } }
    /// The real job: find the cursor, type and read the selection in a different app.
    private func otherApp() {
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kana-test.txt")
        try? "".write(to: file, atomically: true, encoding: .utf8)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-a", "TextEdit", file.path]
        try? p.run(); p.waitUntilExit()
        for _ in 0..<40 where NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.TextEdit" { wait(0.25) }
        wait(1.5)
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        check(front == "com.apple.TextEdit", "TextEdit in front: \(front)")
        measure("TextEdit empty", truth: false); wait(1); measure("TextEdit empty, a second later", truth: false)
        let caret = Controller.caret(flip: NSScreen.screens[0].frame.maxY)
        check(caret != nil, "finds its cursor: \(caret.map { "\($0)" } ?? "none")")
        c.setScript(false); wait(0.6)
        if let q = caret { check(hypot(c.panel.frame.midX - q.x, c.panel.frame.midY - q.y) < 170, "opens near it") }
        for k in [1, 32, 1, 4, 34] { press(CGKeyCode(k)) } // sushi
        mouse(12, [.mouseMoved, .leftMouseDown, .leftMouseUp]); mouse(4, [.mouseMoved, .leftMouseDown, .leftMouseUp]); wait(0.3)
        photo("textedit")
        check(NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.TextEdit", "it keeps focus")
        press(53); wait(0.4)
        Keys.tap(0, .maskCommand); wait(0.4) // select all
        var got: String?, done = false
        DispatchQueue.global().async { let s = Speech.highlighted(); DispatchQueue.main.async { got = s; done = true } }
        for _ in 0..<30 where !done { wait(0.1) }
        check(got?.trimmingCharacters(in: .whitespacesAndNewlines) == "すしぞ", "types into it and reads the selection: \(got ?? "nothing")")
        press(124); for _ in 0..<12 { Keys.tap(36) }; for _ in 0..<50 { Keys.tap(49) }; wait(0.3)
        for k in [45, 0] { press(CGKeyCode(k)) }; wait(0.4)
        c.setScript(false); wait(0.8); measure("TextEdit", truth: false); photo("textedit-middle"); c.dismiss(); wait(0.3)
        // TextEdit's lines are evenly spaced from the top of the page, so the right answer can be worked out for any of them.
        let top = NSScreen.screens[0].frame.maxY
        func line(_ n: Int, _ x: ClosedRange<CGFloat>, _ what: String) {
            wait(0.4)
            guard let f = Focus.element(), let page = Focus.frame(f), let p = Controller.caret(flip: top) else { check(false, what); return }
            let y = top - (page.minY + 13 * (CGFloat(n) + 0.5))
            c.setScript(false); wait(0.6)
            let w = c.panel.frame
            check(abs(p.y - y) < 2 && x.contains(p.x - page.minX) && abs(w.midX - p.x) < 82 && abs(w.midY - p.y) < 2, "TextEdit \(what): cursor \(p), line at \(y), wheel \(w.midX),\(w.midY)")
            photo("textedit-\(what)"); c.dismiss(); wait(0.3)
        }
        line(12, 354...355, "end"); press(123); line(12, 347...348.5, "middle")
        Keys.tap(123, .maskCommand); line(12, 9...11, "start"); Keys.tap(126); line(11, 9...11, "blank")
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.TextEdit" }?.forceTerminate()
    }
    /// Everything accessibility reports about the cursor, beside what the text view itself says.
    private func measure(_ what: String, truth: Bool) {
        let top = NSScreen.screens[0].frame.maxY
        guard let f = Focus.element(), let r = Focus.range(f) else { print("     \(what): no element"); return }
        print("     \(what): range \(r.location),\(r.length) zero \(Focus.bounds(f, r).map { "\($0)" } ?? "-") before \(Focus.bounds(f, CFRange(location: r.location - 1, length: 1)).map { "\($0)" } ?? "-") frame \(Focus.frame(f).map { "\($0)" } ?? "-") caret \(Controller.caret(flip: top).map { "\($0)" } ?? "-")")
        if truth { let t = text.firstRect(forCharacterRange: text.selectedRange(), actualRange: nil), q = c.panel.frame; check(abs(q.midX - t.minX) < 3 && abs(q.midY - t.midY) < 3, "centres on the cursor, \(what): off by \(q.midX - t.minX), \(q.midY - t.midY)") }
        print("     wheel \(c.panel.frame.midX),\(c.panel.frame.midY)"); fflush(stdout)
    }
    private func go() {
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 620, height: 460), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Notes"; window.isReleasedWhenClosed = false
        text = NSTextView(frame: window.contentLayoutRect); text.font = .systemFont(ofSize: 26); text.textContainerInset = NSSize(width: 290, height: 200)
        text.isAutomaticSpellingCorrectionEnabled = false; text.isAutomaticTextReplacementEnabled = false
        window.contentView = text; window.makeKeyAndOrderFront(nil); window.makeFirstResponder(text)
        NSApp.activate(ignoringOtherApps: true); wait(1)
        let trusted = AXIsProcessTrusted()
        print("reduce transparency \(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)")
        print("accessibility \(trusted), front \(Controller.front == getpid())")
        guard trusted else { print("SKIP live input: this Mac has not allowed accessibility"); exit(0) }
        c.setScript(false); wait(0.5)
        check(c.open && c.panel.isVisible && c.view.shown == 1, "opens")
        measure("empty", truth: true)
        text.string = "あい"; wait(0.6); measure("two letters", truth: true); text.string = "あい\n"; wait(0.6); measure("new line", truth: true); text.string = "あ\n\n"; wait(0.6); measure("blank line", truth: true); text.string = "あい\nうえ"; text.setSelectedRange(NSRange(location: 3, length: 0)); wait(0.6); measure("start of a line", truth: true); text.setSelectedRange(NSRange(location: 1, length: 0)); wait(0.6); measure("mid line", truth: false); photo("own-midline"); text.string = ""; wait(0.6)
        for k in [45, 14, 40, 31] { press(CGKeyCode(k)) } // neko
        expect("ねこ", "romaji"); photo("live-romaji")
        press(1); wait(0.1); press(51); expect("", "delete cancels unfinished romaji")
        press(125); press(124); press(36); expect("ち", "arrows and Return")
        press(18, shift: true); expect("！", "exclamation mark")
        mouse(12, [.mouseMoved, .leftMouseDown, .leftMouseUp]); mouse(0, [.mouseMoved, .leftMouseDown, .leftMouseUp]); expect("さ", "mouse"); photo("live-mouse")
        text.string = "あい"; text.setSelectedRange(NSRange(location: 2, length: 0)); mouse(1, [.mouseMoved, .rightMouseDown, .rightMouseUp]); expect("あ", "right-click erases")
        mouse(0, [.leftMouseDown], hold: 0.7); let spoke = c.speech.speaking; mouse(0, [.leftMouseUp]); check(spoke, "hold speaks"); expect("", "hold types nothing")
        c.setScript(true); press(45); press(0); expect("ナ", "katakana")
        press(53); wait(0.5); check(!c.open && !c.panel.isVisible, "Esc closes")
        press(0); expect("a", "keys are free after closing")
        // A busy background shows what the glass does.
        text.backgroundColor = NSColor(patternImage: NSImage(size: NSSize(width: 90, height: 90), flipped: false) { r in
            NSGradient(colors: [.systemTeal, .systemPink, .systemYellow])!.draw(in: r, angle: 45); return true })
        for t in ["light", "dark"] { c.settings.theme = t; c.setScript(false); wait(0.6); photo("glass-\(t)"); c.dismiss(); wait(0.4) }
        otherApp()
        print(failures == 0 ? "LIVE PASS" : "LIVE \(failures) FAILED"); exit(failures == 0 ? 0 : 1)
    }
}
