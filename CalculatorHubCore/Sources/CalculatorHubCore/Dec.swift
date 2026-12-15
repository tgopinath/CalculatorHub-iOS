import Foundation

/// The Android app uses java.math.BigDecimal; this port uses Foundation's `Decimal` (38 significant digits),
/// which keeps money exact (no 0.1 + 0.2 floating-point errors).
public enum CalcError: Error, Equatable, LocalizedError {
    /// A rule the inputs broke (Kotlin's IllegalArgumentException).
    case invalid(String)
    /// An undefined result such as dividing by zero (Kotlin's ArithmeticException).
    case arithmetic(String)

    public var message: String {
        switch self { case .invalid(let m), .arithmetic(let m): return m }
    }
    public var errorDescription: String? { message }
}

@inline(__always) func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw CalcError.invalid(message()) }
}

public enum Rounding {
    /// Ties to even (BigDecimal HALF_EVEN).
    case halfEven
    /// Ties away from zero (BigDecimal HALF_UP).
    case halfUp
    /// Towards positive infinity (BigDecimal CEILING).
    case ceiling

    var mode: NSDecimalNumber.RoundingMode {
        switch self { case .halfEven: return .bankers; case .halfUp: return .plain; case .ceiling: return .up }
    }
}

public extension Decimal {
    static let hundred: Decimal = 100

    /// `setScale(scale, mode)`: rounds to `scale` fraction digits.
    func rounded(_ scale: Int, _ mode: Rounding = .halfEven) -> Decimal {
        var source = self
        var result = Decimal()
        // NSDecimalRound's .up rounds towards +∞ for negatives too, so it is a true ceiling.
        NSDecimalRound(&result, &source, scale, mode.mode)
        return result
    }

    /// Two-decimal money value, ties to even (the Android app's `money()`).
    var money: Decimal { rounded(2, .halfEven) }

    var signum: Int { self > 0 ? 1 : (self < 0 ? -1 : 0) }
    var absValue: Decimal { self < 0 ? -self : self }

    /// Digits without exponent and without trailing fraction zeros ("12.5", "-0.001", "100").
    var plainString: String {
        var s = NSDecimalNumber(decimal: self).description(withLocale: Locale(identifier: "en_US_POSIX"))
        if s.contains("e") || s.contains("E") { s = Self.expand(s) }
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        if s == "-0" { s = "0" }
        return s
    }

    /// Whole-number part as Int (truncates).
    var intValue: Int { NSDecimalNumber(decimal: truncated).intValue }
    var truncated: Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, 0, .down)
        return result
    }
    var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }

    /// Number of digits before the point of |self| ≥ 1, or −(leading fraction zeros + 1) below 1: the power of ten of the first significant digit.
    var magnitude10: Int {
        let s = absValue.plainString
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        if intPart != "0" { return intPart.count - 1 }
        let frac = parts.count > 1 ? String(parts[1]) : ""
        let zeros = frac.prefix(while: { $0 == "0" }).count
        return -(zeros + 1)
    }

    /// Rounds to `digits` significant digits (BigDecimal.round(MathContext(digits))).
    func roundedSignificant(_ digits: Int, _ mode: Rounding = .halfEven) -> Decimal {
        if self == 0 { return 0 }
        return rounded(digits - 1 - magnitude10, mode)
    }

    private static func expand(_ s: String) -> String {
        // Fallback for exponent notation: rebuild the plain digits.
        let lower = s.lowercased()
        guard let e = lower.firstIndex(of: "e"), let exp = Int(lower[lower.index(after: e)...]) else { return s }
        var mantissa = String(lower[..<e])
        let negative = mantissa.hasPrefix("-")
        if negative { mantissa.removeFirst() }
        let dot = mantissa.firstIndex(of: ".")
        let intDigits = dot.map { mantissa.distance(from: mantissa.startIndex, to: $0) } ?? mantissa.count
        var digits = mantissa.replacingOccurrences(of: ".", with: "")
        var point = intDigits + exp
        if point <= 0 { digits = String(repeating: "0", count: -point + 1) + digits; point = 1 }
        if point >= digits.count { digits += String(repeating: "0", count: point - digits.count); return (negative ? "-" : "") + digits }
        let idx = digits.index(digits.startIndex, offsetBy: point)
        return (negative ? "-" : "") + digits[..<idx] + "." + digits[idx...]
    }
}

/// Builds a Decimal from text that is known to be valid (constants in code).
public func dec(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }

/// Number parsing and formatting shared by every tool (the Android app's NumberFormats).
public enum NumberFormats {
    private static let pattern = try! NSRegularExpression(pattern: #"^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$"#)

    /// Parses user input such as "1,23,456.7" or " 12 ". Returns nil when it isn't a number.
    public static func parse(_ input: String) -> Decimal? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "₹", with: "")
            .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "−", with: "-")
        if cleaned.isEmpty || cleaned == "-" || cleaned == "." { return nil }
        let range = NSRange(cleaned.startIndex..., in: cleaned)
        guard pattern.firstMatch(in: cleaned, range: range) != nil else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Indian digit grouping: 12,34,56,789.50
    public static func indian(_ value: Decimal, maxFractionDigits: Int = 2, minFractionDigits: Int = 0) -> String {
        let scaled = value.rounded(maxFractionDigits, .halfEven)
        let negative = scaled < 0
        let plain = scaled.absValue.plainString
        let parts = plain.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        var frac = parts.count > 1 ? String(parts[1]) : ""
        while frac.count < minFractionDigits { frac += "0" }
        var grouped = intPart
        if intPart.count > 3 {
            let last3 = String(intPart.suffix(3))
            var rest = Array(intPart.dropLast(3))
            var chunks: [String] = []
            while !rest.isEmpty {
                let take = min(2, rest.count)
                chunks.insert(String(rest.suffix(take)), at: 0)
                rest.removeLast(take)
            }
            grouped = chunks.joined(separator: ",") + "," + last3
        }
        return (negative ? "-" : "") + grouped + (frac.isEmpty ? "" : "." + frac)
    }

    public static func rupees(_ value: Decimal, fractionDigits: Int = 2) -> String {
        "₹" + indian(value, maxFractionDigits: fractionDigits, minFractionDigits: fractionDigits)
    }

    /// Plain decimal with the device locale's grouping, up to `maxFractionDigits`.
    public static func decimal(_ value: Double, maxFractionDigits: Int = 4) -> String {
        if value.isNaN || value.isInfinite { return "—" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = max(1, maxFractionDigits)
        f.minimumFractionDigits = 0
        f.roundingMode = .halfEven
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }
}

/// Form-field validation with user-facing messages (the Android app's Validate).
public struct FieldResult: Equatable {
    public let value: Decimal?
    public let error: String?
    public var isValid: Bool { error == nil && value != nil }
}

public enum Validate {
    public static func number(_ input: String, _ label: String, min: Decimal? = nil, max: Decimal? = nil,
                              allowZero: Bool = true, required: Bool = true) -> FieldResult {
        if input.trimmingCharacters(in: .whitespaces).isEmpty { return FieldResult(value: nil, error: required ? "Enter \(label)" : nil) }
        // Messages match the Android app word for word, e.g. "loan amount must be a number".
        let cap = label
        guard let v = NumberFormats.parse(input) else { return FieldResult(value: nil, error: "\(cap) must be a number") }
        if !allowZero && v == 0 { return FieldResult(value: nil, error: "\(cap) can't be zero") }
        if let min, v < min { return FieldResult(value: nil, error: "\(cap) must be at least \(min.plainString)") }
        if let max, v > max { return FieldResult(value: nil, error: "\(cap) must be at most \(max.plainString)") }
        return FieldResult(value: v, error: nil)
    }

    public static func positive(_ input: String, _ label: String, max: Decimal? = nil) -> FieldResult {
        number(input, label, min: 0, max: max, allowZero: false)
    }

    public static func nonNegative(_ input: String, _ label: String, max: Decimal? = nil) -> FieldResult {
        number(input, label, min: 0, max: max)
    }
}
