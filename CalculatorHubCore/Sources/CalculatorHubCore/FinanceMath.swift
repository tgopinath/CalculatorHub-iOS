import Foundation

// MARK: - EMI

public struct EmiRow: Equatable {
    public let month: Int
    public let emi: Decimal
    public let principal: Decimal
    public let interest: Decimal
    public let balance: Decimal
}

public struct EmiResult: Equatable {
    public let emi: Decimal
    public let totalInterest: Decimal
    public let totalPayment: Decimal
    public let schedule: [EmiRow]
}

public enum EmiCalculator {
    /// Reducing-balance EMI: E = P·i·(1+i)^n / ((1+i)^n − 1), i = annual rate / 12 / 100.
    /// The EMI is rounded to paise; the last instalment absorbs the rounding so the loan closes at exactly zero.
    public static func calculate(principal: Decimal, annualRatePercent: Decimal, months: Int) throws -> EmiResult {
        try require(principal > 0, "Loan amount must be more than zero")
        try require((1...600).contains(months), "Tenure must be between 1 month and 50 years")
        try require(annualRatePercent >= 0 && annualRatePercent <= .hundred, "Interest rate must be between 0 and 100%")
        let i = annualRatePercent / 1200
        let emi: Decimal
        if i == 0 {
            emi = (principal / Decimal(months)).money
        } else {
            let p = pow(1 + i, months)
            emi = (principal * i * p / (p - 1)).money
        }

        var rows: [EmiRow] = []
        rows.reserveCapacity(months)
        var balance = principal
        for m in 1...months {
            let interest = (balance * i).money
            var principalPart = emi - interest
            var pay = emi
            if m == months || principalPart > balance { principalPart = balance; pay = balance + interest }
            balance -= principalPart
            rows.append(EmiRow(month: m, emi: pay, principal: principalPart, interest: interest, balance: max(balance, 0).money))
            if balance <= 0 { break }
        }
        let totalPayment = rows.reduce(Decimal(0)) { $0 + $1.emi }
        return EmiResult(emi: emi, totalInterest: (totalPayment - principal).money, totalPayment: totalPayment.money, schedule: rows)
    }
}

// MARK: - GST

public enum GstMode: String, CaseIterable, Identifiable {
    case add = "ADD", remove = "REMOVE"
    public var id: String { rawValue }
}

public struct GstResult: Equatable {
    public let base: Decimal, gst: Decimal, total: Decimal, cgst: Decimal, sgst: Decimal, igst: Decimal
}

public enum GstCalculator {
    /// ADD: amount excludes GST. REMOVE: amount includes GST (base = amount × 100 / (100 + rate)).
    /// Intra-state supply splits GST equally into CGST + SGST; inter-state is all IGST.
    public static func calculate(amount: Decimal, ratePercent: Decimal, mode: GstMode, interState: Bool) throws -> GstResult {
        try require(amount >= 0, "Amount can't be negative")
        try require(ratePercent >= 0 && ratePercent <= .hundred, "GST rate must be between 0 and 100%")
        let base: Decimal
        let gst: Decimal
        switch mode {
        case .add:
            base = amount.money
            gst = (amount * ratePercent / .hundred).money
        case .remove:
            base = (amount * .hundred / (.hundred + ratePercent)).money
            gst = amount.money - base
        }
        let half = (gst / 2).money
        if interState { return GstResult(base: base, gst: gst, total: base + gst, cgst: 0, sgst: 0, igst: gst) }
        // CGST gets the extra paisa when GST is an odd number of paise, so the halves always add up.
        return GstResult(base: base, gst: gst, total: base + gst, cgst: gst - half, sgst: half, igst: 0)
    }
}

// MARK: - Discount

public struct DiscountResult: Equatable {
    public let finalPrice: Decimal, savings: Decimal, effectivePercent: Decimal, afterFirst: Decimal
}

public enum DiscountCalculator {
    /// Discount as a percent or a flat amount, then an optional extra percent on the reduced price.
    public static func calculate(price: Decimal, discount: Decimal, discountIsPercent: Bool, extraPercent: Decimal = 0) throws -> DiscountResult {
        try require(price > 0, "Price must be more than zero")
        try require(discount >= 0 && extraPercent >= 0, "Discounts can't be negative")
        let first: Decimal
        if discountIsPercent {
            try require(discount <= .hundred, "Discount can't be more than 100%")
            first = price * discount / .hundred
        } else {
            try require(discount <= price, "Discount can't be more than the price")
            first = discount
        }
        try require(extraPercent <= .hundred, "Extra discount can't be more than 100%")
        let afterFirst = price - first
        let final = afterFirst - afterFirst * extraPercent / .hundred
        let savings = price - final
        return DiscountResult(finalPrice: final.money, savings: savings.money,
                              effectivePercent: (savings * .hundred / price).rounded(2, .halfEven), afterFirst: afterFirst.money)
    }
}

// MARK: - Percentage

public enum PercentageMath {
    /// x% of y
    public static func percentOf(_ x: Decimal, _ y: Decimal) -> Decimal { x * y / .hundred }

    /// x is what percent of y
    public static func whatPercent(_ x: Decimal, _ y: Decimal) throws -> Decimal {
        if y == 0 { throw CalcError.arithmetic("Can't compare with zero") }
        return x * .hundred / y
    }

    /// Percent change from old to new (positive = increase).
    public static func change(_ old: Decimal, _ new: Decimal) throws -> Decimal {
        if old == 0 { throw CalcError.arithmetic("Starting value can't be zero") }
        return (new - old) * .hundred / old.absValue
    }

    /// Symmetric percentage difference: |a − b| / ((a + b) / 2).
    public static func difference(_ a: Decimal, _ b: Decimal) throws -> Decimal {
        let mean = (a + b) / 2
        if mean == 0 { throw CalcError.arithmetic("Average of the values can't be zero") }
        return (a - b).absValue * .hundred / mean.absValue
    }

    /// Original value before a percent increase (positive) or decrease (negative) produced `result`.
    public static func original(_ result: Decimal, _ changePercent: Decimal) throws -> Decimal {
        let factor = .hundred + changePercent
        if factor == 0 { throw CalcError.arithmetic("A 100% decrease has no original value") }
        return result * .hundred / factor
    }

    public static func applyChange(_ value: Decimal, _ changePercent: Decimal) -> Decimal { value + percentOf(changePercent, value) }
}

// MARK: - Tip

public struct TipResult: Equatable {
    public let tip: Decimal, total: Decimal, perPerson: Decimal, roundedUp: Bool
}

public enum TipCalculator {
    /// With `roundUp`, each person's share is rounded up to the next whole rupee and the tip grows to match.
    public static func calculate(bill: Decimal, tipPercent: Decimal, people: Int, roundUp: Bool) throws -> TipResult {
        try require(bill > 0, "Bill must be more than zero")
        try require(tipPercent >= 0 && tipPercent <= .hundred, "Tip must be between 0 and 100%")
        try require((1...1000).contains(people), "People must be between 1 and 1000")
        let tip = bill * tipPercent / .hundred
        let total = bill + tip
        var each = total / Decimal(people)
        if roundUp {
            each = each.rounded(0, .ceiling)
            let newTotal = each * Decimal(people)
            return TipResult(tip: (newTotal - bill).money, total: newTotal.money, perPerson: each.money, roundedUp: true)
        }
        return TipResult(tip: tip.money, total: total.money, perPerson: each.money, roundedUp: false)
    }
}
