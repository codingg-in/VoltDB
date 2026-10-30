import Foundation

/// Applies only to outer SELECTs. Quoted text, comments and nested LIMITs
/// cannot be mistaken for an explicit limit on the result being displayed.
enum QueryFetchLimit {
    static var configuredLimit: Int? {
        let enabled = UserDefaults.standard.object(forKey: "VoltDB.truncateQueryResults") as? Bool ?? true
        return enabled ? defaultLimit : nil
    }

    static var defaultLimit: Int {
        let stored = UserDefaults.standard.integer(forKey: "VoltDB.queryResultLimit")
        return stored > 0 ? min(stored, 1_000_000) : 10_000
    }

    static func limitedSQL(_ sql: String, limit: Int) -> String? {
        guard limit > 0, limit < Int.max else { return nil }
        let chars = Array(sql)
        var tokens: [(word: String, position: Int)] = []
        var depth = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "#" || (c == "-" && i + 2 < chars.count && chars[i + 1] == "-" && chars[i + 2].isWhitespace) {
                while i < chars.count && chars[i] != "\n" { i += 1 }
            } else if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i = min(i + 2, chars.count)
            } else if c == "'" || c == "\"" || c == "`" {
                let quote = c
                i += 1
                while i < chars.count {
                    if chars[i] == "\\" { i += 2; continue }
                    if chars[i] == quote {
                        if i + 1 < chars.count && chars[i + 1] == quote { i += 2; continue }
                        i += 1
                        break
                    }
                    i += 1
                }
            } else if c == "(" { depth += 1; i += 1
            } else if c == ")" { depth -= 1; i += 1
            } else if c.isLetter || c == "_" {
                let start = i
                while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") { i += 1 }
                if depth == 0 { tokens.append((String(chars[start..<i]).uppercased(), start)) }
            } else { i += 1 }
        }
        guard let first = tokens.first,
              first.word == "SELECT" || first.word == "WITH",
              let selectIndex = tokens.firstIndex(where: { $0.word == "SELECT" }),
              !tokens.contains(where: { $0.word == "LIMIT" || $0.word == "INTO" }) else { return nil }
        // Locking clauses must follow LIMIT in MySQL.
        let suffix = tokens.dropFirst(selectIndex + 1).first { $0.word == "FOR" || $0.word == "LOCK" }?.position ?? chars.count
        return String(chars[..<suffix]) + "\nLIMIT \(limit + 1)\n" + String(chars[suffix...])
    }
}
