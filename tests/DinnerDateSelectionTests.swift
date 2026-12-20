import Foundation

@main
struct DinnerDateSelectionTests {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func date(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        let now = date(20, 15)
        func selected(_ proposed: Date) -> Date {
            DinnerDateSelection.initialDate(for: proposed, now: now, calendar: calendar)
        }
        precondition(selected(date(19, 18)) == date(19, 18), "Historical dates should be preserved")
        precondition(selected(date(20, 12)) == now, "Today's earlier default should use the current time")
        precondition(selected(date(20, 18)) == date(20, 18), "Today's later default should be preserved")
        precondition(selected(date(21, 12)) == date(21, 12), "Future dates should be preserved")
        print("Dinner date selection checks passed")
    }
}
