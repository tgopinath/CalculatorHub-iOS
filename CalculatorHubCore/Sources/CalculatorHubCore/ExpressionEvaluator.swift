import Foundation

public enum EvalResult: Equatable {
    case value(Decimal)
    case error(String)
}

/// Evaluates calculator input such as "12.5+3×4−10%" with exact decimal arithmetic.
/// × and ÷ bind tighter than + and −.
///
/// Percent follows the pocket-calculator convention:
///  - "200+10%" -> 220 (10% of the left operand)
///  - "200×10%" -> 20  (10% as 0.10)
///  - "10%"     -> 0.1
public enum ExpressionEvaluator {
    /// Beyond this the result is reported as too large rather than shown in a huge scale.
    static let limit = dec("1e30")

    public static let plus: Character = "+"
    public static let minus: Character = "−"
    public static let times: Character = "×"
    public static let divide: Character = "÷"
    public static let percent: Character = "%"
    public static let operators: Set<Character> = [plus, minus, times, divide]

    public static func evaluate(_ input: String) -> EvalResult {
        let tokens: [Tok]
        do { tokens = try tokenize(normalize(input)) } catch let e as CalcError { return .error(e.message) } catch { return .error("Invalid input") }
        if tokens.isEmpty { return .error("Enter a calculation") }
        do {
            var parser = Parser(tokens: tokens)
            let value = try parser.parseExpression()
            if value.absValue > limit { return .error("Number too large") }
            return .value(value)
        } catch CalcError.arithmetic {
            return .error("Can't divide by zero")
        } catch let e as CalcError {
            return .error(e.message)
        } catch {
            return .error("Invalid input")
        }
    }

    /// Formats a result for the display: plain digits, at most 12 fraction digits, no trailing zeros.
    public static func format(_ value: Decimal) -> String {
        let v = value.rounded(12, .halfEven)
        return v == 0 ? "0" : v.plainString
    }

    static func normalize(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "*", with: String(times))
            .replacingOccurrences(of: "/", with: String(divide))
            .replacingOccurrences(of: "-", with: String(minus))
            .replacingOccurrences(of: " ", with: "")
        while let last = out.last, operators.contains(last) { out.removeLast() }
        return out
    }

    enum Tok: Equatable {
        case num(Decimal)
        case op(Character)
        case pct
    }

    static func tokenize(_ s: String) throws -> [Tok] {
        var out: [Tok] = []
        var negateNext = false
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isASCII && (c.isNumber || c == ".") {
                let start = i
                while i < chars.count && chars[i].isASCII && (chars[i].isNumber || chars[i] == ".") { i += 1 }
                let text = String(chars[start..<i])
                try require(text.filter { $0 == "." }.count <= 1 && text != ".", "Invalid number")
                let normalized = text.hasSuffix(".") ? text + "0" : (text.hasPrefix(".") ? "0" + text : text)
                let v = dec(normalized)
                out.append(.num(negateNext ? -v : v))
                negateNext = false
                continue
            } else if c == percent {
                switch out.last { case .num?, .pct?: out.append(.pct); default: throw CalcError.invalid("Invalid input") }
            } else if operators.contains(c) {
                let prev = out.last
                let prevIsOp: Bool = { if case .op? = prev { return true }; return false }()
                if c == minus && (prev == nil || prevIsOp) && !negateNext {
                    negateNext = true // unary minus: "−5", "3×−2", "5−−3"
                } else {
                    try require(prev != nil && !prevIsOp && !negateNext, "Invalid input")
                    out.append(.op(c))
                }
            } else {
                throw CalcError.invalid("Invalid character")
            }
            i += 1
        }
        try require(!negateNext, "Invalid input")
        return out
    }

    // expression := term ((+|−) term)* ; term := factor ((×|÷) factor)* ; factor := number %*
    struct Parser {
        let tokens: [Tok]
        var pos = 0

        init(tokens: [Tok]) { self.tokens = tokens }

        func at(_ i: Int) -> Tok? { i < tokens.count ? tokens[i] : nil }

        mutating func factor(_ leftForPercent: Decimal?, additive: Bool) throws -> Decimal {
            guard case .num(var v)? = at(pos) else { throw CalcError.invalid("Invalid input") }
            pos += 1
            while at(pos) == .pct {
                pos += 1
                if additive, let left = leftForPercent { v = left * v / .hundred } else { v = v / .hundred }
            }
            return v
        }

        mutating func term(_ leftOfAdditive: Decimal?) throws -> Decimal {
            // A percent directly after + or − refers to the running total, but only when it is the whole term.
            let afterPct = at(pos + 2)
            let nextIsNotMulDiv: Bool = {
                guard let t = afterPct else { return true }
                if case .op(let c) = t { return c != times && c != divide }
                return false
            }()
            let single = at(pos + 1) == .pct && nextIsNotMulDiv
            var v = try factor(leftOfAdditive, additive: leftOfAdditive != nil && single)
            while true {
                guard case .op(let c)? = at(pos), c == times || c == divide else { break }
                pos += 1
                let rhs = try factor(nil, additive: false)
                if c == times { v = v * rhs } else {
                    if rhs == 0 { throw CalcError.arithmetic("div0") }
                    v = v / rhs
                }
            }
            return v
        }

        mutating func parseExpression() throws -> Decimal {
            var acc = try term(nil)
            while pos < tokens.count {
                guard case .op(let c) = tokens[pos] else { throw CalcError.invalid("Invalid input") }
                pos += 1
                let rhs = try term(acc)
                acc = c == plus ? acc + rhs : acc - rhs
            }
            return acc
        }
    }
}

/// Keypad editing rules, kept apart from the UI so they can be tested.
public enum CalculatorInput {
    public static func append(_ expr: String, _ key: Character) -> String {
        let ops = ExpressionEvaluator.operators
        let minus = ExpressionEvaluator.minus
        let plus = ExpressionEvaluator.plus
        let last = expr.last
        let currentNumber = String(expr.reversed().prefix(while: { ($0.isASCII && $0.isNumber) || $0 == "." }).reversed())
        if key.isASCII && key.isNumber {
            // Replace a lone leading zero ("0" -> "7") but keep "0." and "10".
            return currentNumber == "0" ? String(expr.dropLast()) + String(key) : expr + String(key)
        }
        if key == "." {
            if currentNumber.contains(".") { return expr }
            if currentNumber.isEmpty { return expr + "0." }
            return expr + "."
        }
        if key == "%" {
            if let last, (last.isASCII && last.isNumber) || last == "%" { return expr + "%" }
            return expr
        }
        if ops.contains(key) {
            guard let last else { return key == minus ? String(minus) : expr }
            if ops.contains(last) {
                // Allow "×−" / "÷−" for a negative number; otherwise swap the operator.
                if key == minus && last != minus && last != plus { return expr + String(key) }
                var trimmed = expr
                while let l = trimmed.last, ops.contains(l) { trimmed.removeLast() }
                if trimmed.isEmpty { return key == minus ? String(minus) : "" }
                return trimmed + String(key)
            }
            if last == "." { return expr + "0" + String(key) }
            return expr + String(key)
        }
        return expr
    }

    public static func backspace(_ expr: String) -> String { String(expr.dropLast()) }
}
