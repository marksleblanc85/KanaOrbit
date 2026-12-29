import AppKit
import ApplicationServices

/// Floats above other apps without ever taking focus from them.
final class WheelPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Window, caret tracking and input, matching KanaOrbit.cs.
final class Controller: NSObject, WheelMouse {
    let kana = Kana()
    let view: WheelView
    let panel: WheelPanel
    let glass = NSVisualEffectView()
    let settings = Settings()
    let speech = Speech()
    let toast = Toast()
    var menuShowing = false

    private(set) var open = false
    private var owner: pid_t = 0 // the app being typed into
    private var goal = CGPoint.zero, at = CGPoint.zero // centre of the wheel, in screen coordinates
    private var link: CADisplayLink?, lastTick: CFTimeInterval = 0
    private var tracker: Timer?, holdTimer: Timer?, mouseMonitors: [Any] = []
    private var finding = false
    private let finder = DispatchQueue(label: "caret", qos: .userInteractive)

    override init() {
        view = WheelView(kana: kana)
        panel = WheelPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 320), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.title = "Kana Orbit"
        let root = NSView(frame: panel.contentLayoutRect)
        root.wantsLayer = true
        glass.blendingMode = .behindWindow; glass.state = .active; glass.material = .hudWindow
        for v in [glass, view] as [NSView] { v.frame = root.bounds; v.autoresizingMask = [.width, .height]; root.addSubview(v) }
        panel.contentView = root
        view.mouse = self
        applyLook()
        view.settle()
    }

    // MARK: Look
    func applyLook() {
        let workspace = NSWorkspace.shared
        let light: Bool
        switch settings.theme {
        case "light": light = true
        case "dark": light = false
        default: light = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) != .darkAqua
        }
        var accent: RGB?
        if !settings.greyscale, let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) { accent = RGB(c.redComponent, c.greenComponent, c.blueComponent) }
        view.palette = Palette(light: light, accent: accent)
        view.alpha = CGFloat(settings.opacity) / 255
        view.labels = settings.readings
        view.face = settings.typeface
        view.reduced = workspace.accessibilityDisplayShouldReduceMotion
        view.glassy = settings.frosted && !workspace.accessibilityDisplayShouldReduceTransparency
        glass.isHidden = !view.glassy
        glass.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        resize()
        wake()
    }
    private func resize() {
        let scale = CGFloat(settings.size) / 100, n = 2 * Ring.R * scale
        view.scale = scale
        if panel.frame.width != n || glass.maskImage == nil {
            // The blur shows only through the segments.
            let mask = NSImage(size: NSSize(width: n, height: n), flipped: true) { _ in
                guard let g = NSGraphicsContext.current?.cgContext else { return false }
                g.translateBy(x: n / 2, y: n / 2); g.scaleBy(x: scale, y: scale)
                g.setFillColor(.black)
                for t in Ring.tiles { g.addPath(t); g.fillPath() }
                return true
            }
            glass.maskImage = mask
        }
        panel.setFrame(NSRect(x: at.x - n / 2, y: at.y - n / 2, width: n, height: n), display: true)
    }
    func resized() { if open { place(goal, instant: true) } }

    // MARK: Motion
    func wake() {
        guard open || panel.isVisible else { return }
        if link == nil {
            link = view.displayLink(target: self, selector: #selector(tick(_:)))
            link?.add(to: .main, forMode: .common)
            lastTick = 0
        }
        if link!.isPaused { lastTick = 0; link!.isPaused = false }
    }
    @objc private func tick(_ l: CADisplayLink) {
        let dt = lastTick == 0 ? 1.0 / 120 : min(0.05, max(0.001, l.timestamp - lastTick))
        lastTick = l.timestamp
        var busy = view.step(CGFloat(dt))
        if at != goal {
            let k = view.reduced ? 1 : CGFloat(1 - exp(-dt / 0.06))
            at.x += (goal.x - at.x) * k; at.y += (goal.y - at.y) * k
            if hypot(goal.x - at.x, goal.y - at.y) < 0.4 { at = goal }
            moveWindow(); busy = true
        }
        panel.alphaValue = view.shown
        view.needsDisplay = true
        if !busy { l.isPaused = true }
        if !open && view.shown == 0 { panel.orderOut(nil); view.reset(); l.isPaused = true }
    }
    private func moveWindow() { panel.setFrameOrigin(NSPoint(x: at.x - panel.frame.width / 2, y: at.y - panel.frame.height / 2)) }
    func refresh(instant: Bool = false) { view.sync(instant: instant); wake() }

    // MARK: Where the wheel sits
    private static func screen(at p: CGPoint) -> NSScreen? { NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main }
    private func place(_ p: CGPoint, instant: Bool) {
        let half = Ring.R * CGFloat(settings.size) / 100
        guard let area = Controller.screen(at: p)?.visibleFrame else { return }
        goal = CGPoint(x: max(area.minX + half, min(area.maxX - half, p.x)), y: max(area.minY + half, min(area.maxY - half, p.y)))
        if instant { at = goal; resize() }
        wake()
    }
    /// The text cursor of whatever has focus, in screen coordinates.
    static func caret(flip: CGFloat) -> CGPoint? {
        guard let f = Focus.element(), !Focus.isSecure(f), let r = Focus.range(f) else { return nil }
        func bounds(_ loc: Int, _ len: Int) -> CGRect? {
            guard loc >= 0, let b = Focus.bounds(f, CFRange(location: loc, length: len)), b.height > 2, b.height < 300 else { return nil }
            return b
        }
        var p: CGPoint?
        // Letters are measured correctly, but many apps report a bare cursor one line too high. So go by the letter beside it.
        let before = r.length > 0 ? nil : bounds(r.location - 1, 1), here = bounds(r.location, 0)
        let newLine = before != nil && ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}"].contains(Focus.text(f, CFRange(location: r.location - 1, length: 1)) ?? "")
        if let b = before, !newLine { p = CGPoint(x: b.maxX, y: b.midY) }
        else if let b = before, bounds(r.location, 1) == nil { p = CGPoint(x: here?.minX ?? b.minX, y: b.midY + b.height) } // a last, empty line
        else if let b = bounds(r.location, 1) { p = CGPoint(x: b.minX, y: b.midY) }
        else if let h = here { p = CGPoint(x: h.minX, y: h.midY + h.height) }
        // An empty field may have nothing to measure, so use where its first letter would go.
        else if r.location == 0, let b = Focus.frame(f), b.width > 0 { p = CGPoint(x: b.minX + 6, y: b.height < 60 ? b.midY : b.minY + 14) }
        guard let q = p, q != .zero else { return nil }
        return CGPoint(x: q.x, y: flip - q.y) // accessibility measures down from the top of the main screen
    }
    private var flip: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
    static var front: pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0 }

    private func track() {
        guard open, !menuShowing else { return }
        let front = Controller.front
        if front == 0 { return }
        if front != owner && !held { dismiss(); return }
        // Never slide out from under a hand that is using the mouse.
        if !settings.follow || held || parked || engaged || finding { return }
        finding = true
        let flip = self.flip
        finder.async {
            let p = Controller.caret(flip: flip)
            DispatchQueue.main.async {
                self.finding = false
                if let p, self.open, self.settings.follow, !self.held, !self.parked, !self.engaged, !self.menuShowing, Controller.front == self.owner { self.place(p, instant: false) }
            }
        }
    }

    // MARK: Opening and closing
    func openWheel() {
        guard Permission.ready(ask: true) else { return }
        owner = Controller.front
        guard startKeys() else { toast.show("macOS did not let Kana Orbit use the keyboard. Turn it off and on again under Privacy & Security, Accessibility."); return }
        kana.row = 0; kana.variant = 0; kana.punctuation = false; clearPending()
        parked = false; engaged = false; keys = false; held = false; want = 0; travel = 0
        view.hot = nil; view.pressed = nil
        lastCursor = NSEvent.mouseLocation
        // Give the caret a moment to be found so the wheel opens in place rather than travelling there.
        var spot = lastCursor
        if settings.follow {
            var found: CGPoint?
            let done = DispatchSemaphore(value: 0), flip = self.flip
            if owner == getpid() { found = Controller.caret(flip: flip) } // our own window answers only on this thread
            else {
                finder.async { let p = Controller.caret(flip: flip); DispatchQueue.main.async { if self.open, let p, !self.engaged { self.place(p, instant: false) } }; found = p; done.signal() }
                if done.wait(timeout: .now() + 0.12) == .timedOut { found = nil }
            }
            if let found { spot = found }
        }
        open = true; view.open = true
        applyLook()
        place(spot, instant: true)
        view.sync(); view.settle()
        panel.ignoresMouseEvents = true
        panel.alphaValue = view.shown
        panel.orderFrontRegardless()
        tracker = Timer(timeInterval: 0.09, repeats: true) { [weak self] _ in self?.catchMouse(); self?.track() }
        RunLoop.main.add(tracker!, forMode: .common)
        // The open centre and the corners belong to the app beneath, so clicks there pass through.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        mouseMonitors = [NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.catchMouse() },
                         NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in self?.catchMouse(); return e }].compactMap { $0 }
        catchMouse()
        wake()
    }
    func dismiss() {
        guard open else { return }
        open = false; view.open = false
        stopKeys(); kana.punctuation = false; clearPending(); keys = false
        tracker?.invalidate(); tracker = nil
        holdTimer?.invalidate()
        mouseMonitors.forEach(NSEvent.removeMonitor); mouseMonitors = []
        panel.ignoresMouseEvents = true
        held = false; dragging = false; view.hot = nil; view.pressed = nil
        wake()
    }
    private func catchMouse() {
        guard open, !held else { return }
        let m = NSEvent.mouseLocation, s = view.scale
        let over = Ring.hit(CGPoint(x: (m.x - at.x) / s, y: (at.y - m.y) / s)) != nil
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        if !over { left() }
    }
    /// The open keys: open in that script, swap to it, or close if already there.
    func script(_ k: Bool) { if open && kana.kata == k { dismiss() } else { setScript(k) } }
    func setScript(_ k: Bool) {
        kana.kata = k
        if open { leaveSymbols(); clearPending(); refresh() } else { openWheel() }
    }

    // MARK: Actions shared by keyboard and mouse
    private var want = 0        // column to return to when moving between rows
    private var keys = false    // the arrow-key cursor is showing
    private var engaged = false // the mouse is in use over the wheel
    private var parked = false
    func canUse(_ h: Int) -> Bool { h >= 10 || h >= 0 && kana.cell(h).enabled }
    private func clearPending() { kana.pending = ""; kana.afterNN = false }
    private func leaveSymbols() { if kana.punctuation && keys { view.hot = 7 }; kana.punctuation = false }
    func setRow(_ r: Int) { leaveSymbols(); clearPending(); kana.row = (r % 10 + 10) % 10; kana.variant = 0 }
    func stepRow(_ by: Int) {
        setRow(kana.row + by)
        guard keys else { return }
        var h = want, d = 1
        while d < 10 && !canUse(h) {
            let a = want + (d + 1) / 2 * (d % 2 == 1 ? 1 : -1), limit = want < 5 ? 5 : 10
            if a >= 0 && a < limit && canUse(a) { h = a }
            d += 1
        }
        view.hot = h
    }
    func act(_ h: Int) {
        guard canUse(h) else { return }
        if h >= 10 {
            if kana.punctuation && h - 10 == kana.row { leaveSymbols() }
            else if h - 10 == kana.row && kana.pending.isEmpty { kana.variant = kana.nextVariant }
            else { setRow(h - 10) }
        } else if kana.punctuation { emit(finishSymbol(Kana.symbols[h])); view.pulse(h) }
        else if h == 7 { clearPending(); kana.punctuation = true; if keys { view.hot = 0 } }
        else if h == 9 { clearPending(); kana.variant = kana.nextVariant; if keys, let hot = view.hot, !canUse(hot) { view.hot = want } }
        else {
            let text = kana.cell(h).text, partial = h < 5 && !kana.pending.isEmpty
            let typed = partial ? kana.map[kana.pending + Kana.vowels[h]] : nil
            clearPending(); emit(text)
            view.pulse(typed.map { kana.reveal($0) } ?? h)
        }
        refresh()
    }
    /// One step back: symbols, then unfinished romaji, then the last character typed.
    private func erase() {
        if kana.punctuation { leaveSymbols() }
        else if !kana.pending.isEmpty { clearPending() }
        else if Controller.front == owner { Keys.tap(51) }
        refresh()
    }
    func finishSymbol(_ mark: String) -> String {
        let n = kana.pending == "n"
        clearPending(); leaveSymbols()
        return (n ? kana.glyph("ん") : "") + mark
    }
    private func emit(_ text: String) { if !text.isEmpty && Controller.front == owner { Keys.type(text) } }

    // MARK: Mouse: scroll rows, click to type, right-click to erase, drag from a row to a letter
    private var held = false, dragging = false, rowJustSet = false
    private var travel: CGFloat = 0, grab = CGPoint.zero, lastCursor = CGPoint.zero
    private func useMouse() { engaged = true; endKeys() }
    func canHear(_ h: Int) -> Bool {
        guard !kana.punctuation, (0...5).contains(h), canUse(h) else { return false }
        return !["っ", "ッ"].contains(kana.cell(h).text) && speech.voice(settings.voice) != nil
    }
    func pressed(_ h: Int?, _ e: NSEvent) {
        guard open, let h else { return }
        useMouse(); view.hot = h; held = true
        let m = NSEvent.mouseLocation
        grab = CGPoint(x: m.x - at.x, y: m.y - at.y)
        if e.modifierFlags.contains(.shift) { dragging = true; parked = true; return }
        view.pressed = h; rowJustSet = false
        if h >= 10 && (h - 10 != kana.row || !kana.pending.isEmpty) { rowJustSet = true; act(h) } // rows respond on press so a drag can continue
        holdTimer?.invalidate()
        if canHear(h) {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
                guard let self, self.held, let p = self.view.pressed, self.canHear(p) else { return }
                self.speech.kana(self.kana.cell(p).text, self.settings)
                self.view.pulse(p); self.view.pressed = nil; self.wake()
            }
        }
        wake()
    }
    func released(_ h: Int?, _ e: NSEvent) {
        guard held else { return }
        let from = view.pressed
        held = false; dragging = false; holdTimer?.invalidate(); view.pressed = nil; wake()
        defer { catchMouse() }
        guard open, let from, let h else { return }
        if h == from ? !rowJustSet : from >= 10 && h < 10 { act(h) }
    }
    func moved(_ h: Int?, _ e: NSEvent) {
        let c = NSEvent.mouseLocation
        if c == lastCursor || !open { return } // the wheel moved, not the hand
        lastCursor = c
        if dragging { at = CGPoint(x: c.x - grab.x, y: c.y - grab.y); goal = at; moveWindow(); return }
        if h != nil { useMouse() }
        if h != view.pressed { holdTimer?.invalidate() }
        if h != view.hot { view.hot = h; wake() }
        catchMouse()
    }
    func left() {
        if held { return }
        engaged = false
        if !keys && view.hot != nil { view.hot = nil; wake() }
    }
    func secondary(_ h: Int?, _ e: NSEvent) {
        guard open, let h else { return }
        useMouse()
        if h < 10 { view.hot = h; erase() } else { showMenu?() }
    }
    var showMenu: (() -> Void)?
    func middle(_ h: Int?) { if open && h != nil { setScript(!kana.kata) } }
    func scrolled(_ h: Int?, _ e: NSEvent) {
        guard open, !held, h != nil, e.momentumPhase == [] else { return }
        useMouse()
        if e.phase == .began { travel = 0 }
        var n = 0
        if e.hasPreciseScrollingDeltas {
            travel += e.scrollingDeltaY
            n = Int(travel / 22); travel -= CGFloat(n) * 22
        } else if e.scrollingDeltaY != 0 { n = e.scrollingDeltaY > 0 ? 1 : -1 }
        if n == 0 { return }
        stepRow(-n); view.hot = h; refresh()
    }

    // MARK: Keyboard: watched only while the wheel is open; Return and Delete are taken only while the arrow cursor shows
    private var tap: CFMachPort?, tapSource: CFRunLoopSource?
    private var swallowed = Set<Int64>()
    private func startKeys() -> Bool {
        stopKeys()
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, info in
            let me = Unmanaged<Controller>.fromOpaque(info!).takeUnretainedValue()
            return me.watch(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = t; tapSource = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }
    private func stopKeys() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        if let s = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil; tapSource = nil; swallowed.removeAll()
    }
    /// True if the wheel used the key, so the app beneath should not see it.
    private func watch(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }; return false }
        if e.getIntegerValueField(.eventSourceUserData) == Keys.mark || !open || menuShowing { return false }
        let code = e.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return swallowed.remove(code) != nil }
        guard type == .keyDown, e.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) else { return false }
        if Controller.front != owner { dismiss(); return false }
        let shift = e.flags.contains(.maskShift)
        var text = NSEvent(cgEvent: e)?.characters ?? ""
        if !shift { text = text.lowercased() } // Caps Lock
        let used = key(code, text, shift: shift, again: e.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        if used { swallowed.insert(code) }
        return used
    }
    private func endKeys() { if keys { keys = false; view.hot = nil; wake() } }
    private func arrow(_ code: Int64) {
        var first = !keys
        if first {
            keys = true; engaged = false
            if let h = view.hot, h < 10, canUse(h) { first = false } else { view.hot = canUse(want) ? want : 0 }
        }
        if code == 125 || code == 126 {
            if kana.punctuation { leaveSymbols() } else { stepRow(code == 125 ? 1 : -1) }
        } else {
            var h = view.hot ?? 0
            if !first { let by = code == 124 ? 1 : 9; repeat { h = (h + by) % 10 } while !canUse(h) }
            view.hot = h
            if !kana.punctuation { want = h }
        }
        refresh()
    }
    private func key(_ code: Int64, _ text: String, shift: Bool, again: Bool) -> Bool {
        switch code {
        case 53:
            if again { return true }
            if kana.punctuation { leaveSymbols(); refresh() } else { dismiss() }
            return true
        case 123...126: if shift { return false }; arrow(code); return true
        case 36, 76: if !keys { return false }; if !again, let h = view.hot { act(h) }; return true
        case 51, 117:
            if keys { erase(); return true }
            if kana.pending.isEmpty || code == 117 { return false }
            clearPending(); refresh(); return true
        default: break
        }
        guard text.count == 1, let c = text.first else { return false }
        if c == "!" || c == "?" || c == "！" || c == "？" {
            if !again { engaged = false; endKeys(); emit(finishSymbol(c == "!" || c == "！" ? "！" : "？")); refresh() }
            return true
        }
        guard settings.romaji, !shift, ("a"..."z").contains(c) || c == "-" || c == "'" else { return false }
        if again { return true }
        engaged = false; endKeys(); kana.punctuation = false
        var result: String
        if c == "-" || c == "'" {
            result = (kana.pending == "n" ? "ん" : "") + (c == "-" ? "ー" : "")
            clearPending()
        } else { result = kana.parse(c) }
        if !result.isEmpty { emit(kana.glyph(result)); view.pulse(kana.reveal(result)) }
        kana.selectPrefix(); refresh()
        return true
    }
    /// The self-test walks the arrow keys without a window.
    func testArrows(_ column: Int?) { keys = column != nil; want = column ?? 0; if column == nil { view.hot = nil } }
}
