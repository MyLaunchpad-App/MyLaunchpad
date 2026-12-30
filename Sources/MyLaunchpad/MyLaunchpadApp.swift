import AppKit
import ServiceManagement
import UniformTypeIdentifiers

final class LauncherWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let grid = GridView(frame: .zero)
    private let corner = HotCorner()
    private let hotKey = HotKey()
    private var busy = false
    private var hiddenList: [AppItem] = []
    private var window: LauncherWindow?
    private var monitor: Any?
    private var shown = false
    private var opening = false
    private var openCount = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        let frame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let window = LauncherWindow(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.hasShadow = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.delegate = self

        let box = NSView(frame: NSRect(origin: .zero, size: frame.size))
        box.wantsLayer = true
        grid.frame = box.bounds
        grid.autoresizingMask = [.width, .height]
        box.addSubview(grid)
        box.addSubview(grid.searchIcon)
        box.addSubview(grid.searchField)
        box.addSubview(grid.nameField)
        window.contentView = box
        self.window = window

        grid.onClose = { [weak self] in self?.hide() }
        grid.onOpen = { [weak self] app in self?.open(app) }
        corner.onHit = { [weak self] screen in
            guard let self, !self.shown, !self.busy else { return }
            self.show(on: screen, activate: false)
        }
        corner.start()
        hotKey.onPress = { [weak self] in
            guard let self, !self.busy else { return }
            if self.shown { self.hide() } else { self.show(activate: false) }
        }
        hotKey.start()

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { [weak self] event in
            guard let self, self.shown else { return event }
            if event.type == .scrollWheel {
                self.grid.handleScroll(event)
                return nil
            }
            if let editor = self.window?.firstResponder as? NSTextView {
                if editor.hasMarkedText() { return event }
                if self.grid.isRenaming {
                    guard event.keyCode == 53 else { return event }
                    self.grid.endRename()
                    return nil
                }
            }
            return self.grid.handleKey(event.keyCode) ? nil : event
        }
        if !startedAtLogin() { show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if busy { return false }
        if shown { hide() } else { show() }
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let choices = NSMenu()
        for (index, name) in HotCorner.names.enumerated() {
            let title = HotCorner.usedBySystem(index) ? name + "（系统已占用）" : name
            let item = NSMenuItem(title: title, action: #selector(pickCorner(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = index == corner.choice ? .on : .off
            choices.addItem(item)
        }
        let holder = NSMenuItem(title: "从屏幕角落打开", action: nil, keyEquivalent: "")
        holder.submenu = choices
        let menu = NSMenu()
        menu.addItem(holder)
        menu.addItem(numberMenu("每行图标数", GridPrefs.columnChoices, GridPrefs.columns, #selector(pickColumns(_:))))
        menu.addItem(numberMenu("每页行数", GridPrefs.rowChoices, GridPrefs.rows, #selector(pickRows(_:))))
        hiddenList = grid.hiddenApps
        if !hiddenList.isEmpty {
            let list = NSMenu()
            let names = ["全部恢复"] + hiddenList.map { "恢复“\($0.name)”" }
            for (index, name) in names.enumerated() {
                let item = NSMenuItem(title: name, action: #selector(restoreHidden(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                list.addItem(item)
            }
            let hiddenHolder = NSMenuItem(title: "已隐藏的应用", action: nil, keyEquivalent: "")
            hiddenHolder.submenu = list
            menu.addItem(hiddenHolder)
        }
        let entries: [(String, Selector)] = [
            ("设置快捷键（现在是 \(hotKey.label)）…", #selector(chooseHotKey)),
            ("登录时自动打开", #selector(toggleLogin)),
            ("导入布局…", #selector(importLayout)),
            ("导出布局…", #selector(exportLayout))
        ]
        for (title, action) in entries {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            if action == #selector(toggleLogin) {
                item.state = SMAppService.mainApp.status == .enabled ? .on : .off
            }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func pickCorner(_ sender: NSMenuItem) { corner.choose(sender.tag) }

    private func numberMenu(_ title: String, _ choices: [Int], _ now: Int, _ action: Selector) -> NSMenuItem {
        let list = NSMenu()
        for number in choices {
            let item = NSMenuItem(title: "\(number)", action: action, keyEquivalent: "")
            item.target = self
            item.tag = number
            item.state = number == now ? .on : .off
            list.addItem(item)
        }
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = list
        return holder
    }

    private func applyGrid(columns: Int, rows: Int) {
        guard !busy else { return }
        hide(leave: false)
        grid.setGrid(columns: columns, rows: rows)
        show()
    }

    @objc private func pickColumns(_ sender: NSMenuItem) {
        applyGrid(columns: sender.tag, rows: GridPrefs.rows)
    }

    @objc private func pickRows(_ sender: NSMenuItem) {
        applyGrid(columns: GridPrefs.columns, rows: sender.tag)
    }

    @objc private func restoreHidden(_ sender: NSMenuItem) {
        guard !busy else { return }
        if sender.tag == 0 {
            grid.restore(hiddenList.map { $0.id })
        } else if hiddenList.indices.contains(sender.tag - 1) {
            grid.restore([hiddenList[sender.tag - 1].id])
        }
        if !shown { show() }
    }

    private func startedAtLogin() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == 0x6F617070 else { return false }
        return event.paramDescriptor(forKeyword: 0x70726474)?.enumCodeValue == 0x6C676974
    }

    private func withPanel(_ work: () -> Void) {
        guard !busy else { return }
        busy = true
        hide(leave: false)
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
        work()
        busy = false
    }

    private func leaveQuietly() {
        if !shown, !busy, NSApp.isActive { NSApp.hide(nil) }
    }

    private func message(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    private var desktop: URL? {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    }

    @objc private func chooseHotKey() {
        withPanel {
            let recorder = KeyRecorder(label: hotKey.label)
            let alert = NSAlert()
            alert.messageText = "设置打开快捷键"
            alert.informativeText = "请直接按下新的组合键：至少两个修饰键（⌃ ⌥ ⇧ ⌘）加一个键，或者单独一个 F 键。"
            alert.accessoryView = recorder
            alert.addButton(withTitle: "保存")
            alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            alert.layout()
            alert.window.initialFirstResponder = recorder
            guard alert.runModal() == .alertFirstButtonReturn, let choice = recorder.choice else { return }
            if !hotKey.change(to: choice) {
                message("这个快捷键不能用", "它可能已被其他软件占用，原来的快捷键保持不变。")
            }
        }
        leaveQuietly()
    }

    @objc private func toggleLogin() {
        withPanel {
            let service = SMAppService.mainApp
            do {
                if service.status == .enabled {
                    try service.unregister()
                } else if Bundle.main.bundlePath.hasPrefix("/Applications/") {
                    try service.register()
                } else {
                    message("现在还不能开启", "请先把 MyLaunchpad 安装到“应用程序”文件夹，再开启这一项。")
                }
            } catch {
                message("设置没有成功", error.localizedDescription)
            }
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        }
        leaveQuietly()
    }

    @objc private func importLayout() {
        var done = false
        withPanel {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.directoryURL = desktop
            panel.message = "请选择布局文件"
            panel.prompt = "导入"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                let text = try grid.importLayout(from: url)
                message("导入完成", text)
                done = true
            } catch {
                message("导入没有成功", error.localizedDescription)
            }
        }
        if done { show() } else { leaveQuietly() }
    }

    @objc private func exportLayout() {
        withPanel {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.directoryURL = desktop
            panel.nameFieldStringValue = "MyLaunchpad布局.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try grid.exportLayout(to: url)
                message("导出完成", "布局文件已保存。")
            } catch {
                message("导出没有成功", error.localizedDescription)
            }
        }
        leaveQuietly()
    }

    func windowDidResignKey(_ notification: Notification) { hide(leave: !opening) }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard shown, let window else { return }
        let frame = window.frame
        if NSScreen.screens.contains(where: { $0.frame == frame }) { return }
        hide()
    }

    private func show(on target: NSScreen? = nil, activate: Bool = true) {
        guard let window else { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = target
                ?? NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main else { return }
        window.setFrame(screen.frame, display: true)
        grid.prepare(for: screen)
        shown = true
        window.alphaValue = 0
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if activate { NSApp.activate() }
        window.makeKeyAndOrderFront(nil)
        grid.focusSearch()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            window.animator().alphaValue = 1
        }
    }

    private func hide(leave: Bool = true) {
        guard shown else { return }
        shown = false
        opening = false
        grid.reset()
        window?.orderOut(nil)
        if leave, NSApp.isActive { NSApp.hide(nil) }
    }

    private func open(_ app: AppItem) {
        guard !opening else { return }
        opening = true
        openCount += 1
        let ticket = openCount
        let name = app.name
        NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: app.path),
            configuration: NSWorkspace.OpenConfiguration()
        ) { _, error in
            let text = error?.localizedDescription
            Task { @MainActor in
                self.closeAfterOpening(ticket)
                if let text {
                    NSApp.activate()
                    let alert = NSAlert()
                    alert.messageText = "无法打开“\(name)”"
                    alert.informativeText = text
                    alert.runModal()
                    return
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if !self.shown, NSApp.isActive { NSApp.hide(nil) }
            }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            self.closeAfterOpening(ticket)
        }
    }

    private func closeAfterOpening(_ ticket: Int) {
        if opening, ticket == openCount { hide(leave: false) }
    }

    private func makeMenu() {
        let main = NSMenu()
        let holder = NSMenuItem()
        let menu = NSMenu()
        menu.addItem(withTitle: "退出 MyLaunchpad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        holder.submenu = menu
        main.addItem(holder)
        let editHolder = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editHolder.submenu = edit
        main.addItem(editHolder)
        NSApp.mainMenu = main
    }
}

@main
enum MyLaunchpadMain {
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        app.run()
    }
}
