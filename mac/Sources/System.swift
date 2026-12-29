import AppKit
import ApplicationServices
import AVFoundation
import Carbon.HIToolbox

/// Typing into other apps. Events carry a mark so the wheel does not react to its own typing.
enum Keys {
    static let mark: Int64 = 0x4B4F5242
    private static func post(_ code: CGKeyCode, _ flags: CGEventFlags, _ units: [UniChar] = []) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
            e.flags = flags
            if !units.isEmpty { e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            e.setIntegerValueField(.eventSourceUserData, value: mark)
            e.post(tap: .cghidEventTap)
        }
    }
    static func tap(_ code: CGKeyCode, _ flags: CGEventFlags = []) { post(code, flags) }
    static func type(_ text: String) {
        let all = Array(text.utf16)
        for i in stride(from: 0, to: all.count, by: 16) { post(0, [], Array(all[i..<min(all.count, i + 16)])) }
    }
}

enum Permission {
    /// Accessibility access lets the app find the text cursor, watch keys while open, and type.
    static func ready(ask: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: ask] as CFDictionary)
    }
}

/// What accessibility says about the focused text field.
enum Focus {
    private static func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    static func element() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var found = get(system, kAXFocusedUIElementAttribute)
        if found == nil, let front = NSWorkspace.shared.frontmostApplication { // some apps answer only when asked directly
            let app = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.25)
            found = get(app, kAXFocusedUIElementAttribute)
        }
        guard let v = found, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        let e = v as! AXUIElement
        AXUIElementSetMessagingTimeout(e, 0.25)
        return e
    }
    static func isSecure(_ e: AXUIElement) -> Bool { get(e, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole }
    static func range(_ e: AXUIElement) -> CFRange? {
        guard let v = get(e, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var r = CFRange()
        return AXValueGetValue(v as! AXValue, .cfRange, &r) ? r : nil
    }
    static func bounds(_ e: AXUIElement, _ range: CFRange) -> CGRect? {
        var r = range, v: CFTypeRef?
        guard let asked = AXValueCreate(.cfRange, &r),
              AXUIElementCopyParameterizedAttributeValue(e, kAXBoundsForRangeParameterizedAttribute as CFString, asked, &v) == .success,
              let got = v, CFGetTypeID(got) == AXValueGetTypeID() else { return nil }
        var b = CGRect.zero
        return AXValueGetValue(got as! AXValue, .cgRect, &b) ? b : nil
    }
    static func text(_ e: AXUIElement, _ range: CFRange) -> String? {
        var r = range, v: CFTypeRef?
        guard let asked = AXValueCreate(.cfRange, &r), AXUIElementCopyParameterizedAttributeValue(e, kAXStringForRangeParameterizedAttribute as CFString, asked, &v) == .success else { return nil }
        return v as? String
    }
    static func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = get(e, kAXPositionAttribute), let s = get(e, kAXSizeAttribute), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var r = CGRect.zero
        return AXValueGetValue(p as! AXValue, .cgPoint, &r.origin) && AXValueGetValue(s as! AXValue, .cgSize, &r.size) ? r : nil
    }
    static func selectedText(_ e: AXUIElement) -> String? { get(e, kAXSelectedTextAttribute) as? String }
}

/// Speech through the Japanese voices that come with macOS.
final class Speech {
    private let synth = AVSpeechSynthesizer()
    private(set) var aloud = false // the last thing said was highlighted text, not a letter from the wheel
    /// Best first: natural female voices, then the rest.
    lazy var voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "ja-JP" }.sorted { score($0) > score($1) }
    private func score(_ v: AVSpeechSynthesisVoice) -> Int {
        let known = ["Kyoko": 3, "O-Ren": 2, "O-ren": 2, "Hattori": 1, "Otoya": 1][String(v.name.split(separator: " ").first ?? "")] ?? 0
        return known * 10 + v.quality.rawValue * 3 + (v.gender == .female ? 5 : 0)
    }
    func voice(_ id: String?) -> AVSpeechSynthesisVoice? { voices.first { $0.identifier == id } ?? voices.first }

    @discardableResult func say(_ text: String, _ s: Settings) -> Bool {
        guard let v = voice(s.voice) else { return false }
        stop()
        let u = AVSpeechUtterance(string: text)
        u.voice = v
        u.rate = s.slowly ? 0.32 : AVSpeechUtteranceDefaultSpeechRate
        aloud = false
        synth.speak(u)
        return true
    }
    /// Sent as katakana so that は is "ha", never the particle "wa", and drawn out a little to be heard clearly.
    func kana(_ text: String, _ s: Settings) { say(Kana.katakana(text) + "ー", s) }
    func read(_ text: String, _ s: Settings) -> Bool { let ok = say(text, s); aloud = ok; return ok }
    var speaking: Bool { synth.isSpeaking }
    func stop() { if synth.isSpeaking { synth.stopSpeaking(at: .immediate) } }

    static func isJapanese(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x3041...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xFF66...0xFF9D).contains($0.value) }
    }
    /// The highlighted text. Call off the main thread.
    static func highlighted() -> String? {
        if let f = Focus.element() {
            if Focus.isSecure(f) { return nil }
            if let s = Focus.selectedText(f), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        }
        // Some apps do not say what is highlighted. Ask them to copy it, then put the clipboard back as it was.
        for _ in 0..<60 where !CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: [.maskControl, .maskAlternate, .maskCommand, .maskShift]) { usleep(20_000) }
        let board = NSPasteboard.general
        let kept: [NSPasteboardItem] = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        let before = board.changeCount
        Keys.tap(CGKeyCode(kVK_ANSI_C), .maskCommand)
        for _ in 0..<25 where board.changeCount == before { usleep(20_000) }
        if board.changeCount == before { return nil }
        usleep(30_000)
        let text = board.string(forType: .string)
        board.clearContents()
        if !kept.isEmpty { board.writeObjects(kept) }
        return text
    }
}

/// A key that works everywhere.
struct Combo: Equatable {
    var code: UInt32, mods: UInt32, name: String
    static func == (a: Combo, b: Combo) -> Bool { a.code == b.code && a.mods == b.mods }
    static let defaults = [Combo(code: UInt32(kVK_ANSI_H), mods: UInt32(controlKey | optionKey), name: "H"),
                           Combo(code: UInt32(kVK_ANSI_K), mods: UInt32(controlKey | optionKey), name: "K"),
                           Combo(code: UInt32(kVK_ANSI_R), mods: UInt32(controlKey | optionKey), name: "R")]
    private static let functions: [Int: String] = [kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_Space: "Space"]
    private static let never = [kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter, kVK_Delete, kVK_ForwardDelete, kVK_Tab, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow]

    /// Function keys work alone. Anything you type with needs two modifiers, so it cannot get in the way.
    static func from(code: Int, mods: UInt32, typed: String) -> Combo? {
        if never.contains(code) { return nil }
        let held = [controlKey, optionKey, shiftKey, cmdKey].filter { mods & UInt32($0) != 0 }.count
        let named = functions[code]
        let alone = named != nil && code != kVK_Space
        if !alone && (held < 2 || mods & UInt32(controlKey | optionKey) == 0) { return nil }
        let name = named ?? typed.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : Combo(code: UInt32(code), mods: mods, name: name)
    }
    static func from(_ e: NSEvent) -> Combo? {
        var m = 0
        if e.modifierFlags.contains(.control) { m |= controlKey }
        if e.modifierFlags.contains(.option) { m |= optionKey }
        if e.modifierFlags.contains(.shift) { m |= shiftKey }
        if e.modifierFlags.contains(.command) { m |= cmdKey }
        return from(code: Int(e.keyCode), mods: UInt32(m), typed: e.charactersIgnoringModifiers ?? "")
    }
    var label: String { [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { mods & UInt32($0.0) != 0 }.map { $0.1 }.joined() + name }
    var saved: String { "\(mods),\(code),\(name)" }
    init(code: UInt32, mods: UInt32, name: String) { self.code = code; self.mods = mods; self.name = name }
    init?(saved: String?) {
        guard let p = saved?.split(separator: ",", maxSplits: 2), p.count == 3, let m = UInt32(p[0]), let c = Int(p[1]), let ok = Combo.from(code: c, mods: m, typed: String(p[2])) else { return nil }
        self = ok
    }
}

/// Claims the three shortcuts from macOS.
final class HotKeys {
    var pressed: ((Int) -> Void)?
    private var refs = [EventHotKeyRef?](repeating: nil, count: 3)
    private var handler: EventHandlerRef?
    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, info in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<HotKeys>.fromOpaque(info!).takeUnretainedValue().pressed?(Int(id.id))
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    /// Returns the shortcuts that could not be claimed.
    @discardableResult func claim(_ combos: [Combo]) -> [Combo] {
        release()
        var lost = [Combo]()
        for (i, c) in combos.enumerated() {
            if RegisterEventHotKey(c.code, c.mods, EventHotKeyID(signature: 0x4B4F5242, id: UInt32(i)), GetApplicationEventTarget(), 0, &refs[i]) != noErr { refs[i] = nil; lost.append(c) }
        }
        return lost
    }
    func release() { for i in 0..<3 { if let r = refs[i] { UnregisterEventHotKey(r); refs[i] = nil } } }
}

final class Settings {
    var typeface = "HiraginoSans-W6", theme = "system"
    var size = 100, opacity = 226
    var frosted = true, greyscale = false, readings = true, romaji = true, follow = true, slowly = false
    var voice: String?
    var combos = Combo.defaults
    var store: UserDefaults?

    func load(_ d: UserDefaults) {
        store = d
        if let v = d.string(forKey: "typeface"), WheelView.faces.contains(where: { $0.font == v }) { typeface = v }
        if let v = d.string(forKey: "theme"), ["system", "light", "dark"].contains(v) { theme = v }
        if let v = d.object(forKey: "size") as? Int { size = max(70, min(200, v)) }
        if let v = d.object(forKey: "opacity") as? Int { opacity = max(120, min(255, v)) }
        func flag(_ k: String, _ v: inout Bool) { if let b = d.object(forKey: k) as? Bool { v = b } }
        flag("frosted", &frosted); flag("greyscale", &greyscale); flag("readings", &readings)
        flag("romaji", &romaji); flag("follow", &follow); flag("slowly", &slowly)
        voice = d.string(forKey: "voice")
        for (i, k) in ["hiragana", "katakana", "readaloud"].enumerated() { if let c = Combo(saved: d.string(forKey: k)) { combos[i] = c } }
        if combos[0] == combos[1] || combos[0] == combos[2] || combos[1] == combos[2] { combos = Combo.defaults }
    }
    func save() {
        guard let d = store else { return }
        let all: [String: Any?] = ["typeface": typeface, "theme": theme, "size": size, "opacity": opacity, "frosted": frosted, "greyscale": greyscale, "readings": readings, "romaji": romaji, "follow": follow, "slowly": slowly, "voice": voice, "hiragana": combos[0].saved, "katakana": combos[1].saved, "readaloud": combos[2].saved]
        for (k, v) in all { d.set(v, forKey: k) }
    }
}

/// A short message near the top of the screen that fades by itself and never takes focus.
final class Toast {
    private var panel: NSPanel?, count = 0
    private(set) var last = ""
    func show(_ text: String) {
        last = text; count += 1
        let mine = count
        panel?.orderOut(nil)
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium); label.alignment = .center; label.isSelectable = false
        let fit = label.sizeThatFits(NSSize(width: 340, height: 400))
        let box = NSRect(x: 0, y: 0, width: ceil(fit.width) + 36, height: ceil(fit.height) + 24)
        let p = NSPanel(contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false; p.ignoresMouseEvents = true; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let back = NSVisualEffectView(frame: box)
        back.material = .hudWindow; back.state = .active; back.blendingMode = .behindWindow
        back.maskImage = NSImage(size: box.size, flipped: false) { r in NSColor.black.setFill(); NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12).fill(); return true }
        label.frame = NSRect(x: 18, y: 12, width: ceil(fit.width), height: ceil(fit.height))
        back.addSubview(label); p.contentView = back
        if let a = NSScreen.main?.visibleFrame { p.setFrameOrigin(NSPoint(x: a.midX - box.width / 2, y: a.maxY - box.height - 14)) }
        p.orderFrontRegardless(); panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.count == mine else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; p.animator().alphaValue = 0 }, completionHandler: { p.orderOut(nil) })
        }
    }
}
