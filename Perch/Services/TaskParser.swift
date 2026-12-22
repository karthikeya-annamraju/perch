import Foundation

/// Reads a whole typed line: `#list` and `!priority` first, then dates from what is left.
struct TaskParser {
    enum Token { case date, list, priority }

    var dates = DateParser()

    private static let list = #"(?<!\S)#(\p{L}[\p{L}\p{M}\p{N}_-]{0,29})(?![^\s,.;])"#
    private static let priority = #"(?<!\S)!(high|h|medium|med|m|low|l|none)(?!\S)"#

    /// `ignoring` holds the kinds of token the user has said are just text.
    func parse(_ text: String, now: Date, ignoring: Set<Token> = []) -> ParsedTask {
        var rest = text
        let listName = ignoring.contains(.list) ? nil : Self.take(Self.list, from: &rest)
        let priorityName = ignoring.contains(.priority) ? nil : Self.take(Self.priority, from: &rest)?.lowercased()

        let title = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // "#home" on its own is a title, not a list with nothing in it.
        guard !title.isEmpty else { return ParsedTask(title: text.trimmingCharacters(in: .whitespacesAndNewlines)) }

        var result = ignoring.contains(.date) ? ParsedTask(title: title) : dates.parse(title, now: now)
        result.listName = listName
        result.priority = priorityName.map { name in
            name.hasPrefix("h") ? .high : name.hasPrefix("m") ? .medium : name.hasPrefix("l") ? .low : Priority.none
        }
        return result
    }

    /// The unfinished `#wor` at the end of the text, without its `#`.
    static func unfinishedList(in text: String) -> String? {
        guard let last = text.split(separator: " ", omittingEmptySubsequences: false).last, last.hasPrefix("#"), last.count > 1 else { return nil }
        return String(last.dropFirst())
    }

    /// Makes a name that can also be typed after `#`. Nil if nothing usable is left.
    static func listName(from text: String) -> String? {
        let name = text.replacingOccurrences(of: "#", with: "").split(whereSeparator: \.isWhitespace).joined(separator: "-")
        var probe = "#" + name
        return take(list, from: &probe) == name && !name.isEmpty ? name : nil
    }

    private static func take(_ pattern: String, from text: inout String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            assertionFailure("Bad pattern: \(pattern)")
            return nil
        }
        let source = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return nil }
        let found = source.substring(with: match.range(at: 1))
        text = source.replacingCharacters(in: match.range, with: " ")
        return found
    }
}
