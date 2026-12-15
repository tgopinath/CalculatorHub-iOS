import XCTest
@testable import CalculatorHubCore

// Ported from the Android app's unit tests (apps/calculator-hub/src/test), same cases and expected values.

private func d(_ s: String) -> CivilDate { CivilDate(iso: s)! }
private func assertDec(_ expected: String, _ actual: Decimal, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(dec(expected), actual, file: file, line: line)
}
private func assertClose(_ expected: String, _ actual: Decimal, tolerance: String = "1e-20", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertLessThan((actual - dec(expected)).absValue, dec(tolerance), "\(actual) ≠ \(expected)", file: file, line: line)
}

final class ExpressionEvaluatorTests: XCTestCase {
    private func eval(_ s: String) -> String {
        switch ExpressionEvaluator.evaluate(s) {
        case .value(let v): return ExpressionEvaluator.format(v)
        case .error(let m): return "ERR:" + m
        }
    }

    func testArithmetic() {
        XCTAssertEqual("7", eval("3+4")); XCTAssertEqual("-1", eval("3−4"))
        XCTAssertEqual("12", eval("3×4")); XCTAssertEqual("0.75", eval("3÷4"))
    }
    func testPrecedence() { XCTAssertEqual("14", eval("2+3×4")); XCTAssertEqual("-10", eval("2−3×4")); XCTAssertEqual("5", eval("10÷4×2")) }
    func testExactDecimals() { XCTAssertEqual("0.3", eval("0.1+0.2")); XCTAssertEqual("0.333333333333", eval("1÷3")); XCTAssertEqual("1", eval("1÷3×3")) }
    func testDivideByZero() { XCTAssertEqual("ERR:Can't divide by zero", eval("5÷0")) }
    func testNegatives() { XCTAssertEqual("-5", eval("−5")); XCTAssertEqual("-6", eval("3×−2")); XCTAssertEqual("8", eval("5−−3")); XCTAssertEqual("-0.05", eval("−5%")) }
    func testPercent() {
        XCTAssertEqual("220", eval("200+10%")); XCTAssertEqual("180", eval("200−10%")); XCTAssertEqual("20", eval("200×10%"))
        XCTAssertEqual("0.1", eval("10%")); XCTAssertEqual("2000", eval("200÷10%"))
    }
    func testTrailingOperatorIgnored() { XCTAssertEqual("5", eval("5+")) }
    func testInvalidInput() {
        for s in ["5++3", "1.2.3", "%5", ""] { XCTAssertTrue(eval(s).hasPrefix("ERR"), s) }
    }
    func testLargeValues() {
        XCTAssertEqual("999999999999999999999", eval("999999999999999999998+1"))
        XCTAssertEqual("ERR:Number too large", eval("1000000000000000×1000000000000000×10"))
    }
    func testAsciiOperatorsAccepted() { XCTAssertEqual(.value(6), ExpressionEvaluator.evaluate("2*3")) }
}

final class CalculatorInputTests: XCTestCase {
    private func type(_ keys: String) -> String { keys.reduce("") { CalculatorInput.append($0, $1) } }

    func testLeadingZeroReplaced() { XCTAssertEqual("7", type("07")) }
    func testDecimalOnlyOncePerNumber() { XCTAssertEqual("1.25+3.5", type("1.2.5+3.5")) }
    func testDotStartsWithZero() { XCTAssertEqual("0.5", type(".5")) }
    func testOperatorSwap() { XCTAssertEqual("5×", type("5+×")) }
    func testNegativeAfterTimes() { XCTAssertEqual("5×−", type("5×−")) }
    func testNoOperatorAtStartExceptMinus() { XCTAssertEqual("", type("×")); XCTAssertEqual("−", type("−")) }
    func testPercentNeedsNumber() { XCTAssertEqual("5%", type("%5%")) }
    func testBackspace() { XCTAssertEqual("12", CalculatorInput.backspace("123")) }
}

final class EmiCalculatorTests: XCTestCase {
    func testStandardLoan() throws {
        // ₹10,00,000 at 9% p.a. for 20 years: EMI ₹8,997.26 (standard reducing-balance formula).
        let r = try EmiCalculator.calculate(principal: 1_000_000, annualRatePercent: 9, months: 240)
        assertDec("8997.26", r.emi)
        XCTAssertEqual(240, r.schedule.count)
        assertDec("0", r.schedule.last!.balance)
        // Principal parts add up to the loan exactly.
        assertDec("1000000", r.schedule.reduce(Decimal(0)) { $0 + $1.principal })
        XCTAssertEqual(r.totalPayment - 1_000_000, r.totalInterest)
    }
    func testZeroInterest() throws {
        let r = try EmiCalculator.calculate(principal: 12000, annualRatePercent: 0, months: 12)
        assertDec("1000", r.emi); assertDec("0", r.totalInterest)
    }
    func testOneMonth() throws { assertDec("10100", try EmiCalculator.calculate(principal: 10000, annualRatePercent: 12, months: 1).emi) }
    func testRejectsInvalid() {
        XCTAssertThrowsError(try EmiCalculator.calculate(principal: 0, annualRatePercent: 9, months: 12))
        XCTAssertThrowsError(try EmiCalculator.calculate(principal: 1000, annualRatePercent: -1, months: 12))
        XCTAssertThrowsError(try EmiCalculator.calculate(principal: 1000, annualRatePercent: 9, months: 0))
    }
}

final class GstCalculatorTests: XCTestCase {
    func testAddGstIntraState() throws {
        let r = try GstCalculator.calculate(amount: 1000, ratePercent: 18, mode: .add, interState: false)
        assertDec("180", r.gst); assertDec("1180", r.total); assertDec("90", r.cgst); assertDec("90", r.sgst); assertDec("0", r.igst)
    }
    func testRemoveGst() throws {
        let r = try GstCalculator.calculate(amount: 1180, ratePercent: 18, mode: .remove, interState: true)
        assertDec("1000", r.base); assertDec("180", r.gst); assertDec("180", r.igst)
    }
    func testOddPaiseSplitStillAddsUp() throws {
        let r = try GstCalculator.calculate(amount: dec("10.01"), ratePercent: 5, mode: .add, interState: false)
        XCTAssertEqual(r.gst, r.cgst + r.sgst)
    }
    func testZeroRate() throws { assertDec("500", try GstCalculator.calculate(amount: 500, ratePercent: 0, mode: .remove, interState: false).base) }
}

final class DiscountCalculatorTests: XCTestCase {
    func testPercentPlusExtra() throws {
        // 2000 −20% = 1600, then −10% = 1440. Effective 28%, not 30%.
        let r = try DiscountCalculator.calculate(price: 2000, discount: 20, discountIsPercent: true, extraPercent: 10)
        assertDec("1440", r.finalPrice); assertDec("560", r.savings); assertDec("28", r.effectivePercent)
    }
    func testFlatAmount() throws { assertDec("750", try DiscountCalculator.calculate(price: 1000, discount: 250, discountIsPercent: false).finalPrice) }
    func testRejectsTooLarge() {
        XCTAssertThrowsError(try DiscountCalculator.calculate(price: 100, discount: 150, discountIsPercent: true))
        XCTAssertThrowsError(try DiscountCalculator.calculate(price: 100, discount: 150, discountIsPercent: false))
    }
}

final class PercentageMathTests: XCTestCase {
    func testBasics() throws {
        assertDec("50", PercentageMath.percentOf(25, 200))
        assertDec("25", try PercentageMath.whatPercent(50, 200))
        assertDec("50", try PercentageMath.change(100, 150))
        assertDec("-20", try PercentageMath.change(100, 80))
    }
    func testDifference() throws { assertClose("40", try PercentageMath.difference(100, 150)) }
    func testOriginalBeforeIncreaseAndDecrease() throws {
        assertDec("100", try PercentageMath.original(118, 18))
        assertDec("200", try PercentageMath.original(150, -25))
    }
    func testZeroGuards() {
        XCTAssertThrowsError(try PercentageMath.whatPercent(5, 0))
        XCTAssertThrowsError(try PercentageMath.change(0, 5))
        XCTAssertThrowsError(try PercentageMath.original(5, -100))
    }
    func testChangeFromNegativeBase() throws { assertDec("50", try PercentageMath.change(-100, -50)) }
}

final class TipCalculatorTests: XCTestCase {
    func testSplit() throws {
        let r = try TipCalculator.calculate(bill: 1000, tipPercent: 10, people: 4, roundUp: false)
        assertDec("100", r.tip); assertDec("275", r.perPerson)
    }
    func testRoundUpRaisesTipToMatch() throws {
        // 1098.90 / 3 = 366.30 -> 367 each, total 1101, tip 102
        let r = try TipCalculator.calculate(bill: 999, tipPercent: 10, people: 3, roundUp: true)
        assertDec("367", r.perPerson); assertDec("1101", r.total); assertDec("102", r.tip)
    }
    func testRejectsZeroPeople() { XCTAssertThrowsError(try TipCalculator.calculate(bill: 100, tipPercent: 10, people: 0, roundUp: false)) }
}

final class AgeMathTests: XCTestCase {
    func testExactAge() throws {
        let r = try AgeMath.age(dob: d("1990-05-15"), asOf: d("2026-11-26"))
        XCTAssertEqual([36, 6, 11], [r.years, r.months, r.days])
        XCTAssertEqual(d("2027-05-15"), r.nextBirthday); XCTAssertEqual(37, r.turningAge)
    }
    func testBirthdayToday() throws {
        let r = try AgeMath.age(dob: d("2000-11-26"), asOf: d("2026-11-26"))
        XCTAssertEqual(0, r.daysToNextBirthday); XCTAssertEqual(26, r.years)
    }
    func testLeapDayBirthdayInNonLeapYear() throws { XCTAssertEqual(d("2027-02-28"), try AgeMath.age(dob: d("2004-02-29"), asOf: d("2026-11-26")).nextBirthday) }
    func testTotalDays() throws { XCTAssertEqual(366, try AgeMath.age(dob: d("2024-01-01"), asOf: d("2025-01-01")).totalDays) }
    func testFutureDobRejected() { XCTAssertThrowsError(try AgeMath.age(dob: d("2030-01-01"), asOf: d("2026-01-01"))) }
}

final class DateMathTests: XCTestCase {
    func testDifferenceAndWorkingDays() {
        // Mon 2 Nov 2026 to Mon 9 Nov 2026: 7 days, 5 working days.
        let r = DateMath.difference(d("2026-11-02"), d("2026-11-09"), includeEnd: false)
        XCTAssertEqual(7, r.days); XCTAssertEqual(5, r.workingDays); XCTAssertEqual(2, r.weekendDays)
    }
    func testIncludeEnd() { XCTAssertEqual(8, DateMath.difference(d("2026-11-02"), d("2026-11-09"), includeEnd: true).days) }
    func testReversedOrder() { XCTAssertEqual(7, DateMath.difference(d("2026-11-09"), d("2026-11-02"), includeEnd: false).days) }
    func testWorkingDaysLargeRangeMatchesLoop() {
        let a = d("2020-01-01"), b = d("2031-07-17")
        var loop = 0, x = a
        while x < b { if x.isoWeekday <= 5 { loop += 1 }; x = x.plusDays(1) }
        XCTAssertEqual(loop, DateMath.workingDaysBetween(a, b))
    }
    func testAddWorkingDaysSkipsWeekend() {
        XCTAssertEqual(d("2026-11-30"), DateMath.addDays(d("2026-11-27"), 1, skipWeekends: true)) // Fri + 1 working day = Mon
        XCTAssertEqual(d("2026-11-27"), DateMath.addDays(d("2026-11-30"), -1, skipWeekends: true))
        XCTAssertEqual(d("2026-12-06"), DateMath.addDays(d("2026-11-26"), 10, skipWeekends: false))
    }
    // Extra checks for the date type that replaces java.time.
    func testCivilDateBasics() {
        XCTAssertEqual(0, d("1970-01-01").epochDay)
        XCTAssertEqual(4, d("1970-01-01").isoWeekday)               // Thursday
        XCTAssertEqual(1, d("2026-11-02").isoWeekday)               // Monday
        XCTAssertEqual(d("2024-02-29"), d("2024-01-31").plusMonths(1))
        XCTAssertEqual(d("2024-03-01"), CivilDate(epochDay: d("2024-02-29").epochDay + 1))
        XCTAssertEqual(Period(years: 1, months: 1, days: 1), Period.between(d("2023-01-31"), d("2024-03-01")))
    }
}

final class TimeMathTests: XCTestCase {
    func testElapsedOvernight() { XCTAssertEqual(8 * 3600, TimeMath.elapsed(ClockTime(22, 0), ClockTime(6, 0))) }
    func testAddToClockRollsOver() {
        let (t, days) = TimeMath.addToClock(ClockTime(23, 30), 90 * 60)
        XCTAssertEqual(ClockTime(1, 0), t); XCTAssertEqual(1, days)
        let (t2, d2) = TimeMath.addToClock(ClockTime(0, 30), -3600)
        XCTAssertEqual(ClockTime(23, 30), t2); XCTAssertEqual(-1, d2)
    }
    func testFormat() {
        XCTAssertEqual("26 h 03 m 09 s", TimeMath.formatDuration(26 * 3600 + 3 * 60 + 9))
        XCTAssertEqual("−05 s", TimeMath.formatDuration(-5))
    }
}

final class UnitConverterTests: XCTestCase {
    private func conv(_ c: UnitCategory, _ v: String, _ from: String, _ to: String) throws -> Decimal {
        let u = UnitConverter.units[c]!
        return try UnitConverter.convert(c, dec(v), from: u.first { $0.id == from }!, to: u.first { $0.id == to }!)
    }

    func testLength() throws { assertDec("1.609344", try conv(.length, "1", "mi", "km")); assertDec("12", try conv(.length, "1", "ft", "in")) }
    func testWeight() throws { assertDec("2.20462262184877580722973801345", try conv(.weight, "1", "kg", "lb").rounded(29, .halfEven)) }
    func testTemperature() throws {
        assertDec("212", try conv(.temperature, "100", "c", "f"))
        assertDec("-40", try conv(.temperature, "-40", "f", "c"))
        assertDec("273.15", try conv(.temperature, "0", "c", "k"))
        XCTAssertThrowsError(try conv(.temperature, "-300", "c", "k"))
    }
    func testDataBinaryVsDecimal() throws { assertDec("1024", try conv(.data, "1", "mib", "kib")); assertDec("1000", try conv(.data, "1", "mb", "kb")) }
    func testSpeed() throws { assertDec("100", try conv(.speed, "27.7777777777777777777777777777778", "mps", "kmh").rounded(10, .halfEven)) }
    func testEveryCategoryRoundTrips() throws {
        for (c, units) in UnitConverter.units {
            for a in units { for b in units {
                let back = try UnitConverter.convert(c, try UnitConverter.convert(c, dec("123.45"), from: a, to: b), from: b, to: a)
                XCTAssertLessThan((back - dec("123.45")).absValue, dec("1e-20"), "\(c) \(a.id)->\(b.id)")
            } }
        }
    }
    func testEveryCategoryHasValidDefaults() {
        for c in UnitCategory.allCases {
            let (f, t) = UnitConverter.defaults[c]!
            let ids = UnitConverter.units[c]!.map(\.id)
            XCTAssertTrue(ids.contains(f) && ids.contains(t) && f != t, c.rawValue)
        }
    }
    // The Android source defines 78 units (its feature list says 89, but the unit table has 78).
    func testUnitCount() { XCTAssertEqual(78, UnitConverter.units.values.reduce(0) { $0 + $1.count }) }
    func testFormatting() {
        XCTAssertEqual("1.609344", UnitConverter.format(dec("1.609344")))
        XCTAssertEqual("1.602176634e-19", UnitConverter.format(dec("1.602176634e-19")))
    }
}

final class EverydayMathTests: XCTestCase {
    func testFuel() throws {
        let r = try FuelMath.calculate(distanceKm: 300, efficiency: 15, unit: .kmPerLitre, pricePerLitre: 100, roundTrip: true)
        assertDec("600", r.distance); assertDec("40", r.litres); assertDec("4000", r.cost); assertDec("6.67", r.costPerKm)
        assertDec("30", try FuelMath.calculate(distanceKm: 500, efficiency: 6, unit: .litresPer100Km, pricePerLitre: 0, roundTrip: false).litres)
    }
    func testBmi() throws {
        let r = try BmiMath.calculate(heightCm: 175, weightKg: 70)
        assertDec("22.9", r.bmi); XCTAssertEqual(.healthy, r.category)
        XCTAssertEqual(.obese, try BmiMath.calculate(heightCm: 160, weightKg: 90).category)
        XCTAssertEqual(.underweight, try BmiMath.calculate(heightCm: 180, weightKg: 55).category)
        assertClose("175.26", BmiMath.feetInchesToCm(5, 9), tolerance: "1e-10")
        XCTAssertThrowsError(try BmiMath.calculate(heightCm: 20, weightKg: 70))
    }
    func testElectricityTelescopic() throws {
        let slabs = [TariffSlab(upTo: 100, rate: 3), TariffSlab(upTo: 200, rate: dec("4.5")), TariffSlab(upTo: nil, rate: 6)]
        let r = try ElectricityMath.calculate(units: 250, slabs: slabs, fixedCharge: 50, dutyPercent: 5)
        // 100×3 + 100×4.5 + 50×6 = 1050; duty 5% = 52.50; total 1152.50
        assertDec("1050", r.energyCharge); assertDec("52.5", r.duty); assertDec("1152.5", r.total)
        XCTAssertEqual(3, r.slabCharges.count)
        assertDec("150", try ElectricityMath.calculate(units: 50, slabs: slabs, fixedCharge: 0, dutyPercent: 0).total)
        assertDec("0", try ElectricityMath.calculate(units: 0, slabs: slabs, fixedCharge: 0, dutyPercent: 0).total)
    }
    func testElectricityRejectsBadSlabs() {
        XCTAssertThrowsError(try ElectricityMath.validateSlabs([TariffSlab(upTo: 200, rate: 1), TariffSlab(upTo: 100, rate: 2)]))
        XCTAssertThrowsError(try ElectricityMath.validateSlabs([TariffSlab(upTo: nil, rate: 1), TariffSlab(upTo: 100, rate: 2)]))
    }
    func testSlabCodecRoundTrip() {
        let slabs = [TariffSlab(upTo: 100, rate: 3), TariffSlab(upTo: nil, rate: dec("4.5"))]
        XCTAssertEqual("100:3;-:4.5", SlabCodec.encode(slabs))
        XCTAssertEqual(slabs, SlabCodec.decode("100:3;-:4.5"))
    }
    func testIncomeTaxNewRegime() {
        assertDec("0", IncomeTaxNewRegime.tax(grossAnnual: 1_275_000))       // taxable 12L → rebate
        // taxable 12.1L: slab tax 61,500 capped by marginal relief to 10,000; +4% cess = 10,400
        assertDec("10400", IncomeTaxNewRegime.tax(grossAnnual: 1_285_000))
        // taxable 20L: 0+20k+40k+60k+80k = 2,00,000 → with cess 2,08,000
        assertDec("208000", IncomeTaxNewRegime.tax(grossAnnual: 2_075_000))
        // taxable 30L: 2,00,000 + 1,00,000 (25%) + 1,80,000 (30% on 6L) = 4,80,000 → 4,99,200
        assertDec("499200", IncomeTaxNewRegime.tax(grossAnnual: 3_075_000))
    }
    func testSalary() throws {
        let r = try SalaryMath.calculate(SalaryInput(basicMonthly: 40000, hraMonthly: 16000, otherAllowancesMonthly: 24000, pfEnabled: true, pfCapped: false,
                                                     professionalTaxMonthly: 200, otherDeductionsMonthly: 0, taxMode: .none))
        assertDec("80000", r.grossMonthly); assertDec("4800", r.pfMonthly); assertDec("75000", r.takeHomeMonthly)
        let capped = try SalaryMath.calculate(SalaryInput(basicMonthly: 40000, hraMonthly: 0, otherAllowancesMonthly: 0, pfEnabled: true, pfCapped: true,
                                                          professionalTaxMonthly: 0, otherDeductionsMonthly: 0, taxMode: .manual, manualTdsMonthly: 1000))
        assertDec("1800", capped.pfMonthly); assertDec("37200", capped.takeHomeMonthly); assertDec("12000", capped.taxAnnual)
    }
    func testCurrencyCrossRate() throws {
        // EUR base: USD 1.1, INR 99 → 1 USD = 90 INR
        assertDec("90", CurrencyMath.rate(fromPerBase: dec("1.1"), toPerBase: 99))
        assertDec("900", try CurrencyMath.convert(10, fromPerBase: dec("1.1"), toPerBase: 99))
    }
}

final class FormattingTests: XCTestCase {
    func testIndianGrouping() {
        XCTAssertEqual("12,34,56,789.5", NumberFormats.indian(dec("123456789.5")))
        XCTAssertEqual("₹1,00,000.00", NumberFormats.rupees(100_000))
        XCTAssertEqual("-999", NumberFormats.indian(-999))
    }
    func testParse() {
        XCTAssertEqual(dec("123456.7"), NumberFormats.parse("1,23,456.7"))
        XCTAssertEqual(12, NumberFormats.parse(" 12 "))
        XCTAssertNil(NumberFormats.parse("12abc")); XCTAssertNil(NumberFormats.parse("-")); XCTAssertNil(NumberFormats.parse("."))
    }
    func testValidateMessages() {
        XCTAssertEqual("Enter loan amount", Validate.positive("", "loan amount").error)
        XCTAssertEqual("loan amount can't be zero", Validate.positive("0", "loan amount").error)
        XCTAssertEqual("tip must be at most 100", Validate.nonNegative("150", "tip", max: 100).error)
    }
    func testCeilingRounding() {
        XCTAssertEqual(367, dec("366.3").rounded(0, .ceiling))
        XCTAssertEqual(-366, dec("-366.3").rounded(0, .ceiling))
    }
}
