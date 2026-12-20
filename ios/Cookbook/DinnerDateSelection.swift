import Foundation

enum DinnerDateSelection {
    static func initialDate(for proposedDate: Date, now: Date = .now, calendar: Calendar = .current) -> Date {
        // Keep the current-time default for today while preserving historical dates.
        if calendar.isDate(proposedDate, inSameDayAs: now) {
            return max(proposedDate, now)
        }
        return proposedDate
    }
}
