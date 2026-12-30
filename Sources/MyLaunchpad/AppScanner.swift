import Foundation

struct AppItem: Equatable, Sendable {
    let id: String
    let name: String
    let path: String
    let stamp: Date?
    let keys: [String]
}

enum AppScanner {
    static func tidy(_ id: String) -> String {
        let home = NSHomeDirectory() + "/"
        return id.hasPrefix(home) ? "~/" + id.dropFirst(home.count) : id
    }

    static func plain(_ text: String) -> String {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil
        ).lowercased()
        return String(folded.filter { !$0.isWhitespace && $0 != "'" && $0 != "’" })
    }

    static func searchKeys(name: String, file: String) -> [String] {
        let latin = name.applyingTransform(.mandarinToLatin, reverse: false) ?? name
        let initials = latin.split(whereSeparator: { $0.isWhitespace }).compactMap { $0.first }
        return [plain(name), plain(file), plain(latin), plain(String(initials))]
    }

    static func scan() -> [AppItem] {
        let fm = FileManager.default
        let roots = [
            "/Applications",
            "/System/Applications",
            "/System/Cryptexes/App/System/Applications",
            NSHomeDirectory() + "/Applications"
        ]
        var seen = Set<String>()
        var result: [AppItem] = []
        if let own = Bundle.main.bundleIdentifier { seen.insert(own) }
        seen.formUnion(["com.apple.launchpad.launcher", "com.apple.apps.launcher"])

        for root in roots where fm.fileExists(atPath: root) {
            guard let walker = fm.enumerator(
                at: URL(fileURLWithPath: root),
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in walker {
                guard url.pathExtension.lowercased() == "app" else { continue }
                walker.skipDescendants()
                let id = Bundle(url: url)?.bundleIdentifier ?? tidy(url.path)
                guard seen.insert(id).inserted else { continue }
                var name = fm.displayName(atPath: url.path)
                if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
                let plist = url.appendingPathComponent("Contents/Info.plist").path
                let modified = (try? fm.attributesOfItem(atPath: plist))?[.modificationDate] as? Date
                let stamp: Date? = id == "com.apple.iCal"
                    ? Calendar.current.startOfDay(for: Date()) : modified
                let file = url.deletingPathExtension().lastPathComponent
                result.append(AppItem(
                    id: id, name: name, path: url.path, stamp: stamp,
                    keys: searchKeys(name: name, file: file)
                ))
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
