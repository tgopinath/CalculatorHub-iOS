import Foundation

/// A calendar date with no time or time zone (java.time.LocalDate), proleptic Gregorian.
public struct CivilDate: Hashable, Comparable, CustomStringConvertible {
    public let year: Int, month: Int, day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) { self.year = year; self.month = month; self.day = day }

    /// "yyyy-MM-dd"
    public init?(iso: String) {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), (1...CivilDate.daysIn(p[0], p[1])).contains(p[2]) else { return nil }
        self.init(p[0], p[1], p[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
    public static func daysIn(_ y: Int, _ m: Int) -> Int {
        switch m { case 2: return isLeap(y) ? 29 : 28; case 4, 6, 9, 11: return 30; default: return 31 }
    }

    /// Days since 1970-01-01 (Howard Hinnant's days_from_civil).
    public var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public init(epochDay z0: Int) {
        let z = z0 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// 1 = Monday … 7 = Sunday (ISO), like java.time.DayOfWeek.
    public var isoWeekday: Int { ((epochDay % 7 + 7) % 7 + 3) % 7 + 1 }
    public var isWeekend: Bool { isoWeekday >= 6 }

    public func plusDays(_ n: Int) -> CivilDate { CivilDate(epochDay: epochDay + n) }

    /// Adds months, clamping the day to the month's length (31 Jan + 1 month = 28/29 Feb).
    public func plusMonths(_ n: Int) -> CivilDate {
        let total = year * 12 + (month - 1) + n
        let y = Int((Double(total) / 12).rounded(.down))
        let m = total - y * 12 + 1
        return CivilDate(y, m, min(day, CivilDate.daysIn(y, m)))
    }

    var prolepticMonth: Int { year * 12 + month - 1 }

    public static func < (a: CivilDate, b: CivilDate) -> Bool { a.epochDay < b.epochDay }

    public static func daysBetween(_ a: CivilDate, _ b: CivilDate) -> Int { b.epochDay - a.epochDay }

    /// ChronoUnit.MONTHS.between: whole months, counting a month only once its day is reached.
    public static func monthsBetween(_ a: CivilDate, _ b: CivilDate) -> Int {
        let p1 = a.prolepticMonth * 32 + a.day
        let p2 = b.prolepticMonth * 32 + b.day
        return (p2 - p1) / 32
    }

    /// Today in the device's calendar.
    public static func today(_ calendar: Calendar = .current) -> CivilDate { CivilDate(Date(), calendar) }

    public init(_ date: Date, _ calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    /// Midday on this date in the given calendar (for date pickers).
    public func date(_ calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }
}

/// java.time.Period: years, months and days between two dates.
public struct Period: Equatable {
    public let years: Int, months: Int, days: Int

    public static func between(_ start: CivilDate, _ end: CivilDate) -> Period {
        var totalMonths = end.prolepticMonth - start.prolepticMonth
        var days = end.day - start.day
        if totalMonths > 0 && days < 0 {
            totalMonths -= 1
            days = CivilDate.daysBetween(start.plusMonths(totalMonths), end)
        } else if totalMonths < 0 && days > 0 {
            totalMonths += 1
            days -= CivilDate.daysIn(end.year, end.month)
        }
        return Period(years: totalMonths / 12, months: totalMonths % 12, days: days)
    }
}

// MARK: - Age

public struct AgeResult: Equatable {
    public let years: Int, months: Int, days: Int
    public let totalDays: Int, totalWeeks: Int, totalMonths: Int
    public let nextBirthday: CivilDate, daysToNextBirthday: Int, turningAge: Int
}

public enum AgeMath {
    /// Age on `asOf`. People born on 29 February celebrate on 28 February in non-leap years
    /// (the convention used for most Indian official documents).
    public static func age(dob: CivilDate, asOf: CivilDate) throws -> AgeResult {
        try require(!(dob > asOf), "Date of birth can't be after the 'age on' date")
        let p = Period.between(dob, asOf)
        var next = birthdayIn(dob, asOf.year)
        if next < asOf { next = birthdayIn(dob, asOf.year + 1) }
        let totalDays = CivilDate.daysBetween(dob, asOf)
        return AgeResult(years: p.years, months: p.months, days: p.days,
                         totalDays: totalDays, totalWeeks: totalDays / 7, totalMonths: CivilDate.monthsBetween(dob, asOf),
                         nextBirthday: next, daysToNextBirthday: CivilDate.daysBetween(asOf, next), turningAge: next.year - dob.year)
    }

    static func birthdayIn(_ dob: CivilDate, _ year: Int) -> CivilDate {
        if dob.month == 2 && dob.day == 29 && !CivilDate.isLeap(year) { return CivilDate(year, 2, 28) }
        return CivilDate(year, dob.month, dob.day)
    }
}

// MARK: - Dates

public struct DateDiff: Equatable {
    public let days: Int, weeks: Int, remainderDays: Int, period: Period, workingDays: Int, weekendDays: Int
}

public enum DateMath {
    /// Days from `start` to `end`. With `includeEnd` the end date counts too ("1 to 3 March" = 3 days).
    /// Working days are Monday–Friday in the same range; public holidays aren't known to the app.
    public static func difference(_ start: CivilDate, _ end: CivilDate, includeEnd: Bool) -> DateDiff {
        let (a, b) = end < start ? (end, start) : (start, end)
        let lastExclusive = includeEnd ? b.plusDays(1) : b
        let days = CivilDate.daysBetween(a, lastExclusive)
        let working = workingDaysBetween(a, lastExclusive)
        return DateDiff(days: days, weeks: days / 7, remainderDays: days % 7, period: Period.between(a, lastExclusive),
                        workingDays: working, weekendDays: days - working)
    }

    /// Monday–Friday count in [from, toExclusive). O(1) per call so large ranges are fine.
    public static func workingDaysBetween(_ from: CivilDate, _ toExclusive: CivilDate) -> Int {
        let total = CivilDate.daysBetween(from, toExclusive)
        if total <= 0 { return 0 }
        let fullWeeks = total / 7
        var count = fullWeeks * 5
        var d = from.plusDays(fullWeeks * 7)
        while d < toExclusive { if !d.isWeekend { count += 1 }; d = d.plusDays(1) }
        return count
    }

    /// Adds (or with negative `days` subtracts) calendar days, or working days when `skipWeekends`.
    public static func addDays(_ start: CivilDate, _ days: Int, skipWeekends: Bool) -> CivilDate {
        if !skipWeekends { return start.plusDays(days) }
        let step = days >= 0 ? 1 : -1
        var remaining = abs(days)
        var d = start
        while remaining > 0 { d = d.plusDays(step); if !d.isWeekend { remaining -= 1 } }
        return d
    }
}

// MARK: - Time

/// A clock time as seconds since midnight (java.time.LocalTime).
public struct ClockTime: Hashable {
    public let secondOfDay: Int
    public init(secondOfDay: Int) { self.secondOfDay = ((secondOfDay % 86_400) + 86_400) % 86_400 }
    public init(_ hour: Int, _ minute: Int, _ second: Int = 0) { self.init(secondOfDay: hour * 3600 + minute * 60 + second) }
    public var hour: Int { secondOfDay / 3600 }
    public var minute: Int { secondOfDay % 3600 / 60 }
    public var second: Int { secondOfDay % 60 }

    /// "HH:mm" or "HH:mm:ss" (java.time.LocalTime.toString without nanos).
    public var iso: String { second == 0 ? String(format: "%02d:%02d", hour, minute) : String(format: "%02d:%02d:%02d", hour, minute, second) }
    public init?(iso: String) {
        let p = iso.split(separator: ":").compactMap { Int($0) }
        guard p.count >= 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
        self.init(p[0], p[1], p.count > 2 ? p[2] : 0)
    }

    /// "9:05 PM" or "21:05".
    public func formatted(use24h: Bool) -> String {
        if use24h { return String(format: "%02d:%02d", hour, minute) }
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", h12, minute, hour < 12 ? "AM" : "PM")
    }
}

public enum TimeMath {
    /// Seconds from `start` to `end`; an end earlier than the start means the next day.
    public static func elapsed(_ start: ClockTime, _ end: ClockTime) -> Int {
        let s = end.secondOfDay - start.secondOfDay
        return s < 0 ? s + 86_400 : s
    }

    /// Clock time after adding signed seconds, plus how many days it rolled over (+1 = next day, −1 = previous).
    public static func addToClock(_ time: ClockTime, _ seconds: Int) -> (ClockTime, Int) {
        let total = time.secondOfDay + seconds
        let days = Int((Double(total) / 86_400).rounded(.down))
        return (ClockTime(secondOfDay: total - days * 86_400), days)
    }

    public static func toSeconds(_ h: Int, _ m: Int, _ s: Int) -> Int { h * 3600 + m * 60 + s }

    /// "26 h 03 m 09 s" style; negative values get a leading minus.
    public static func formatDuration(_ totalSeconds: Int) -> String {
        let negative = totalSeconds < 0
        let t = abs(totalSeconds)
        let h = t / 3600, m = t % 3600 / 60, s = t % 60
        var body = ""
        if h > 0 { body += "\(h) h " }
        if h > 0 || m > 0 { body += String(format: "%02d m ", m) }
        body += String(format: "%02d s", s)
        return (negative ? "−" : "") + body
    }
}
