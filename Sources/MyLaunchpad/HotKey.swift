import AppKit
import Carbon.HIToolbox

struct KeyChoice {
    let code: UInt32
    let flags: UInt32
    let label: String
}

@MainActor
final class HotKey {
    var onPress: () -> Void = {}
    private var current: KeyChoice
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    var label: String { current.label }

    init() {
        let saved = UserDefaults.standard
        if let label = saved.string(forKey: "hotKeyLabel") {
            current = KeyChoice(
                code: UInt32(clamping: saved.integer(forKey: "hotKeyCode")),
                flags: UInt32(clamping: saved.integer(forKey: "hotKeyFlags")),
                label: label
            )
        } else {
            current = KeyChoice(code: 37, flags: UInt32(controlKey | optionKey), label: "⌃⌥L")
        }
    }

    func start() {
        if handler == nil {
            var spec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
            )
            let pointer = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
                guard let data else { return noErr }
                let owner = Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue()
                MainActor.assumeIsolated { owner.onPress() }
                return noErr
            }, 1, &spec, pointer, &handler)
        }
        _ = register(current)
    }

    func change(to choice: KeyChoice) -> Bool {
        guard register(choice) else {
            _ = register(current)
            return false
        }
        current = choice
        let saved = UserDefaults.standard
        saved.set(Int(choice.code), forKey: "hotKeyCode")
        saved.set(Int(choice.flags), forKey: "hotKeyFlags")
        saved.set(choice.label, forKey: "hotKeyLabel")
        return true
    }

    private func register(_ choice: KeyChoice) -> Bool {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        let id = EventHotKeyID(signature: 0x4D4C5044, id: 1)
        let status = RegisterEventHotKey(
            choice.code, choice.flags, id, GetApplicationEventTarget(), 0, &reference
        )
        return status == noErr
    }
}

@MainActor
final class KeyRecorder: NSView {
    private(set) var choice: KeyChoice?
    private let text = NSTextField(labelWithString: "")

    private static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
    ]
    private static let otherKeys: [UInt16: String] = [
        49: "空格", 123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    init(label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 230, height: 40))
        text.stringValue = label
        text.alignment = .center
        text.font = .systemFont(ofSize: 20, weight: .medium)
        text.frame = NSRect(x: 0, y: 6, width: 230, height: 28)
        addSubview(text)
    }

    required init?(coder: NSCoder) { return nil }

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    override func keyDown(with event: NSEvent) { _ = record(event) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self else { return false }
        return record(event)
    }

    private func record(_ event: NSEvent) -> Bool {
        let pressed = event.modifierFlags
        var flags = 0
        var symbols = ""
        if pressed.contains(.control) { flags |= controlKey; symbols += "⌃" }
        if pressed.contains(.option) { flags |= optionKey; symbols += "⌥" }
        if pressed.contains(.shift) { flags |= shiftKey; symbols += "⇧" }
        if pressed.contains(.command) { flags |= cmdKey; symbols += "⌘" }

        let name: String
        if let function = KeyRecorder.functionKeys[event.keyCode] {
            name = function
        } else {
            guard symbols.count >= 2 else { return false }
            if let other = KeyRecorder.otherKeys[event.keyCode] {
                name = other
            } else {
                let typed = (event.charactersIgnoringModifiers ?? "").uppercased()
                guard let first = typed.unicodeScalars.first, first.value > 32, first.value < 127 else {
                    return false
                }
                name = typed
            }
        }
        let result = KeyChoice(code: UInt32(event.keyCode), flags: UInt32(flags), label: symbols + name)
        choice = result
        text.stringValue = result.label
        return true
    }
}
