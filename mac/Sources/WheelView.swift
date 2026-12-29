import AppKit
import CoreText

/// Geometry, drawing and motion, matching Wheel.cs. Everything is laid out in logical units (R = 160), y pointing down.
enum Ring {
    static let R: CGFloat = 160, rim: CGFloat = 158, hole: CGFloat = 48, seam: CGFloat = 100, gap: CGFloat = 4, corner: CGFloat = 7
    static let innerMid: CGFloat = 74, outerMid: CGFloat = 129

    static func polar(_ deg: CGFloat, _ rad: CGFloat) -> CGPoint {
        let a = deg * .pi / 180
        return CGPoint(x: rad * sin(a), y: -rad * cos(a))
    }
    static func mid(_ h: Int) -> CGPoint { polar(CGFloat(h % 10 - 2) * 36, h >= 10 ? innerMid : outerMid) }

    /// A ring segment with parallel sides and soft corners. Fractional slots glide between segments.
    static func wedge(_ slot: CGFloat, inner: Bool) -> CGPath {
        let r = inner ? hole : seam + gap / 2, t = inner ? seam - gap / 2 : rim, k: CGFloat = 0.45, c = corner
        let a = (slot - 2) * 36 - 18, b = a + 36
        func inset(_ q: CGFloat) -> CGFloat { asin(gap / 2 / q) * 180 / .pi }
        func arc(_ q: CGFloat) -> CGFloat { c / q * 180 / .pi }
        func rad(_ d: CGFloat) -> CGFloat { (d - 90) * .pi / 180 }
        let ai = a + inset(r), bi = b - inset(r), ao = a + inset(t), bo = b - inset(t), u = arc(r), v = arc(t)
        let p = CGMutablePath()
        p.addArc(center: .zero, radius: t, startAngle: rad(ao + v), endAngle: rad(bo - v), clockwise: false)
        p.addCurve(to: polar(b - inset(t - c), t - c), control1: polar(bo - v * k, t), control2: polar(b - inset(t - c * k), t - c * k))
        p.addLine(to: polar(b - inset(r + c), r + c))
        p.addCurve(to: polar(bi - u, r), control1: polar(b - inset(r + c * k), r + c * k), control2: polar(bi - u * k, r))
        p.addArc(center: .zero, radius: r, startAngle: rad(bi - u), endAngle: rad(ai + u), clockwise: true)
        p.addCurve(to: polar(a + inset(r + c), r + c), control1: polar(ai + u * k, r), control2: polar(a + inset(r + c * k), r + c * k))
        p.addLine(to: polar(a + inset(t - c), t - c))
        p.addCurve(to: polar(ao + v, t), control1: polar(a + inset(t - c * k), t - c * k), control2: polar(ao + v * k, t))
        p.closeSubpath()
        return p
    }
    static let tiles: [CGPath] = (0..<20).map { wedge(CGFloat($0 % 10), inner: $0 >= 10) }

    /// Slot under a point measured from the centre: 0-9 outer, 10-19 inner, nil for the open centre and outside.
    static func hit(_ p: CGPoint) -> Int? {
        let r = hypot(p.x, p.y)
        if r < hole || r > rim { return nil }
        let i = Int(floor(atan2(p.x, -p.y) * 5 / .pi + 12.5)) % 10
        return r < seam ? i + 10 : i
    }
}

struct RGB {
    var r: CGFloat, g: CGFloat, b: CGFloat
    init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { self.r = r; self.g = g; self.b = b }
    init(_ r: Int, _ g: Int, _ b: Int) { self.init(CGFloat(r) / 255, CGFloat(g) / 255, CGFloat(b) / 255) }
    func cg(_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: max(0, min(1, a))) }
    func mix(_ o: RGB, _ t: CGFloat) -> RGB { let t = max(0, min(1, t)); return RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }
    var luma: CGFloat {
        func f(_ x: CGFloat) -> CGFloat { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    func contrast(_ o: RGB) -> CGFloat { (max(luma, o.luma) + 0.05) / (min(luma, o.luma) + 0.05) }
    static let white = RGB(255, 255, 255), black = RGB(0, 0, 0)
}

struct Palette {
    let light: Bool
    let gutter, tile, tileLow, ink, touch, accent, onAccent: RGB
    init(light: Bool, accent wanted: RGB?) {
        self.light = light
        gutter = light ? RGB(100, 100, 106) : RGB(24, 24, 26)
        tile = light ? RGB(253, 253, 254) : RGB(64, 64, 68)
        tileLow = light ? RGB(234, 234, 237) : RGB(47, 47, 51)
        ink = light ? RGB(26, 26, 28) : RGB(250, 250, 250)
        touch = light ? .black : .white
        var a = wanted ?? (light ? RGB(44, 44, 48) : RGB(240, 240, 240))
        let against = light ? tileLow : RGB(24, 24, 26)
        for _ in 0..<12 where a.contrast(against) < 3 { a = a.mix(touch, 0.1) } // keep any accent visible on the tiles
        accent = a
        onAccent = RGB.white.contrast(a) >= 3.6 ? .white : RGB(18, 18, 20)
    }
}

final class WheelView: NSView {
    let kana: Kana
    var palette = Palette(light: false, accent: nil)
    var glassy = false
    var alpha: CGFloat = 0.886
    var open = false, labels = true, reduced = false
    var hot: Int?, pressed: Int?
    var scale: CGFloat = 1

    private(set) var shown: CGFloat = 0
    private var sel: CGFloat = 0, selTo: CGFloat = 0, labelsOn: CGFloat = 1, modeOn: CGFloat = 0
    private var heat = [CGFloat](repeating: 0, count: 20), push = [CGFloat](repeating: 0, count: 20)
    private var pulses = [CGFloat](repeating: 0, count: 20), turn = [CGFloat](repeating: 1, count: 20)
    private var now: [Cell], before = [Cell?](repeating: nil, count: 20)

    init(kana: Kana) {
        self.kana = kana
        now = (0..<20).map { kana.cell($0) }
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    // MARK: Type. Glyphs are outlines centred on their ink, so they scale and move smoothly.
    static let faces: [(name: String, font: String)] = [("Hiragino Sans", "HiraginoSans-W6"), ("Hiragino Sans Heavy", "HiraginoSans-W8"), ("Hiragino Maru Gothic", "HiraMaruProN-W4"), ("Hiragino Mincho", "HiraMinProN-W6")]
    var face = "HiraginoSans-W6" { didSet { outlines.removeAll() } }
    private var outlines: [String: CGPath] = [:]
    private func outline(_ text: String, label: Bool) -> CGPath {
        let key = (label ? "l" : "g") + text
        if let p = outlines[key] { return p }
        let font = label ? NSFont.systemFont(ofSize: 100, weight: .semibold) : NSFont(name: face, size: 100) ?? NSFont.systemFont(ofSize: 100, weight: .bold)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let raw = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &at)
            let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            for i in 0..<n {
                if let g = CTFontCreatePathForGlyph(used, glyphs[i], nil) { raw.addPath(g, transform: CGAffineTransform(translationX: at[i].x, y: at[i].y)) }
            }
        }
        let b = raw.boundingBoxOfPath
        guard !b.isNull else { outlines[key] = raw; return raw }
        // Fonts point up and the wheel points down. Labels share a baseline; kana centre on their ink.
        let dy = label ? (text.first!.isUppercase ? 35 : 26) : b.midY
        var m = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -b.midX, ty: dy)
        let p = raw.copy(using: &m)!
        outlines[key] = p
        return p
    }
    private func type(_ g: CGContext, _ text: String, label: Bool, x: CGFloat, y: CGFloat, size: CGFloat, color: RGB, opacity: CGFloat) {
        if text.isEmpty || opacity < 0.01 { return }
        g.saveGState()
        g.translateBy(x: x, y: y); g.scaleBy(x: size / 100, y: size / 100)
        g.addPath(outline(text, label: label)); g.setFillColor(color.cg(opacity)); g.fillPath()
        g.restoreGState()
    }

    // MARK: Motion. Everything eases toward a target, so any change can interrupt any other.
    private func ease(_ v: inout CGFloat, _ to: CGFloat, _ dt: CGFloat, _ tau: CGFloat) -> Bool {
        if v == to { return false }
        v += (to - v) * (1 - exp(-dt / tau))
        if abs(to - v) < 0.004 { v = to }
        return true
    }
    /// Call after any state change: animates only what is different.
    func sync(instant: Bool = false) {
        let at = (selTo.truncatingRemainder(dividingBy: 10) + 10).truncatingRemainder(dividingBy: 10)
        var d = CGFloat(kana.row) - at
        if d > 5 { d -= 10 }; if d < -5 { d += 10 }
        selTo += d
        for h in 0..<20 {
            let c = kana.cell(h)
            if c == now[h] { continue }
            before[h] = now[h]; now[h] = c; turn[h] = h < 5 ? -0.12 * CGFloat(h) : 0 // letters arrive a beat apart
        }
        if instant { _ = step(99) }
    }
    func settle() { sel = selTo; for h in 0..<20 { before[h] = nil; turn[h] = 1 } }
    func pulse(_ h: Int?) { if let h { pulses[h] = 1 } }
    func reset() { for h in 0..<20 { pulses[h] = 0; heat[h] = 0; push[h] = 0 } }

    /// Advance by dt seconds. False once everything has settled.
    func step(_ time: CGFloat) -> Bool {
        let dt = reduced ? 99 : time
        var busy = ease(&shown, open ? 1 : 0, dt, open ? 0.045 : 0.03)
        func go(_ moving: Bool) { if moving { busy = true } }
        go(ease(&sel, selTo, dt, 0.05))
        if sel == selTo && abs(sel) >= 10 { sel = (sel.truncatingRemainder(dividingBy: 10) + 10).truncatingRemainder(dividingBy: 10); selTo = sel }
        go(ease(&labelsOn, labels ? 1 : 0, dt, 0.05))
        go(ease(&modeOn, kana.punctuation ? 1 : 0, dt, 0.05))
        for h in 0..<20 {
            go(ease(&heat[h], h == hot ? 1 : 0, dt, h == hot ? 0.025 : 0.08))
            go(ease(&push[h], h == pressed ? 1 : 0, dt, h == pressed ? 0.02 : 0.07))
            go(ease(&pulses[h], 0, dt, 0.14))
            if turn[h] < 1 { turn[h] = min(1, turn[h] + dt / 0.15); busy = true }
        }
        return busy
    }
    private func smooth(_ t: CGFloat) -> CGFloat { let t = max(0, min(1, t)); return 1 - pow(1 - t, 3) }

    // MARK: Drawing
    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.translateBy(x: bounds.midX, y: bounds.midY)
        let grow = scale * (glassy ? 1 : 0.94 + 0.06 * shown) // the glass behind cannot grow, so neither do the tiles on it
        g.scaleBy(x: grow, y: grow)
        paint(g)
    }
    /// Draws around the origin, y pointing down, in logical units.
    func paint(_ g: CGContext) {
        func fill(_ p: CGPath, _ c: CGColor) { g.addPath(p); g.setFillColor(c); g.fillPath() }
        // A faint backing tints the seams, so the pointer never falls through between two segments.
        let seam = alpha * 0.3
        let tile = glassy ? pow(alpha, 3) * 0.62 : 1 - (1 - alpha) / (1 - seam)
        let disc = CGMutablePath()
        disc.addEllipse(in: CGRect(x: -Ring.rim, y: -Ring.rim, width: 2 * Ring.rim, height: 2 * Ring.rim))
        disc.addEllipse(in: CGRect(x: -Ring.hole, y: -Ring.hole, width: 2 * Ring.hole, height: 2 * Ring.hole))
        g.addPath(disc); g.setFillColor(palette.gutter.cg(seam)); g.fillPath(using: .evenOdd)

        for h in 0..<20 {
            let a = before[h] ?? now[h], b = now[h], t = smooth(turn[h])
            let live = (a.enabled ? 1 - t : 0) + (b.enabled ? t : 0)
            let bright = h >= 10 ? 0 : (a.quiet ? 0 : 1 - t) + (b.quiet ? 0 : t)
            fill(Ring.tiles[h], palette.tileLow.mix(palette.tile, bright).cg(tile * (0.45 + 0.55 * live)))
            if glassy {
                g.saveGState()
                g.addPath(Ring.tiles[h]); g.clip()
                g.addPath(Ring.tiles[h]); g.setStrokeColor(RGB.white.cg((palette.light ? 0.5 : 0.12) * live)); g.setLineWidth(1); g.strokePath()
                g.restoreGState()
            }
        }
        for h in 0..<20 {
            let lift = 0.13 * heat[h] * (now[h].enabled || h >= 10 ? 1 : 0) + 0.07 * push[h]
            if lift >= 0.004 { fill(Ring.tiles[h], palette.touch.cg(lift)) }
            if pulses[h] >= 0.01 { fill(Ring.tiles[h], palette.accent.cg(pulses[h])) }
        }
        fill(Ring.wedge(sel, inner: true), palette.accent.cg())

        for h in 0..<20 {
            let old = 1 - smooth(turn[h] * 1.6), fresh = smooth(turn[h])
            if let b = before[h], old > 0.01 { paintCell(g, h, b, opacity: old, away: 0) }
            paintCell(g, h, now[h], opacity: before[h] == nil ? 1 : fresh, away: before[h] == nil ? 0 : 1 - fresh)
        }
    }
    private func paintCell(_ g: CGContext, _ h: Int, _ c: Cell, opacity: CGFloat, away: CGFloat) {
        let inner = h >= 10
        var lit = pulses[h]
        if inner {
            let d = abs(((sel - CGFloat(h - 10)).truncatingRemainder(dividingBy: 10) + 10).truncatingRemainder(dividingBy: 10))
            lit = max(0, 1 - min(d, 10 - d))
        }
        var strength: CGFloat = !c.enabled ? 0.16 : inner ? 0.74 + 0.26 * max(lit, heat[h]) : c.quiet ? 0.66 + 0.34 * heat[h] : 1
        if inner { strength *= 1 - 0.55 * modeOn * (1 - max(lit, heat[h])) }
        let ink = palette.ink.mix(palette.onAccent, lit)
        // A hint appears only when you reach for it; the glyph makes room as it does.
        let tag: CGFloat = c.label.isEmpty || !c.enabled ? 0 : c.hintOnly ? heat[h] : labelsOn
        let q = Ring.mid(h), slide = Ring.polar(CGFloat(h % 10 - 2) * 36, -5 * away)
        let x = q.x + slide.x, y = q.y + slide.y
        let size = (inner ? 20 : 29) * c.size * (1 + 0.05 * heat[h] + 0.10 * pulses[h] - 0.07 * push[h])
        type(g, c.text, label: false, x: x, y: y - (inner ? 5.5 : 7) * tag, size: size, color: ink, opacity: strength * opacity)
        type(g, c.label, label: true, x: x, y: y + (inner ? 12 : 16), size: inner ? 10 : 12, color: ink, opacity: tag * opacity * (lit > 0.5 ? 0.9 : inner ? 0.82 * strength : 0.7))
    }

    // MARK: Mouse, passed on to the controller
    weak var mouse: WheelMouse?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    func slot(_ e: NSEvent) -> Int? {
        let p = convert(e.locationInWindow, from: nil)
        return Ring.hit(CGPoint(x: (p.x - bounds.midX) / scale, y: (p.y - bounds.midY) / scale))
    }
    override func mouseDown(with e: NSEvent) { mouse?.pressed(slot(e), e) }
    override func mouseUp(with e: NSEvent) { mouse?.released(slot(e), e) }
    override func mouseDragged(with e: NSEvent) { mouse?.moved(slot(e), e) }
    override func mouseMoved(with e: NSEvent) { mouse?.moved(slot(e), e) }
    override func mouseExited(with e: NSEvent) { mouse?.left() }
    override func rightMouseDown(with e: NSEvent) { mouse?.secondary(slot(e), e) }
    override func otherMouseDown(with e: NSEvent) { if e.buttonNumber == 2 { mouse?.middle(slot(e)) } }
    override func scrollWheel(with e: NSEvent) { mouse?.scrolled(slot(e), e) }
}

protocol WheelMouse: AnyObject {
    func pressed(_ h: Int?, _ e: NSEvent)
    func released(_ h: Int?, _ e: NSEvent)
    func moved(_ h: Int?, _ e: NSEvent)
    func left()
    func secondary(_ h: Int?, _ e: NSEvent)
    func middle(_ h: Int?)
    func scrolled(_ h: Int?, _ e: NSEvent)
}
