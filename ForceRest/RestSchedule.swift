import Foundation

struct RestRules {
    private static func target(_ text: Substring) -> DateComponents? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              let minute = Int(parts[1]), (0..<60).contains(minute),
              let second = Int(parts.count == 3 ? parts[2] : "0"), (0..<60).contains(second)
        else { return nil }
        var components = DateComponents(minute: minute, second: second)
        if parts[0] != "*" {
            guard let hour = Int(parts[0]), (0..<24).contains(hour) else { return nil }
            components.hour = hour
        }
        return components
    }

    struct Rule {
        let lead: Int
        let message: String
    }

    let entries: [DateComponents: Rule]

    init?(_ text: String) {
        var entries: [DateComponents: Rule] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            let fields = trimmed.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            guard fields.count == 3, let target = Self.target(fields[0]),
                  let lead = Int(fields[1]), lead > 0 else { return nil }
            entries[target] = Rule(lead: lead, message: String(fields[2]))
        }
        guard !entries.isEmpty else { return nil }
        self.entries = entries
    }

    static let defaultText = """
        # 休息结束时间   提前秒数   提示文案
        *:00    180 ～休息眼睛喝水！～
        *:15:30  30 ～休息眼睛喝水！～
        *:30    120 ～休息眼睛喝水！～
        *:45:30  30 ～休息眼睛喝水！～
        12:30    60 ～～吃饭吃饭！～～
        21:30    30 ～～下班下班！～～

        """

    private static let defaults = RestRules(defaultText)!

    static func load(from url: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".forcerest/config")) -> RestRules {
        do {
            let data = try Data(contentsOf: url)
            if let text = String(data: data, encoding: .utf8), let rules = RestRules(text) {
                return rules
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Create the configuration below on first launch.
        } catch {
            NSLog("Could not read rest configuration: %@", error.localizedDescription)
            return defaults
        }

        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try defaultText.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Could not write default rest configuration: %@", error.localizedDescription)
        }
        return defaults
    }
}

/// Wall time selects a break; monotonic uptime measures its remaining duration.
struct RestSchedule {
    struct Break {
        let end: Date
        let message: String
    }

    private let rules: RestRules
    private var lastEnd: Date?
    private(set) var active: Break?
    private var deadline: TimeInterval?

    init(rules: RestRules) {
        self.rules = rules
    }

    func due(at date: Date, calendar: Calendar = .current) -> Break? {
        guard active == nil else { return nil }
        var next: Break?
        for (target, rule) in rules.entries {
            guard let end = calendar.nextDate(after: date, matching: target, matchingPolicy: .strict),
                  end != lastEnd, end.timeIntervalSince(date) <= Double(rule.lead)
            else { continue }

            // Resolve overrides by the target's local time, even before the daily window opens.
            if target.hour == nil {
                var daily = target
                daily.hour = calendar.component(.hour, from: end)
                if rules.entries[daily] != nil { continue }
            }
            if let next, next.end <= end { continue }
            next = Break(end: end, message: rule.message)
        }
        return next
    }

    // Commit only after acquiring a display and its drawing context.
    mutating func begin(_ rest: Break, at date: Date, uptime: TimeInterval) {
        active = rest
        lastEnd = rest.end
        deadline = uptime + rest.end.timeIntervalSince(date)
    }

    func secondsRemaining(at uptime: TimeInterval) -> Int? {
        guard let deadline else { return nil }
        return Int(max(0, ceil(deadline - uptime)))
    }

    mutating func end() {
        active = nil
        deadline = nil
    }
}
