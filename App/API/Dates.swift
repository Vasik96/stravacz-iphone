import Foundation

let gregorian: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .autoupdatingCurrent
    c.firstWeekday = 2
    return c
}()

/// A calendar date without a time, like `java.time.LocalDate`.
struct LocalDay: Hashable, Comparable, CustomStringConvertible {
    let year: Int, month: Int, day: Int

    init?(year: Int, month: Int, day: Int) {
        let components = DateComponents(calendar: gregorian, year: year, month: month, day: day)
        guard components.isValidDate else { return nil }
        self.year = year; self.month = month; self.day = day
    }

    init(_ date: Date) {
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        year = c.year!; month = c.month!; day = c.day!
    }

    /// Parses `yyyy-MM-dd`.
    init?(iso: String) {
        guard let p = iso.captures(#"^(\d{4})-(\d{2})-(\d{2})$"#) else { return nil }
        self.init(year: Int(p[0])!, month: Int(p[1])!, day: Int(p[2])!)
    }

    /// The formats Strava uses: `dd.MM.yyyy`, `dd-MM.yyyy`, `d-M-yyyy`…
    init?(strava: String) {
        guard let p = strava.trimmed.captures(#"^(\d{1,2})[.-](\d{1,2})[.-](\d{4})$"#) else { return nil }
        self.init(year: Int(p[2])!, month: Int(p[1])!, day: Int(p[0])!)
    }

    /// `yyyyMMdd…`
    init?(compact: String) {
        guard let p = compact.captures(#"^(\d{4})(\d{2})(\d{2})"#) else { return nil }
        self.init(year: Int(p[0])!, month: Int(p[1])!, day: Int(p[2])!)
    }

    static var today: LocalDay { LocalDay(Date()) }

    var date: Date { gregorian.date(from: DateComponents(year: year, month: month, day: day))! }
    var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var weekStart: LocalDay { LocalDay(gregorian.dateInterval(of: .weekOfYear, for: date)!.start) }
    func adding(days: Int) -> LocalDay { LocalDay(gregorian.date(byAdding: .day, value: days, to: date)!) }

    static func < (a: LocalDay, b: LocalDay) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

struct YearMonth: Hashable, Comparable {
    let year: Int, month: Int

    init(_ day: LocalDay) { year = day.year; month = day.month }
    static var now: YearMonth { YearMonth(.today) }

    var firstDay: LocalDay { LocalDay(year: year, month: month, day: 1)! }
    func adding(months: Int) -> YearMonth {
        YearMonth(LocalDay(gregorian.date(byAdding: .month, value: months, to: firstDay.date)!))
    }

    static func < (a: YearMonth, b: YearMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }
}

/// Order deadline as the server sends it (local time of the canteen).
func parseDeadline(_ value: String) -> Date? {
    let v = value.trimmed
    var parts: (Int, Int, Int, Int, Int, Int)?
    if let p = v.captures(#"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?$"#) {
        parts = (Int(p[0])!, Int(p[1])!, Int(p[2])!, Int(p[3])!, Int(p[4])!, Int(p[5]) ?? 0)
    } else if let p = v.captures(#"^(\d{1,2})\.(\d{1,2})\.(\d{4})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?$"#) {
        parts = (Int(p[2])!, Int(p[1])!, Int(p[0])!, Int(p[3])!, Int(p[4])!, Int(p[5]) ?? 0)
    }
    guard let (y, mo, d, h, mi, s) = parts else { return nil }
    return gregorian.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))
}
