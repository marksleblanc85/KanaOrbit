import AppKit

/// Menu bar icon, menu and shortcuts, matching Menu.cs.
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let wheel = Controller(), hotKeys = HotKeys()
    private var status: NSStatusItem?
    private let menu = NSMenu()
    private var sync: [() -> Void] = [], actions: [() -> Void] = [], watching: [Any] = []
    private var reading = false
    private var s: Settings { wheel.settings }

    func applicationDidFinishLaunching(_ note: Notification) {
        s.load(.standard)
        buildMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Artwork.menuBar(); item.button?.toolTip = "Kana Orbit"
        item.menu = menu; status = item
        wheel.showMenu = { [weak self] in self?.menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
        hotKeys.pressed = { [weak self] i in if i == 2 { self?.readAloud() } else { self?.wheel.script(i == 1) } }
        let lost = hotKeys.claim(s.combos)
        if !lost.isEmpty { wheel.toast.show("Another app is using \(lost.map { $0.label }.joined(separator: " and ")). Choose another key under Shortcuts in the menu.") }
        watching = [
            NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.wheel.applyLook() },
            NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.wheel.applyLook() } }]
        _ = Permission.ready(ask: true)
    }
    func applicationWillTerminate(_ note: Notification) { wheel.dismiss(); wheel.speech.stop(); hotKeys.release() }

    // MARK: Menu
    @discardableResult private func item(_ to: NSMenu, _ text: String, on: (() -> Bool)? = nil, _ run: (() -> Void)? = nil) -> NSMenuItem {
        let m = NSMenuItem(title: text, action: run == nil ? nil : #selector(choose(_:)), keyEquivalent: "")
        if let run { m.target = self; m.tag = actions.count; actions.append(run) }
        if let on { sync.append { m.state = on() ? .on : .off } }
        to.addItem(m)
        return m
    }
    @objc private func choose(_ m: NSMenuItem) { actions[m.tag](); s.save() }
    private func sub(_ text: String) -> NSMenu {
        let m = NSMenuItem(title: text, action: nil, keyEquivalent: ""), n = NSMenu()
        n.autoenablesItems = true; m.submenu = n; menu.addItem(m)
        return n
    }
    /// The key at the right of an item. Shown only: the real key is claimed separately.
    private func hint(_ m: NSMenuItem, _ text: String, _ key: @escaping () -> String) {
        sync.append {
            let p = NSMutableParagraphStyle(); p.tabStops = [NSTextTab(textAlignment: .right, location: 190)]
            let a = NSMutableAttributedString(string: text + "\t", attributes: [.font: NSFont.menuFont(ofSize: 0), .paragraphStyle: p])
            a.append(NSAttributedString(string: key(), attributes: [.font: NSFont.menuFont(ofSize: 0), .paragraphStyle: p, .foregroundColor: NSColor.secondaryLabelColor]))
            m.attributedTitle = a
        }
    }
    private func buildMenu() {
        let w = wheel
        menu.delegate = self
        hint(item(menu, "Hiragana", on: { !w.kana.kata }) { w.setScript(false) }, "Hiragana") { self.s.combos[0].label }
        hint(item(menu, "Katakana", on: { w.kana.kata }) { w.setScript(true) }, "Katakana") { self.s.combos[1].label }
        menu.addItem(.separator())
        func toggle(_ text: String, _ path: ReferenceWritableKeyPath<Settings, Bool>) {
            item(menu, text, on: { self.s[keyPath: path] }) { self.s[keyPath: path].toggle(); w.applyLook() }
        }
        toggle("Type in Romaji", \.romaji)
        toggle("Follow the Text Cursor", \.follow)
        toggle("Show Readings", \.readings)
        toggle("Frosted Glass", \.frosted)
        menu.addItem(.separator())
        func choices<T: Equatable>(_ title: String, _ path: ReferenceWritableKeyPath<Settings, T>, _ all: [(String, T)], _ after: @escaping () -> Void = {}) {
            let t = sub(title)
            for (name, v) in all { item(t, name, on: { self.s[keyPath: path] == v }) { self.s[keyPath: path] = v; w.applyLook(); after() } }
        }
        choices("Typeface", \.typeface, WheelView.faces.filter { NSFont(name: $0.font, size: 12) != nil }.map { ($0.name, $0.font) })
        choices("Size", \.size, [("Small", 85), ("Medium", 100), ("Large", 125)]) { w.resized() }
        choices("Opacity", \.opacity, [("Light", 178), ("Medium", 226), ("Solid", 246)])
        choices("Theme", \.theme, [("Match macOS", "system"), ("Light", "light"), ("Dark", "dark")])
        choices("Highlight", \.greyscale, [("Accent Colour", false), ("Greyscale", true)])
        if !w.speech.voices.isEmpty {
            let t = sub("Voice")
            for v in w.speech.voices {
                item(t, v.name, on: { w.speech.voice(self.s.voice)?.identifier == v.identifier }) { self.s.voice = v.identifier; w.speech.say("こんにちは", self.s) }
            }
            t.addItem(.separator())
            item(t, "Speak Slowly", on: { self.s.slowly }) { self.s.slowly.toggle(); w.speech.say("こんにちは", self.s) }
        }
        var t = sub("Shortcuts")
        for (i, name) in ["Hiragana", "Katakana", "Read Aloud"].enumerated() {
            hint(item(t, name + "…", on: nil) { DispatchQueue.main.async { self.edit(i, name) } }, name + "…") { self.s.combos[i].label }
        }
        t.addItem(.separator())
        item(t, "Use the Original Keys", on: { self.s.combos == Combo.defaults }) { self.s.combos = Combo.defaults; self.hotKeys.claim(self.s.combos) }
        t = sub("Controls")
        for (what, how) in [("Change row", "Scroll  or  ↑ ↓"), ("Choose a letter", "← →"), ("Type it", "Click  or  Return"), ("Erase", "Right-click  or  Delete"), ("", ""),
                            ("Row, then letter", "Drag across"), ("Other forms", "Click the row again"), ("Swap scripts", "Middle-click"), ("Hear a letter", "Hold it"), ("Park the wheel", "Shift-drag"), ("", ""), ("Close", "Esc")] {
            if what == "" { t.addItem(.separator()); continue }
            let m = item(t, what)
            let p = NSMutableParagraphStyle(); p.tabStops = [NSTextTab(textAlignment: .right, location: 260)]
            m.attributedTitle = NSAttributedString(string: what + "\t" + how, attributes: [.font: NSFont.menuFont(ofSize: 0), .paragraphStyle: p])
        }
        menu.addItem(.separator())
        item(menu, "Quit Kana Orbit", on: nil) { NSApp.terminate(nil) }
    }
    func menuWillOpen(_ m: NSMenu) { wheel.menuShowing = true; sync.forEach { $0() } }
    func menuDidClose(_ m: NSMenu) { wheel.menuShowing = false }

    // MARK: Shortcuts
    private func edit(_ which: Int, _ name: String) {
        wheel.dismiss()
        let before = NSWorkspace.shared.frontmostApplication
        hotKeys.release() // so that keys already in use here can be pressed
        let rule = "Press the new key. Function keys work alone; letters need Control or Option plus one more modifier."
        let a = NSAlert()
        a.messageText = "\(name) shortcut: \(s.combos[which].label)"; a.informativeText = rule
        a.addButton(withTitle: "Cancel")
        var chosen: Combo?
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 || e.keyCode == 36 { return e }
            if let c = Combo.from(e) { chosen = c; NSApp.stopModal(withCode: .OK) } else { a.informativeText = "That key would get in the way of typing. " + rule }
            return nil
        }
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
        a.window.orderOut(nil)
        if let c = chosen {
            let old = s.combos
            if let other = old.firstIndex(of: c), other != which { s.combos[other] = old[which] } // a key already used here swaps the two
            s.combos[which] = c
            if hotKeys.claim(s.combos).contains(c) { s.combos = old; hotKeys.claim(old); wheel.toast.show("\(c.label) is used by another app.") }
            s.save()
        } else { hotKeys.claim(s.combos) }
        if before != NSRunningApplication.current { before?.activate() }
    }

    // MARK: Read aloud: read what is highlighted, or stop if already reading
    func readAloud() {
        if reading { return }
        let speech = wheel.speech
        if speech.aloud && speech.speaking { speech.stop(); return }
        if speech.voice(nil) == nil { wheel.toast.show("macOS has no Japanese voice yet. Add one under System Settings, Accessibility, Spoken Content."); return }
        guard Permission.ready(ask: true) else { return }
        reading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let text = (Speech.highlighted() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                self.reading = false
                if text.isEmpty { self.wheel.toast.show("Highlight some Japanese text first.") }
                else if !Speech.isJapanese(text) { self.wheel.toast.show("There is no Japanese in the highlighted text.") }
                else if !speech.read(String(text.prefix(4000)), self.s) { self.wheel.toast.show("The Japanese voice could not start.") }
            }
        }
    }
}

enum Artwork {
    private static func ring(_ g: CGContext, _ n: CGFloat, _ base: CGColor, _ mark: CGColor) {
        g.saveGState()
        g.translateBy(x: n / 2, y: n / 2); g.scaleBy(x: n / 2, y: -n / 2)
        g.setLineWidth(0.24); g.setStrokeColor(base)
        g.addArc(center: .zero, radius: 0.74, startAngle: -.pi * 0.27, endAngle: .pi * 1.27, clockwise: false); g.strokePath()
        g.setLineWidth(0.34); g.setStrokeColor(mark)
        g.addArc(center: .zero, radius: 0.74, startAngle: -.pi * 0.66, endAngle: -.pi * 0.34, clockwise: false); g.strokePath()
        g.restoreGState()
    }
    /// macOS tints this to suit the menu bar.
    static func menuBar() -> NSImage {
        let i = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            ring(NSGraphicsContext.current!.cgContext, 16, CGColor(gray: 0, alpha: 0.55), CGColor(gray: 0, alpha: 1)); return true
        }
        i.isTemplate = true
        return i
    }
    static func png(_ n: Int, _ draw: (CGContext) -> Void) -> Data {
        let g = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(g)
        return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
    }
    static func icon(_ n: Int) -> Data {
        png(n) { g in
            let s = CGFloat(n), box = CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
            g.addPath(CGPath(roundedRect: box, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil))
            g.setFillColor(RGB(34, 34, 37).cg()); g.fillPath()
            g.translateBy(x: s * 0.22, y: s * 0.22)
            ring(g, s * 0.56, RGB(110, 110, 116).cg(), RGB.white.cg())
        }
    }
}
