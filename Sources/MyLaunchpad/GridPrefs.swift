import Foundation

enum GridPrefs {
    static let columnChoices = Array(5...10)
    static let rowChoices = Array(3...7)

    static var columns: Int { read("gridColumns", columnChoices, 7) }
    static var rows: Int { read("gridRows", rowChoices, 5) }

    static func save(columns: Int, rows: Int) {
        UserDefaults.standard.set(columns, forKey: "gridColumns")
        UserDefaults.standard.set(rows, forKey: "gridRows")
    }

    private static func read(_ key: String, _ choices: [Int], _ normal: Int) -> Int {
        let value = UserDefaults.standard.integer(forKey: key)
        return choices.contains(value) ? value : normal
    }
}
