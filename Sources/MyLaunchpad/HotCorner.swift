import AppKit

@MainActor
final class HotCorner {
    static let names = ["关闭", "左上角", "右上角", "左下角", "右下角"]

    var onHit: (NSScreen) -> Void = { _ in }
    private(set) var choice = UserDefaults.standard.integer(forKey: "hotCorner")
    private var monitor: Any?
    private var armed = true

    func choose(_ value: Int) {
        choice = value
        UserDefaults.standard.set(value, forKey: "hotCorner")
        start()
    }

    static func usedBySystem(_ index: Int) -> Bool {
        guard (1...4).contains(index) else { return false }
        let key = ["tl", "tr", "bl", "br"][index - 1]
        let dock = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(dock)
        let value = CFPreferencesCopyAppValue("wvous-\(key)-corner" as CFString, dock) as? Int
        return (value ?? (key == "br" ? 14 : 0)) > 1
    }

    func start() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        armed = true
        guard (1...4).contains(choice) else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.check()
        }
    }

    private func screen(within distance: CGFloat) -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { screen in
            let frame = screen.frame
            let x = choice == 1 || choice == 3 ? frame.minX : frame.maxX
            let y = choice == 1 || choice == 2 ? frame.maxY : frame.minY
            return abs(mouse.x - x) <= distance && abs(mouse.y - y) <= distance
        }
    }

    private func check() {
        guard armed else {
            if screen(within: 40) == nil { armed = true }
            return
        }
        guard screen(within: 3) != nil else { return }
        armed = false
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard let self else { return }
            if let screen = self.screen(within: 3) { self.onHit(screen) } else { self.armed = true }
        }
    }
}
