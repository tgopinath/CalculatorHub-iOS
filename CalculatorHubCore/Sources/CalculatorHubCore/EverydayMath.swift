import Foundation

// MARK: - Fuel

public enum EfficiencyUnit: String, CaseIterable, Identifiable {
    case kmPerLitre = "KmPerLitre", litresPer100Km = "LitresPer100Km"
    public var id: String { rawValue }
    public var label: String { self == .kmPerLitre ? "km/L" : "L/100 km" }
}

public struct FuelResult: Equatable {
    public let distance: Decimal, litres: Decimal, cost: Decimal, costPerKm: Decimal
}

public enum FuelMath {
    public static func calculate(distanceKm: Decimal, efficiency: Decimal, unit: EfficiencyUnit, pricePerLitre: Decimal, roundTrip: Bool) throws -> FuelResult {
        try require(distanceKm > 0, "Distance must be more than zero")
        try require(efficiency > 0, "Mileage must be more than zero")
        try require(pricePerLitre >= 0, "Fuel price can't be negative")
        let distance = roundTrip ? distanceKm * 2 : distanceKm
        let litres: Decimal = unit == .kmPerLitre ? distance / efficiency : distance * efficiency / .hundred
        let cost = litres * pricePerLitre
        return FuelResult(distance: distance, litres: litres.rounded(2, .halfEven), cost: cost.money, costPerKm: (cost / distance).money)
    }
}

// MARK: - BMI

public enum BmiCategory: String {
    case underweight = "Underweight", healthy = "Healthy weight", overweight = "Overweight", obese = "Obesity"
    public var label: String { rawValue }
}

public struct BmiResult: Equatable {
    public let bmi: Decimal, category: BmiCategory, healthyMinKg: Decimal, healthyMaxKg: Decimal
}

public enum BmiMath {
    public static let cmPerInch = dec("2.54")
    public static let kgPerLb = dec("0.45359237")

    /// BMI = kg / m². Categories are the WHO adult cut-offs (18.5 / 25 / 30).
    public static func calculate(heightCm: Decimal, weightKg: Decimal) throws -> BmiResult {
        try require(heightCm >= 50 && heightCm <= 272, "Height must be between 50 and 272 cm")
        try require(weightKg >= 2 && weightKg <= 635, "Weight must be between 2 and 635 kg")
        let m = heightCm / .hundred
        let m2 = m * m
        let bmi = (weightKg / m2).rounded(1, .halfEven)
        let category: BmiCategory
        if bmi < dec("18.5") { category = .underweight }
        else if bmi < 25 { category = .healthy }
        else if bmi < 30 { category = .overweight }
        else { category = .obese }
        return BmiResult(bmi: bmi, category: category,
                         healthyMinKg: (dec("18.5") * m2).rounded(1, .halfEven), healthyMaxKg: (dec("24.9") * m2).rounded(1, .halfEven))
    }

    public static func feetInchesToCm(_ feet: Decimal, _ inches: Decimal) -> Decimal { (feet * 12 + inches) * cmPerInch }
    public static func lbToKg(_ lb: Decimal) -> Decimal { lb * kgPerLb }
}

// MARK: - Electricity

/// A tariff slab: units above the previous slab up to `upTo` (nil = no upper limit) cost `rate` per unit.
public struct TariffSlab: Equatable, Codable {
    public let upTo: Decimal?
    public let rate: Decimal
    public init(upTo: Decimal?, rate: Decimal) { self.upTo = upTo; self.rate = rate }
}

public struct SlabCharge: Equatable {
    public let fromUnits: Decimal, toUnits: Decimal, rate: Decimal, amount: Decimal
}

public struct ElectricityResult: Equatable {
    public let slabCharges: [SlabCharge], energyCharge: Decimal, fixedCharge: Decimal, duty: Decimal, total: Decimal
}

public enum ElectricityMath {
    /// Telescopic billing: each slab's rate applies only to the units inside it. Duty is a percentage of the
    /// energy charge. Real bills may add fuel surcharges, subsidies or minimum charges that this estimate doesn't model.
    public static func calculate(units: Decimal, slabs: [TariffSlab], fixedCharge: Decimal, dutyPercent: Decimal) throws -> ElectricityResult {
        try require(units >= 0, "Units can't be negative")
        try require(!slabs.isEmpty, "Add at least one slab")
        try validateSlabs(slabs)
        var charges: [SlabCharge] = []
        var lower: Decimal = 0
        for slab in slabs {
            if units <= lower { break }
            let upper = slab.upTo.map { min($0, units) } ?? units
            let inSlab = upper - lower
            charges.append(SlabCharge(fromUnits: lower, toUnits: upper, rate: slab.rate, amount: (inSlab * slab.rate).money))
            guard let next = slab.upTo else { break }
            lower = next
        }
        let energy = charges.reduce(Decimal(0)) { $0 + $1.amount }.money
        let duty = (energy * dutyPercent / .hundred).money
        return ElectricityResult(slabCharges: charges, energyCharge: energy, fixedCharge: fixedCharge.money, duty: duty,
                                 total: (energy + fixedCharge + duty).money)
    }

    public static func validateSlabs(_ slabs: [TariffSlab]) throws {
        var prev: Decimal = 0
        for (i, s) in slabs.enumerated() {
            try require(s.rate >= 0, "Slab \(i + 1): rate can't be negative")
            if let upTo = s.upTo {
                try require(upTo > prev, "Slab \(i + 1): limit must be above \(prev.plainString)")
                prev = upTo
            } else {
                try require(i == slabs.count - 1, "Only the last slab can be open-ended")
            }
        }
    }
}

/// Saved slabs are stored as "upTo:rate;upTo:rate;-:rate" (− = open-ended), the Android app's format.
public enum SlabCodec {
    public static func encode(_ slabs: [TariffSlab]) -> String {
        slabs.map { ($0.upTo?.plainString ?? "-") + ":" + $0.rate.plainString }.joined(separator: ";")
    }

    public static func decode(_ s: String) -> [TariffSlab] {
        s.split(separator: ";").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.compactMap { part in
            let bits = part.split(separator: ":", omittingEmptySubsequences: false)
            guard bits.count == 2, let rate = NumberFormats.parse(String(bits[1])) else { return nil }
            return TariffSlab(upTo: bits[0] == "-" ? nil : NumberFormats.parse(String(bits[0])), rate: rate)
        }
    }
}

// MARK: - Salary

public enum TaxMode: String, CaseIterable, Identifiable {
    case none = "None", manual = "Manual", newRegime = "NewRegime"
    public var id: String { rawValue }
    public var label: String {
        switch self { case .none: return "No tax"; case .manual: return "Enter TDS"; case .newRegime: return "Estimate" }
    }
}

public struct SalaryInput: Equatable {
    public var basicMonthly: Decimal
    public var hraMonthly: Decimal
    public var otherAllowancesMonthly: Decimal
    /// Employee PF at 12% of basic.
    public var pfEnabled: Bool
    /// Statutory wage ceiling: PF on at most ₹15,000 basic (₹1,800/month).
    public var pfCapped: Bool
    public var professionalTaxMonthly: Decimal
    public var otherDeductionsMonthly: Decimal
    public var taxMode: TaxMode
    public var manualTdsMonthly: Decimal

    public init(basicMonthly: Decimal, hraMonthly: Decimal, otherAllowancesMonthly: Decimal, pfEnabled: Bool, pfCapped: Bool,
                professionalTaxMonthly: Decimal, otherDeductionsMonthly: Decimal, taxMode: TaxMode, manualTdsMonthly: Decimal = 0) {
        self.basicMonthly = basicMonthly; self.hraMonthly = hraMonthly; self.otherAllowancesMonthly = otherAllowancesMonthly
        self.pfEnabled = pfEnabled; self.pfCapped = pfCapped; self.professionalTaxMonthly = professionalTaxMonthly
        self.otherDeductionsMonthly = otherDeductionsMonthly; self.taxMode = taxMode; self.manualTdsMonthly = manualTdsMonthly
    }
}

public struct SalaryResult: Equatable {
    public let grossMonthly: Decimal, grossAnnual: Decimal
    public let pfMonthly: Decimal, professionalTaxMonthly: Decimal, otherDeductionsMonthly: Decimal
    public let taxMonthly: Decimal, taxAnnual: Decimal
    public let totalDeductionsMonthly: Decimal
    public let takeHomeMonthly: Decimal, takeHomeAnnual: Decimal
}

public enum SalaryMath {
    static let pfRate = dec("0.12")
    static let pfWageCeiling: Decimal = 15_000

    public static func calculate(_ i: SalaryInput) throws -> SalaryResult {
        for v in [i.basicMonthly, i.hraMonthly, i.otherAllowancesMonthly, i.professionalTaxMonthly, i.otherDeductionsMonthly, i.manualTdsMonthly] {
            try require(v >= 0, "Amounts can't be negative")
        }
        try require(i.basicMonthly > 0, "Basic salary must be more than zero")
        let gross = i.basicMonthly + i.hraMonthly + i.otherAllowancesMonthly
        let pfBase = i.pfCapped ? min(i.basicMonthly, pfWageCeiling) : i.basicMonthly
        let pf: Decimal = i.pfEnabled ? (pfBase * pfRate).rounded(0, .halfUp) : 0
        let annualTax: Decimal
        switch i.taxMode {
        case .none: annualTax = 0
        case .manual: annualTax = i.manualTdsMonthly * 12
        // Simplification: HRA and other allowances are fully taxable under the new regime; employee PF isn't deductible there.
        case .newRegime: annualTax = IncomeTaxNewRegime.tax(grossAnnual: gross * 12)
        }
        let taxMonthly = (annualTax / 12).money
        let deductions = pf + i.professionalTaxMonthly + i.otherDeductionsMonthly + taxMonthly
        let takeHome = gross - deductions
        return SalaryResult(grossMonthly: gross.money, grossAnnual: (gross * 12).money, pfMonthly: pf.money,
                            professionalTaxMonthly: i.professionalTaxMonthly.money, otherDeductionsMonthly: i.otherDeductionsMonthly.money,
                            taxMonthly: taxMonthly, taxAnnual: annualTax.money, totalDeductionsMonthly: deductions.money,
                            takeHomeMonthly: takeHome.money, takeHomeAnnual: (takeHome * 12).money)
    }
}

/// Income tax under India's new regime, slabs from Budget 2025 (FY 2025-26): standard deduction ₹75,000;
/// 0–4L nil, 4–8L 5%, 8–12L 10%, 12–16L 15%, 16–20L 20%, 20–24L 25%, above 24L 30%; section 87A rebate makes
/// tax nil up to ₹12L taxable income, with marginal relief just above it; 4% health & education cess.
/// Surcharge (income above ₹50L) is not included. An estimate, not a tax assessment.
public enum IncomeTaxNewRegime {
    public static let label = "New regime, FY 2025-26 slabs"
    public static let standardDeduction: Decimal = 75_000
    static let rebateLimit: Decimal = 1_200_000
    static let slabs: [(Decimal, Decimal)] = [(400_000, 0), (800_000, 5), (1_200_000, 10), (1_600_000, 15), (2_000_000, 20), (2_400_000, 25)]

    public static func taxableIncome(_ grossAnnual: Decimal) -> Decimal { max(grossAnnual - standardDeduction, 0) }

    public static func tax(grossAnnual: Decimal) -> Decimal {
        let taxable = taxableIncome(grossAnnual)
        var tax = slabTax(taxable)
        if taxable <= rebateLimit { tax = 0 } else { tax = min(tax, taxable - rebateLimit) } // marginal relief
        return (tax * dec("1.04")).rounded(0, .halfUp)
    }

    static func slabTax(_ taxable: Decimal) -> Decimal {
        var tax: Decimal = 0
        var lower: Decimal = 0
        for (upper, rate) in slabs {
            if taxable > lower { tax += (min(taxable, upper) - lower) * rate / .hundred }
            lower = upper
        }
        if taxable > lower { tax += (taxable - lower) * 30 / .hundred }
        return tax
    }
}

// MARK: - Currency

public enum CurrencyMath {
    /// Cross rate through the provider's base currency: amount × (to per base) / (from per base).
    public static func convert(_ amount: Decimal, fromPerBase: Decimal, toPerBase: Decimal) throws -> Decimal {
        try require(fromPerBase > 0 && toPerBase > 0, "Missing rate")
        return amount * toPerBase / fromPerBase
    }

    public static func rate(fromPerBase: Decimal, toPerBase: Decimal) -> Decimal { toPerBase / fromPerBase }
}
