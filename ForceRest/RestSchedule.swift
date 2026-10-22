import Foundation

/// Wall time selects a break; monotonic uptime measures its duration.
struct RestSchedule {
    private var lastRestedSlot: Date?
    private var deadline: TimeInterval?

    func durationDue(at date: Date, calendar: Calendar = .current) -> Int? {
        guard deadline == nil,
              let slot = calendar.dateInterval(of: .minute, for: date)?.start,
              slot != lastRestedSlot
        else { return nil }

        switch calendar.component(.minute, from: date) {
        case 57: return 180
        case 15, 45: return 30
        case 28: return 120
        default: return nil
        }
    }

    // Commit only after acquiring a display and its drawing context.
    mutating func begin(at date: Date, uptime: TimeInterval, duration: Int,
                        calendar: Calendar = .current) {
        lastRestedSlot = calendar.dateInterval(of: .minute, for: date)?.start
        deadline = uptime + TimeInterval(duration)
    }

    func secondsRemaining(at uptime: TimeInterval) -> Int? {
        guard let deadline else { return nil }
        return Int(max(0, ceil(deadline - uptime)))
    }

    mutating func end() {
        deadline = nil
    }
}
