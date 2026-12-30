import Foundation

struct Entry: Codable, Equatable {
    var id: String
    var name: String?
    var apps: [String]?
    var isFolder: Bool { apps != nil }
}

struct LayoutFile: Codable {
    var version: Int
    var pages: [[Entry]]
    var hidden: [String]? = nil
}

private struct OldItem: Decodable {
    let type: String
    let bundleID: String?
    let name: String?
    let pages: [[OldItem]]?
}

private struct OldPage: Decodable {
    let items: [OldItem]
}

private struct OldFile: Decodable {
    let pages: [OldPage]
}

struct LayoutProblem: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

struct ShownPage {
    var real: Int?
    var items: [Entry]
}

@MainActor
final class LayoutStore {
    private(set) var capacity = GridPrefs.columns * GridPrefs.rows
    private(set) var hidden = Set<String>()
    private var undo: (capacity: Int, before: [[Entry]], after: [[Entry]])?
    private(set) var apps: [String: AppItem] = [:]
    private(set) var pages: [[Entry]] = []
    private let file: URL
    private var canSave = true

    init() {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MyLaunchpad", isDirectory: true)
        file = dir.appendingPathComponent("layout.json")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard fm.fileExists(atPath: file.path) else { return }
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(LayoutFile.self, from: data) {
            pages = saved.pages.map { page in page.map { LayoutStore.clean($0) } }
            hidden = Set(saved.hidden ?? [])
        } else {
            let stamp = Int(Date().timeIntervalSince1970)
            let copy = dir.appendingPathComponent("layout-damaged-\(stamp).json")
            do { try fm.moveItem(at: file, to: copy) } catch { canSave = false }
        }
    }

    static func clean(_ entry: Entry) -> Entry {
        var copy = entry
        copy.id = AppScanner.tidy(copy.id)
        copy.apps = copy.apps?.map { AppScanner.tidy($0) }
        return copy
    }

    func children(_ entry: Entry) -> [String] {
        (entry.apps ?? []).filter { apps[$0] != nil && !hidden.contains($0) }
    }

    func isVisible(_ entry: Entry) -> Bool {
        if entry.isFolder { return !children(entry).isEmpty }
        return apps[entry.id] != nil && !hidden.contains(entry.id)
    }

    func shownPages() -> [ShownPage] {
        var result: [ShownPage] = []
        for (index, page) in pages.enumerated() {
            let items = page.filter { isVisible($0) }
            if !items.isEmpty { result.append(ShownPage(real: index, items: items)) }
        }
        return result.isEmpty ? [ShownPage(real: nil, items: [])] : result
    }

    func update(_ found: [AppItem]) -> Bool {
        guard !found.isEmpty else { return false }
        var fresh: [String: AppItem] = [:]
        for app in found { fresh[app.id] = app }
        var changed = fresh != apps
        apps = fresh

        var known = Set<String>()
        for entry in pages.joined() {
            if let inner = entry.apps { known.formUnion(inner) } else { known.insert(entry.id) }
        }
        let added = found.filter { !known.contains($0.id) }
        for app in added {
            if pages.isEmpty { pages.append([]) }
            if pages[pages.count - 1].filter({ isVisible($0) }).count >= capacity { pages.append([]) }
            pages[pages.count - 1].append(Entry(id: app.id, name: nil, apps: nil))
        }
        if !added.isEmpty { changed = true }
        if changed { finish() }
        return changed
    }

    private static func readPages(_ data: Data) throws -> [[Entry]] {
        if let own = try? JSONDecoder().decode(LayoutFile.self, from: data) { return own.pages }
        guard let old = try? JSONDecoder().decode(OldFile.self, from: data) else {
            throw LayoutProblem(text: "这个文件不是可以识别的布局文件。")
        }
        return old.pages.map { page in
            page.items.compactMap { item -> Entry? in
                if item.type == "folder" {
                    let inner = (item.pages ?? []).flatMap { $0 }.compactMap { $0.bundleID }
                    let title = item.name ?? ""
                    return Entry(
                        id: "folder-" + UUID().uuidString,
                        name: title.isEmpty ? "未命名文件夹" : title,
                        apps: inner.filter { !$0.isEmpty }
                    )
                }
                guard let id = item.bundleID, !id.isEmpty else { return nil }
                return Entry(id: id, name: nil, apps: nil)
            }
        }
    }

    func importLayout(from url: URL) throws -> String {
        let source = try Data(contentsOf: url)
        let raw = try LayoutStore.readPages(source)
        var seen = Set<String>()
        var fresh: [[Entry]] = []
        for page in raw {
            var kept: [Entry] = []
            for item in page {
                var entry = LayoutStore.clean(item)
                guard seen.insert(entry.id).inserted else { continue }
                if let inner = entry.apps {
                    let unique = inner.filter { seen.insert($0).inserted }
                    if unique.isEmpty { continue }
                    entry.apps = unique
                }
                kept.append(entry)
            }
            if !kept.isEmpty { fresh.append(kept) }
        }
        guard !fresh.isEmpty else { throw LayoutProblem(text: "这个布局文件里没有内容。") }

        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            let copy = file.deletingLastPathComponent()
                .appendingPathComponent("layout-before-import-\(stamp).json")
            try fm.copyItem(at: file, to: copy)
        }

        var wanted: [String] = []
        for entry in fresh.joined() { wanted += entry.apps ?? [entry.id] }
        let missing = wanted.filter { apps[$0] == nil }.count
        pages = fresh
        if let extra = (try? JSONDecoder().decode(LayoutFile.self, from: source))?.hidden {
            hidden = Set(extra)
        }
        let installed = apps.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        _ = update(installed)
        finish()

        let now = shownPages()
        let folders = now.flatMap { $0.items }.filter { $0.isFolder }.count
        return "现在共 \(now.count) 页，\(folders) 个文件夹。\n"
            + "按布局放好了 \(wanted.count - missing) 个应用。\n"
            + "这台电脑没有的 \(missing) 个应用已跳过，位置会保留。"
    }

    func exportLayout(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(LayoutFile(version: 1, pages: pages, hidden: hidden.sorted()))
        try data.write(to: url, options: .atomic)
    }

    func move(_ id: String, toPage real: Int?, before: String?) {
        guard let entry = take(id) else { return }
        if let real, pages.indices.contains(real) {
            if let before, let index = pages[real].firstIndex(where: { $0.id == before }) {
                pages[real].insert(entry, at: index)
            } else {
                pages[real].append(entry)
            }
        } else {
            pages.append([entry])
        }
        finish()
    }

    func setHidden(_ ids: [String], _ value: Bool) {
        if value { hidden.formUnion(ids) } else { hidden.subtract(ids) }
        finish()
    }

    func setCapacity(_ value: Int) {
        guard value != capacity else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let copy = file.deletingLastPathComponent()
            .appendingPathComponent("layout-before-grid-\(stamp).json")
        try? FileManager.default.copyItem(at: file, to: copy)

        var origin = (capacity: capacity, before: pages)
        if let undo, undo.after == pages { origin = (undo.capacity, undo.before) }
        capacity = value
        if origin.capacity == value {
            pages = origin.before
            undo = nil
            finish()
        } else {
            finish()
            undo = (origin.capacity, origin.before, pages)
        }
    }

    func merge(_ id: String, onto target: String) {
        guard id != target, let entry = take(id) else { return }
        for page in pages.indices {
            guard let index = pages[page].firstIndex(where: { $0.id == target }) else { continue }
            if pages[page][index].isFolder {
                pages[page][index].apps?.append(id)
            } else {
                pages[page][index] = Entry(
                    id: "folder-" + UUID().uuidString, name: "未命名文件夹", apps: [target, id]
                )
            }
            finish()
            return
        }
        pages.append([entry])
        finish()
    }

    func reorder(folder: String, id: String, before: String?) {
        for page in pages.indices {
            guard let index = pages[page].firstIndex(where: { $0.id == folder }),
                  var inner = pages[page][index].apps else { continue }
            inner.removeAll { $0 == id }
            let spot = before.flatMap { inner.firstIndex(of: $0) } ?? inner.count
            inner.insert(id, at: spot)
            pages[page][index].apps = inner
            finish()
            return
        }
    }

    func rename(_ folder: String, to name: String) {
        for page in pages.indices {
            if let index = pages[page].firstIndex(where: { $0.id == folder }) {
                pages[page][index].name = name
                finish()
                return
            }
        }
    }

    private func take(_ id: String) -> Entry? {
        for page in pages.indices {
            if let index = pages[page].firstIndex(where: { $0.id == id }) {
                return pages[page].remove(at: index)
            }
            for index in pages[page].indices {
                if let spot = pages[page][index].apps?.firstIndex(of: id) {
                    pages[page][index].apps?.remove(at: spot)
                    return Entry(id: id, name: nil, apps: nil)
                }
            }
        }
        return nil
    }

    private func finish() {
        for page in pages.indices {
            pages[page].removeAll { $0.apps?.isEmpty == true }
        }
        var page = 0
        while page < pages.count {
            while pages[page].filter({ isVisible($0) }).count > capacity,
                  let last = pages[page].lastIndex(where: { isVisible($0) }) {
                let entry = pages[page].remove(at: last)
                if page + 1 == pages.count { pages.append([]) }
                pages[page + 1].insert(entry, at: 0)
            }
            page += 1
        }
        pages.removeAll { $0.isEmpty }
        save()
    }

    private func save() {
        guard canSave else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(LayoutFile(version: 1, pages: pages, hidden: hidden.sorted()))
            try data.write(to: file, options: .atomic)
        } catch {
            NSLog("MyLaunchpad save failed: %@", error.localizedDescription)
        }
    }
}
