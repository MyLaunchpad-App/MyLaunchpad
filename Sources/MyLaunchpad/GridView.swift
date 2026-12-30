import AppKit
import QuartzCore

@MainActor
final class GridView: NSView, NSTextFieldDelegate {
    private struct DragState {
        let id: String
        let tile: Tile
        let isFolder: Bool
        let fromFolder: Bool
        let grab: CGPoint
    }

    let nameField = NSTextField()
    let searchField = NSTextField()
    let searchIcon = NSImageView()
    var onClose: () -> Void = {}
    var onOpen: (AppItem) -> Void = { _ in }

    private let store = LayoutStore()
    private var columns = GridPrefs.columns
    private var rows = GridPrefs.rows
    private let base = CALayer()
    private let wall = CALayer()
    private let shade = CALayer()
    private let strip = CALayer()
    private let dotBox = CALayer()
    private let folderBox = CALayer()
    private let searchBack = CALayer()
    private let mark = CALayer()
    private let emptyNote = CALayer()
    private let hint = CALayer()
    private let panel = CALayer()

    private var area = CGSize.zero
    private var pixelScale: CGFloat = 2
    private var cell = CGSize(width: 100, height: 100)
    private var side: CGFloat = 64
    private var marginX: CGFloat = 80
    private let marginTop: CGFloat = 90
    private let marginBottom: CGFloat = 80

    private var shown: [ShownPage] = [ShownPage(real: nil, items: [])]
    private var tiles: [String: Tile] = [:]
    private var images: [String: CGImage] = [:]
    private var tried = Set<String>()
    private var iconTask: Task<Void, Never>?
    private var wallpaperURL: URL?
    private var page = 0
    private var query = ""
    private var results: [String] = []
    private var picked = 0
    private var savedPage = 0

    private var folderID: String?
    private var folderItems: [String] = []
    private var folderTiles: [String: Tile] = [:]
    private var folderCell = CGSize(width: 100, height: 100)
    private var folderSide: CGFloat = 64
    private var panelRect = CGRect.zero
    private var folderIndex = 0

    private var pressed: String?
    private var pressPoint = CGPoint.zero
    private var drag: DragState?
    private var dropIndex = 0
    private var mergeID: String?
    private var pendingIndex: Int?
    private var pendingTask: Task<Void, Never>?
    private var edgeTask: Task<Void, Never>?

    private var speed: CGFloat = 0
    private var lastScroll: TimeInterval = 0
    private var lastWheel: TimeInterval = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = base
        wantsLayer = true
        base.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        base.masksToBounds = true
        wall.contentsGravity = .resizeAspectFill
        wall.masksToBounds = true
        shade.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        strip.anchorPoint = .zero
        dotBox.anchorPoint = .zero
        folderBox.isHidden = true
        panel.backgroundColor = NSColor.white.withAlphaComponent(0.2).cgColor
        panel.cornerRadius = 28
        panel.cornerCurve = .continuous
        folderBox.addSublayer(panel)
        for item in [wall, shade, searchBack, hint, emptyNote, strip, dotBox, folderBox] { base.addSublayer(item) }
        mark.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        mark.cornerRadius = 14
        mark.cornerCurve = .continuous
        mark.zPosition = -1
        mark.isHidden = true
        strip.addSublayer(mark)
        emptyNote.isHidden = true
        searchBack.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        searchBack.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        searchBack.borderWidth = 1
        searchBack.cornerRadius = 7
        searchBack.cornerCurve = .continuous

        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.focusRingType = .none
        nameField.textColor = .white
        nameField.alignment = .center
        nameField.font = .systemFont(ofSize: 26, weight: .medium)
        nameField.isHidden = true
        nameField.delegate = self

        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.textColor = .white
        searchField.font = .systemFont(ofSize: 14)
        searchField.cell?.usesSingleLineMode = true
        searchField.cell?.isScrollable = true
        searchField.setAccessibilityLabel("搜索")
        hint.opacity = 0.6
        searchField.delegate = self
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "搜索")
        searchIcon.contentTintColor = NSColor.white.withAlphaComponent(0.7)
    }

    required init?(coder: NSCoder) { return nil }

    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {}

    // MARK: Search

    var isRenaming: Bool { nameField.currentEditor() != nil }

    private var searchRect: CGRect {
        let width = min(320, max(200, side * 2.6))
        let height = max(24, side * 0.26)
        let iconMiddle = marginTop + (cell.height - Tile.block(side)) / 2 + side / 2
        let middle = min(70, max(38, iconMiddle - side * 0.9))
        return CGRect(x: (area.width - width) / 2, y: middle - height / 2, width: width, height: height)
    }

    private func placeHint() {
        let text = searchField.currentEditor()?.string ?? searchField.stringValue
        let bar = searchRect
        let middle = area.height - bar.midY
        let total = 22 + hint.bounds.width
        let start = text.isEmpty ? bar.midX - total / 2 : bar.minX + 8
        searchIcon.frame = NSRect(x: start, y: middle - 8, width: 16, height: 16)
        quiet {
            hint.isHidden = !text.isEmpty || searchField.isHidden
            hint.position = CGPoint(x: start + 22 + hint.bounds.width / 2, y: middle)
        }
    }

    func focusSearch() {
        guard !searchField.isHidden else { return }
        window?.makeFirstResponder(searchField)
        let end = (searchField.stringValue as NSString).length
        searchField.currentEditor()?.selectedRange = NSRange(location: end, length: 0)
    }

    private func showSearch(_ visible: Bool) {
        searchField.isHidden = !visible
        searchIcon.isHidden = !visible
        quiet { searchBack.isHidden = !visible }
        placeHint()
    }

    private func clearSearch() {
        window?.makeFirstResponder(self)
        searchField.stringValue = ""
        placeHint()
        guard !query.isEmpty else { return }
        query = ""
        results = []
        picked = 0
        page = savedPage
        reload(animated: false)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextField) === searchField, drag == nil else { return }
        placeHint()
        let next = AppScanner.plain(searchField.currentEditor()?.string ?? searchField.stringValue)
        guard next != query else { return }
        if query.isEmpty { savedPage = page }
        query = next
        picked = 0
        page = next.isEmpty ? savedPage : 0
        reload(animated: false)
    }

    private func rank(_ app: AppItem) -> Int? {
        if app.keys.contains(where: { $0.hasPrefix(query) }) { return 0 }
        if app.keys.dropLast().contains(where: { $0.contains(query) }) { return 1 }
        return nil
    }

    private func searchPages() -> [ShownPage] {
        var found: [(rank: Int, app: AppItem)] = []
        for app in store.apps.values {
            if let value = rank(app) { found.append((value, app)) }
        }
        found.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            let order = a.app.name.localizedStandardCompare(b.app.name)
            return order == .orderedSame ? a.app.id < b.app.id : order == .orderedAscending
        }
        results = found.map { $0.app.id }
        picked = min(picked, max(0, results.count - 1))
        if results.isEmpty { return [ShownPage(real: nil, items: [])] }
        return stride(from: 0, to: results.count, by: store.capacity).map { start in
            let part = results[start..<min(start + store.capacity, results.count)]
            return ShownPage(real: nil, items: part.map { Entry(id: $0, name: nil, apps: nil) })
        }
    }

    private func updateMark() {
        quiet {
            mark.isHidden = query.isEmpty || results.isEmpty
            emptyNote.isHidden = query.isEmpty || !results.isEmpty
            let spot = center(picked % store.capacity)
            let number = CGFloat(picked / store.capacity)
            mark.bounds = CGRect(x: 0, y: 0, width: cell.width - 12, height: cell.height - 6)
            mark.position = CGPoint(x: number * area.width + spot.x, y: area.height - spot.y)
        }
    }

    private func movePick(_ step: Int) {
        guard !results.isEmpty else { return }
        picked = min(max(0, picked + step), results.count - 1)
        let target = picked / store.capacity
        if target != page { go(to: target) }
        updateMark()
    }

    private func openPicked() {
        guard results.indices.contains(picked), let app = store.apps[results[picked]] else { return }
        onOpen(app)
    }

    // MARK: Opening

    func prepare(for screen: NSScreen) {
        let size = screen.frame.size
        let scale = screen.backingScaleFactor
        if size != area || scale != pixelScale {
            area = size
            pixelScale = scale
            let high = max(40, (size.height - marginTop - marginBottom) / CGFloat(rows))
            let wide = max(40, min(size.width * 0.84 / CGFloat(columns), high * 1.121))
            cell = CGSize(width: wide, height: high)
            marginX = (size.width - wide * CGFloat(columns)) / 2
            side = max(32, min(wide * 0.576, high * 0.646, 128))
            quiet {
                let full = CGRect(origin: .zero, size: size)
                wall.frame = full
                shade.frame = full
                folderBox.frame = full
                let bar = searchRect
                let low = size.height - bar.maxY
                searchBack.frame = CGRect(x: bar.minX, y: low, width: bar.width, height: bar.height)
                let letter = min(17, max(13, side * 0.15))
                let line = (letter * 1.45).rounded(.up)
                searchField.font = .systemFont(ofSize: letter)
                searchField.frame = NSRect(
                    x: bar.minX + 28, y: low + (bar.height - line) / 2, width: bar.width - 36, height: line
                )
                let hintWidth = letter * 2 + 6
                hint.bounds = CGRect(x: 0, y: 0, width: hintWidth, height: line)
                hint.contents = Render.label("搜索", width: hintWidth, height: line, scale: scale, size: letter)
                placeHint()
                emptyNote.frame = CGRect(x: size.width / 2 - 150, y: size.height / 2, width: 300, height: 24)
                emptyNote.contents = Render.label("没有找到应用", width: 300, height: 24, scale: scale)
                for tile in tiles.values { tile.root.removeFromSuperlayer() }
                tiles.removeAll()
            }
            reload(animated: false)
        }
        loadWallpaper(for: screen)
        refresh()
    }

    private func refresh() {
        Task {
            let found = await Task.detached(priority: .userInitiated) { AppScanner.scan() }.value
            guard drag == nil else { return }
            for app in found {
                guard let old = store.apps[app.id], old != app else { continue }
                images[app.id] = nil
                tried.remove(app.id)
                quiet {
                    for tile in Array(tiles.values) + Array(folderTiles.values) {
                        for picture in tile.pictures where picture.id == app.id {
                            picture.layer.contents = nil
                        }
                    }
                }
            }
            if store.update(found) { reload(animated: false) }
        }
    }

    private func loadWallpaper(for screen: NSScreen) {
        let url = NSWorkspace.shared.desktopImageURL(for: screen)
        guard url != wallpaperURL else { return }
        wallpaperURL = url
        quiet { wall.contents = nil }
        guard let url else { return }
        Task {
            let image = await Task.detached(priority: .userInitiated) { Wallpaper.blurred(url) }.value
            guard url == wallpaperURL else { return }
            guard let image else {
                wallpaperURL = nil
                return
            }
            quiet { wall.contents = image }
        }
    }

    var hiddenApps: [AppItem] {
        store.hidden.compactMap { store.apps[$0] }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func restore(_ ids: [String]) {
        store.setHidden(ids, false)
        reload(animated: false)
    }

    func setGrid(columns newColumns: Int, rows newRows: Int) {
        GridPrefs.save(columns: newColumns, rows: newRows)
        columns = newColumns
        rows = newRows
        store.setCapacity(newColumns * newRows)
        area = .zero
    }

    override func rightMouseDown(with event: NSEvent) {
        guard drag == nil, query.isEmpty, let id = itemID(at: point(event)),
              let app = store.apps[id] else { return }
        let item = NSMenuItem(title: "隐藏“\(app.name)”", action: #selector(hideApp(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = id
        let menu = NSMenu()
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func hideApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        closeFolder(animated: false)
        store.setHidden([id], true)
        reload(animated: true)
        CATransaction.flush()
    }

    func importLayout(from url: URL) throws -> String {
        let text = try store.importLayout(from: url)
        page = 0
        reload(animated: false)
        return text
    }

    func exportLayout(to url: URL) throws {
        try store.exportLayout(to: url)
    }

    func reset() {
        if drag != nil { cancelDrag() }
        closeFolder(animated: false)
        clearSearch()
        pressed = nil
        quiet { for tile in tiles.values { tile.icon.opacity = 1 } }
        settle(animated: false)
    }

    // MARK: Drawing

    private func quiet(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
    }

    private func smooth(_ animated: Bool, _ work: () -> Void) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.25)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        work()
        CATransaction.commit()
    }

    private func displayName(_ entry: Entry) -> String {
        entry.isFolder ? (entry.name ?? "") : (store.apps[entry.id]?.name ?? "")
    }

    private func reload(animated: Bool) {
        guard area.width > 0 else { return }
        shown = query.isEmpty ? store.shownPages() : searchPages()
        page = min(max(0, page), shown.count - 1)
        var alive = Set<String>()
        quiet {
            for entry in shown.flatMap({ $0.items }) {
                alive.insert(entry.id)
                let children = store.children(entry)
                let name = displayName(entry)
                let signature = Tile.sign(entry: entry, children: children, name: name)
                if tiles[entry.id]?.signature == signature { continue }
                tiles[entry.id]?.root.removeFromSuperlayer()
                let tile = Tile(entry: entry, children: children, name: name,
                                cell: cell, side: side, scale: pixelScale)
                tile.apply(images)
                tiles[entry.id] = tile
            }
            for id in Array(tiles.keys) where !alive.contains(id) {
                tiles[id]?.root.removeFromSuperlayer()
                if query.isEmpty { tiles[id] = nil }
            }
        }
        placeTiles(animated: animated)
        settle(animated: animated)
        updateMark()
        loadIcons()
    }

    private func center(_ slot: Int) -> CGPoint {
        CGPoint(
            x: marginX + (CGFloat(slot % columns) + 0.5) * cell.width,
            y: marginTop + (CGFloat(slot / columns) + 0.5) * cell.height
        )
    }

    private func adopt(_ item: CALayer, by parent: CALayer) {
        if item.superlayer === parent { return }
        quiet {
            var point = item.position
            if let old = item.superlayer { point = parent.convert(point, from: old) }
            parent.addSublayer(item)
            item.position = point
        }
    }

    private func placeTiles(animated: Bool) {
        smooth(animated) {
            for (number, content) in shown.enumerated() {
                for (index, entry) in content.items.enumerated() {
                    guard let tile = tiles[entry.id] else { continue }
                    var slot = index
                    if drag != nil, folderID == nil, number == page, index >= dropIndex { slot += 1 }
                    let spot = center(slot)
                    let position = CGPoint(x: CGFloat(number) * area.width + spot.x, y: area.height - spot.y)
                    let opacity: Float = slot < store.capacity ? 1 : 0
                    adopt(tile.root, by: strip)
                    if tile.fresh {
                        tile.fresh = false
                        quiet {
                            tile.root.position = position
                            tile.root.opacity = opacity
                        }
                    } else {
                        tile.root.position = position
                        tile.root.opacity = opacity
                    }
                }
            }
        }
    }

    private func updateDots() {
        quiet {
            let count = shown.count
            if dotBox.sublayers?.count ?? 0 != count {
                for dot in dotBox.sublayers ?? [] { dot.removeFromSuperlayer() }
                for _ in 0..<count {
                    let dot = CALayer()
                    dot.bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
                    dot.cornerRadius = 4
                    dotBox.addSublayer(dot)
                }
            }
            let start = area.width / 2 - CGFloat(count - 1) * 10
            for (index, dot) in (dotBox.sublayers ?? []).enumerated() {
                dot.position = CGPoint(x: start + CGFloat(index) * 20, y: 46)
                dot.backgroundColor = NSColor.white.withAlphaComponent(index == page ? 0.95 : 0.35).cgColor
            }
        }
    }

    private func nextIcon() -> AppItem? {
        let order = Array(shown[page...]) + Array(shown[..<page])
        for entry in order.flatMap({ $0.items }) {
            let ids = entry.isFolder ? store.children(entry) : [entry.id]
            for id in ids where !tried.contains(id) {
                if let app = store.apps[id] { return app }
            }
        }
        return nil
    }

    private func loadIcons() {
        guard iconTask == nil else { return }
        iconTask = Task {
            while let app = nextIcon() {
                tried.insert(app.id)
                let path = app.path
                let isCalendar = app.id == "com.apple.iCal"
                let image = await Task.detached(priority: .userInitiated) {
                    isCalendar ? Render.calendar() : Render.icon(path)
                }.value
                guard let image else { continue }
                images[app.id] = image
                quiet {
                    for tile in tiles.values { tile.apply(images) }
                    for tile in folderTiles.values { tile.apply(images) }
                }
            }
            iconTask = nil
        }
    }

    // MARK: Paging

    private func settle(animated: Bool, speed: CGFloat = 0) {
        let target = -CGFloat(page) * area.width
        let from = (strip.presentation() ?? strip).position.x
        quiet { strip.position = CGPoint(x: target, y: 0) }
        strip.removeAnimation(forKey: "slide")
        updateDots()
        let distance = target - from
        guard animated, abs(distance) > 0.5 else { return }
        let spring = CASpringAnimation(keyPath: "position.x")
        spring.fromValue = from
        spring.toValue = target
        spring.mass = 1
        spring.stiffness = 220
        spring.damping = 29
        spring.initialVelocity = min(max(speed / distance, 0), 20)
        spring.duration = spring.settlingDuration
        strip.add(spring, forKey: "slide")
    }

    private func go(to target: Int, speed: CGFloat = 0) {
        page = min(max(0, target), shown.count - 1)
        settle(animated: true, speed: speed)
    }

    func handleScroll(_ event: NSEvent) {
        guard folderID == nil, drag == nil, event.momentumPhase.isEmpty else { return }

        if event.phase.isEmpty {
            let x = event.scrollingDeltaX
            let y = event.scrollingDeltaY
            let delta = abs(x) > abs(y) ? x : y
            guard delta != 0, event.timestamp - lastWheel > 0.3 else { return }
            lastWheel = event.timestamp
            go(to: delta < 0 ? page + 1 : page - 1)
            return
        }

        if event.phase.contains(.began) {
            let now = (strip.presentation() ?? strip).position.x
            strip.removeAnimation(forKey: "slide")
            quiet { strip.position.x = now }
            speed = 0
            lastScroll = event.timestamp
        }
        if event.phase.contains(.began) || event.phase.contains(.changed) {
            let delta = event.scrollingDeltaX
            let x = strip.position.x
            let atEdge = x + delta > 0 || x + delta < -CGFloat(shown.count - 1) * area.width
            quiet { strip.position.x = x + (atEdge ? delta * 0.3 : delta) }
            let time = event.timestamp - lastScroll
            if time > 0.001 { speed = speed * 0.4 + delta / CGFloat(time) * 0.6 }
            lastScroll = event.timestamp
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            let moved = strip.position.x + CGFloat(page) * area.width
            if event.timestamp - lastScroll > 0.1 { speed = 0 }
            var target = page
            if moved < -area.width * 0.15 || (moved < 0 && speed < -300) { target += 1 }
            if moved > area.width * 0.15 || (moved > 0 && speed > 300) { target -= 1 }
            go(to: target, speed: speed)
        }
    }

    func handleKey(_ code: UInt16) -> Bool {
        switch code {
        case 53:
            if drag != nil {
                cancelDrag()
            } else if folderID != nil {
                closeFolder(animated: true)
            } else if !query.isEmpty {
                clearSearch()
                focusSearch()
            } else {
                onClose()
            }
            return true
        case 123, 124:
            guard drag == nil, folderID == nil else { return true }
            let step = code == 123 ? -1 : 1
            if query.isEmpty { go(to: page + step) } else { movePick(step) }
            return true
        case 125, 126:
            if folderID == nil, !query.isEmpty { movePick(code == 126 ? -columns : columns) }
            return true
        case 36, 76:
            if folderID == nil, !query.isEmpty { openPicked() }
            return true
        default:
            return false
        }
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        let raw = convert(event.locationInWindow, from: nil)
        return CGPoint(x: raw.x, y: bounds.height - raw.y)
    }

    private func gridSlot(_ point: CGPoint) -> Int {
        let column = min(max(0, Int((point.x - marginX) / cell.width)), columns - 1)
        let row = min(max(0, Int((point.y - marginTop) / cell.height)), rows - 1)
        return row * columns + column
    }

    private func folderCenter(_ slot: Int) -> CGPoint {
        CGPoint(
            x: panelRect.minX + (CGFloat(slot % columns) + 0.5) * folderCell.width,
            y: panelRect.minY + 20 + (CGFloat(slot / columns) + 0.5) * folderCell.height
        )
    }

    private func folderSlot(_ point: CGPoint) -> Int {
        let column = min(max(0, Int((point.x - panelRect.minX) / folderCell.width)), columns - 1)
        let row = max(0, Int((point.y - panelRect.minY - 20) / folderCell.height))
        return row * columns + column
    }

    private func itemID(at point: CGPoint) -> String? {
        if folderID != nil {
            guard panelRect.contains(point) else { return nil }
            let slot = folderSlot(point)
            guard folderItems.indices.contains(slot) else { return nil }
            let middle = folderCenter(slot)
            let near = abs(point.x - middle.x) < folderSide * 0.65
                && abs(point.y - middle.y) < folderCell.height * 0.45
            return near ? folderItems[slot] : nil
        }
        let slot = gridSlot(point)
        guard shown[page].items.indices.contains(slot) else { return nil }
        let middle = center(slot)
        let near = abs(point.x - middle.x) < side * 0.65 && abs(point.y - middle.y) < cell.height * 0.45
        return near ? shown[page].items[slot].id : nil
    }

    private func tile(_ id: String) -> Tile? {
        folderID == nil ? tiles[id] : folderTiles[id]
    }

    override func mouseDown(with event: NSEvent) {
        if folderID != nil {
            window?.makeFirstResponder(self)
        } else if searchField.currentEditor() == nil {
            focusSearch()
        }
        pressPoint = point(event)
        pressed = itemID(at: pressPoint)
        if let pressed { quiet { tile(pressed)?.icon.opacity = 0.65 } }
    }

    override func mouseDragged(with event: NSEvent) {
        let now = point(event)
        if drag != nil {
            updateDrag(now)
        } else if query.isEmpty, let id = pressed, hypot(now.x - pressPoint.x, now.y - pressPoint.y) > 5 {
            beginDrag(id)
            updateDrag(now)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if drag != nil {
            endDrag()
            pressed = nil
            return
        }
        let now = point(event)
        if let id = pressed {
            quiet { tile(id)?.icon.opacity = 1 }
            pressed = nil
            guard itemID(at: now) == id else { return }
            if folderID == nil, let entry = shown[page].items.first(where: { $0.id == id }), entry.isFolder {
                openFolder(entry)
            } else if let app = store.apps[id] {
                onOpen(app)
            }
            return
        }
        if folderID != nil {
            if !panelRect.contains(now) { closeFolder(animated: true) }
            return
        }
        if searchRect.contains(now) {
            focusSearch()
            return
        }
        let start = area.width / 2 - CGFloat(shown.count - 1) * 10
        let index = Int(((now.x - start) / 20).rounded())
        if abs(now.y - (area.height - 46)) < 14, shown.indices.contains(index) {
            go(to: index)
        } else {
            onClose()
        }
    }

    // MARK: Dragging

    private func beginDrag(_ id: String) {
        guard let tile = tile(id) else { return }
        let inFolder = folderID != nil
        var isFolder = false
        if inFolder {
            folderIndex = folderItems.firstIndex(of: id) ?? 0
            folderItems.removeAll { $0 == id }
            folderTiles[id] = nil
        } else {
            dropIndex = shown[page].items.firstIndex(where: { $0.id == id }) ?? 0
            isFolder = shown[page].items[dropIndex].isFolder
            shown[page].items.remove(at: dropIndex)
        }
        adopt(tile.root, by: base)
        let position = tile.root.position
        drag = DragState(
            id: id, tile: tile, isFolder: isFolder, fromFolder: inFolder,
            grab: CGPoint(x: pressPoint.x - position.x, y: pressPoint.y - (area.height - position.y))
        )
        quiet {
            tile.root.zPosition = 1000
            tile.icon.opacity = 0.9
        }
        smooth(true) { tile.root.transform = CATransform3DMakeScale(1.1, 1.1, 1) }
    }

    private func updateDrag(_ now: CGPoint) {
        guard let drag else { return }
        quiet {
            drag.tile.root.position = CGPoint(
                x: now.x - drag.grab.x, y: area.height - (now.y - drag.grab.y)
            )
        }

        if folderID != nil {
            if panelRect.contains(now) {
                let index = min(folderSlot(now), folderItems.count)
                if index != folderIndex {
                    folderIndex = index
                    placeFolderTiles(animated: true)
                }
                return
            }
            closeFolder(animated: true)
            dropIndex = shown[page].items.count
            placeTiles(animated: true)
        }

        if now.x < 36 || now.x > area.width - 36 {
            setMerge(nil)
            cancelPending()
            startEdge(now.x < 36 ? -1 : 1)
            return
        }
        edgeTask?.cancel()
        edgeTask = nil

        let items = shown[page].items
        let slot = gridSlot(now)
        if slot == dropIndex {
            setMerge(nil)
            cancelPending()
            return
        }
        let index = slot > dropIndex ? slot - 1 : slot
        guard index < items.count else {
            setMerge(nil)
            propose(items.count)
            return
        }
        let middle = center(slot)
        let dx = now.x - middle.x
        let dy = now.y - middle.y
        if !drag.isFolder, abs(dx) < side * 0.36, abs(dy) < side * 0.5 {
            cancelPending()
            setMerge(items[index].id)
        } else {
            setMerge(nil)
            propose(dx < 0 ? index : index + 1)
        }
    }

    private func setMerge(_ id: String?) {
        guard id != mergeID else { return }
        smooth(true) {
            if let old = mergeID { tiles[old]?.icon.transform = CATransform3DIdentity }
            if let id { tiles[id]?.icon.transform = CATransform3DMakeScale(1.2, 1.2, 1) }
        }
        mergeID = id
    }

    private func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
        pendingIndex = nil
    }

    private func propose(_ index: Int) {
        if index == dropIndex { cancelPending(); return }
        if index == pendingIndex { return }
        cancelPending()
        pendingIndex = index
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self, self.drag != nil else { return }
            self.dropIndex = index
            self.pendingIndex = nil
            self.placeTiles(animated: true)
        }
    }

    private func startEdge(_ direction: Int) {
        guard edgeTask == nil else { return }
        edgeTask = Task { [weak self] in
            while true {
                try? await Task.sleep(nanoseconds: 650_000_000)
                guard !Task.isCancelled, let self, self.drag != nil else { return }
                self.turnPage(direction)
            }
        }
    }

    private func turnPage(_ direction: Int) {
        let target = page + direction
        guard target >= 0 else { return }
        if target >= shown.count {
            guard !shown[page].items.isEmpty else { return }
            shown.append(ShownPage(real: nil, items: []))
        }
        page = target
        dropIndex = shown[page].items.count
        placeTiles(animated: true)
        settle(animated: true)
    }

    private func stopDragTasks() {
        edgeTask?.cancel()
        edgeTask = nil
        cancelPending()
    }

    private func endDrag() {
        guard let current = drag else { return }
        let index = pendingIndex ?? dropIndex
        let merge = mergeID
        stopDragTasks()
        setMerge(nil)
        drag = nil
        let tile = current.tile
        quiet {
            tile.root.zPosition = 0
            tile.icon.opacity = 1
        }
        smooth(true) { tile.root.transform = CATransform3DIdentity }

        if let folder = folderID {
            let spot = min(folderIndex, folderItems.count)
            let before = spot < folderItems.count ? folderItems[spot] : nil
            store.reorder(folder: folder, id: current.id, before: before)
            folderItems.insert(current.id, at: spot)
            folderTiles[current.id] = tile
            placeFolderTiles(animated: true)
            reload(animated: false)
            return
        }

        if let merge {
            store.merge(current.id, onto: merge)
        } else {
            let content = shown[page]
            let before = index < content.items.count ? content.items[index].id : nil
            store.move(current.id, toPage: content.real, before: before)
        }
        if merge != nil || current.fromFolder { quiet { tile.root.removeFromSuperlayer() } }
        if let home = store.shownPages().firstIndex(where: { content in
            content.items.contains { $0.id == current.id }
        }) { page = home }
        reload(animated: true)
    }

    private func cancelDrag() {
        guard let current = drag else { return }
        stopDragTasks()
        setMerge(nil)
        drag = nil
        pressed = nil
        quiet { current.tile.root.removeFromSuperlayer() }
        if !current.fromFolder { tiles[current.id] = nil }
        closeFolder(animated: false)
        reload(animated: true)
    }

    // MARK: Folder

    private func openFolder(_ entry: Entry) {
        window?.makeFirstResponder(self)
        showSearch(false)
        folderID = entry.id
        folderItems = store.children(entry)
        let lines = max(1, (folderItems.count + columns - 1) / columns)
        folderCell = CGSize(width: cell.width, height: min(cell.height, (area.height - 300) / CGFloat(lines)))
        folderSide = min(side, folderCell.height * 0.62)
        let height = CGFloat(lines) * folderCell.height + 40
        panelRect = CGRect(
            x: marginX, y: (area.height - height) / 2 + 20,
            width: cell.width * CGFloat(columns), height: height
        )
        quiet {
            panel.frame = CGRect(
                x: panelRect.minX, y: area.height - panelRect.maxY,
                width: panelRect.width, height: panelRect.height
            )
            for id in folderItems {
                let item = Entry(id: id, name: nil, apps: nil)
                let tile = Tile(entry: item, children: [], name: displayName(item),
                                cell: folderCell, side: folderSide, scale: pixelScale)
                tile.apply(images)
                folderTiles[id] = tile
            }
            folderBox.isHidden = false
        }
        placeFolderTiles(animated: false)
        smooth(true) {
            strip.opacity = 0.12
            dotBox.opacity = 0
        }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.85
        grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = 0.22
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        folderBox.add(group, forKey: "open")

        nameField.stringValue = entry.name ?? ""
        nameField.frame = NSRect(
            x: area.width / 2 - 250, y: area.height - panelRect.minY + 14, width: 500, height: 38
        )
        nameField.isHidden = false
    }

    private func placeFolderTiles(animated: Bool) {
        smooth(animated) {
            for (index, id) in folderItems.enumerated() {
                guard let tile = folderTiles[id] else { continue }
                let slot = drag != nil && index >= folderIndex ? index + 1 : index
                let spot = folderCenter(slot)
                let position = CGPoint(x: spot.x, y: area.height - spot.y)
                adopt(tile.root, by: folderBox)
                if tile.fresh {
                    tile.fresh = false
                    quiet { tile.root.position = position }
                } else {
                    tile.root.position = position
                }
            }
        }
    }

    private func closeFolder(animated: Bool) {
        guard folderID != nil else { return }
        window?.makeFirstResponder(self)
        folderID = nil
        nameField.isHidden = true
        quiet {
            folderBox.isHidden = true
            for tile in folderTiles.values { tile.root.removeFromSuperlayer() }
        }
        folderTiles.removeAll()
        folderItems.removeAll()
        showSearch(true)
        focusSearch()
        smooth(animated) {
            strip.opacity = 1
            dotBox.opacity = 1
        }
    }

    func endRename() { window?.makeFirstResponder(self) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard control === nameField, selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        endRename()
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard (notification.object as? NSTextField) === nameField, let folder = folderID else { return }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        store.rename(folder, to: name)
        if drag == nil { reload(animated: false) }
    }
}
