import SwiftUI
import Charts
import CalculatorHubCore

// MARK: - EMI

struct EmiView: View {
    let host: ToolHost
    @State private var amount: String
    @State private var rate: String
    @State private var tenure: String
    @State private var inYears: Bool
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _amount = State(initialValue: p?.str("amount") ?? "")
        _rate = State(initialValue: p?.str("rate") ?? "")
        _tenure = State(initialValue: p?.str("tenure") ?? "")
        _inYears = State(initialValue: p?.bool("years", true) ?? true)
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let vAmount = Validate.positive(amount, "loan amount", max: dec("1e12"))
        let vRate = Validate.nonNegative(rate, "interest rate", max: 100)
        let vTenure = Validate.positive(tenure, "tenure", max: inYears ? 50 : 600)
        let months = vTenure.value.map { inYears ? $0 * 12 : $0 }
        let monthsValid = months.map { $0 == $0.truncated } ?? false
        let result: EmiResult? = (submitted && vAmount.isValid && vRate.isValid && vTenure.isValid && monthsValid)
            ? try? EmiCalculator.calculate(principal: vAmount.value!, annualRatePercent: vRate.value!, months: months!.intValue) : nil
        let tenureError = vTenure.error ?? ((vTenure.isValid && !monthsValid) ? "Use whole months (e.g. 1.5 years)" : nil)

        Form {
            Section {
                NumberField(label: "Loan amount", text: $amount, prefix: "₹", error: submitted ? vAmount.error : nil)
                NumberField(label: "Interest rate (per year)", text: $rate, suffix: "%", error: submitted ? vRate.error : nil)
                Picker("Tenure in", selection: $inYears) { Text("Years").tag(true); Text("Months").tag(false) }
                    .pickerStyle(.segmented)
                NumberField(label: inYears ? "Tenure in years" : "Tenure in months", text: $tenure, error: submitted ? tenureError : nil, allowDecimal: inYears)
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { amount = ""; rate = ""; tenure = ""; submitted = false })

            if let r = result, let principal = vAmount.value {
                let lines = [
                    ResultLine(label: "Monthly EMI", value: rs(r.emi), emphasized: true),
                    ResultLine(label: "Principal", value: rs(principal)),
                    ResultLine(label: "Total interest", value: rs(r.totalInterest)),
                    ResultLine(label: "Total repayment", value: rs(r.totalPayment)),
                    ResultLine(label: "Instalments", value: "\(r.schedule.count)"),
                ]
                ResultSection(host: host, lines: lines, shareTitle: "Loan EMI",
                              note: "Uses the standard reducing-balance method. Your lender's figures can differ slightly because of fees and rounding.")
                PrincipalInterestChart(principal: principal, interest: r.totalInterest)
                AmortisationSchedule(result: r)
                SaveToHistoryButton {
                    host.saveToHistory("EMI \(rs(r.emi)) · \(rs(principal)) @ \(rate)%", detail: "\(months!.plainString) months",
                                       payload: ["amount": amount, "rate": rate, "tenure": tenure, "years": inYears])
                }
            }
        }
    }
}

private struct PrincipalInterestChart: View {
    let principal: Decimal
    let interest: Decimal

    var body: some View {
        let total = principal + interest
        let share = total == 0 ? 1 : (principal / total).doubleValue
        let p = String(format: "%.1f", share * 100), i = String(format: "%.1f", (1 - share) * 100)
        Section("Principal vs interest") {
            HStack(spacing: 20) {
                Chart {
                    SectorMark(angle: .value("Principal", share), innerRadius: .ratio(0.62)).foregroundStyle(Color.accentColor)
                    SectorMark(angle: .value("Interest", 1 - share), innerRadius: .ratio(0.62)).foregroundStyle(Kolam.warning)
                }
                .frame(width: 110, height: 110)
                .accessibilityLabel("Chart: principal \(p) percent, interest \(i) percent")
                VStack(alignment: .leading, spacing: 12) {
                    legend(.accentColor, "Principal", "\(rs(principal)) · \(p)%")
                    legend(Kolam.warning, "Interest", "\(rs(interest)) · \(i)%")
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func legend(_ color: Color, _ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10).padding(.top, 4)
            VStack(alignment: .leading) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AmortisationSchedule: View {
    let result: EmiResult

    var body: some View {
        let years = Dictionary(grouping: result.schedule) { ($0.month - 1) / 12 + 1 }
        Section {
            HStack {
                Text("Year").frame(width: 56, alignment: .leading)
                Text("Principal").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Interest").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Balance").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(years.keys.sorted(), id: \.self) { year in
                let rows = years[year]!
                DisclosureGroup {
                    ForEach(rows, id: \.month) { r in
                        scheduleRow("M\(r.month)", r.principal, r.interest, r.balance).font(.caption)
                    }
                } label: {
                    scheduleRow("\(year)", rows.reduce(0) { $0 + $1.principal }, rows.reduce(0) { $0 + $1.interest }, rows.last!.balance)
                        .font(.subheadline)
                }
                .accessibilityHint("Shows the months of year \(year)")
            }
        } header: { Text("Repayment schedule") }
    }

    private func scheduleRow(_ label: String, _ p: Decimal, _ i: Decimal, _ b: Decimal) -> some View {
        HStack {
            Text(label).frame(width: 44, alignment: .leading)
            Text(num(p, 0)).frame(maxWidth: .infinity, alignment: .trailing)
            Text(num(i, 0)).frame(maxWidth: .infinity, alignment: .trailing)
            Text(num(b, 0)).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .monospacedDigit()
    }
}

// MARK: - GST

private let gstRates = ["0", "5", "12", "18", "28", "40"]

struct GstView: View {
    let host: ToolHost
    @State private var amount: String
    @State private var rate: String
    @State private var mode: GstMode
    @State private var interState: Bool
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _amount = State(initialValue: p?.str("amount") ?? "")
        _rate = State(initialValue: p?.str("rate", "18") ?? "18")
        _mode = State(initialValue: GstMode(rawValue: p?.str("mode") ?? "") ?? .add)
        _interState = State(initialValue: p?.bool("inter") ?? false)
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let vAmount = Validate.nonNegative(amount, "amount", max: dec("1e12"))
        let vRate = Validate.nonNegative(rate, "GST rate", max: 100)
        let r = (submitted && vAmount.isValid && vRate.isValid)
            ? try? GstCalculator.calculate(amount: vAmount.value!, ratePercent: vRate.value!, mode: mode, interState: interState) : nil

        Form {
            Section {
                Picker("Mode", selection: $mode) { Text("Add GST").tag(GstMode.add); Text("Remove GST").tag(GstMode.remove) }
                    .pickerStyle(.segmented)
                NumberField(label: mode == .add ? "Amount before GST" : "Amount including GST", text: $amount, prefix: "₹", error: submitted ? vAmount.error : nil)
            } footer: { Text(host.tool.description) }
            Section("GST rate") {
                Picker("Rate", selection: Binding(get: { gstRates.contains(rate) ? rate : "" }, set: { if !$0.isEmpty { rate = $0 } })) {
                    ForEach(gstRates, id: \.self) { Text("\($0)%").tag($0) }
                }
                .pickerStyle(.segmented)
                NumberField(label: "Or enter a rate", text: $rate, suffix: "%", error: submitted ? vRate.error : nil)
                Toggle(isOn: $interState) {
                    VStack(alignment: .leading) {
                        Text("Inter-state supply")
                        Text(interState ? "IGST applies" : "CGST + SGST apply").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                InfoBanner(text: "GST slabs were revised from 22 September 2025. Check the current rate for your goods or service.", tone: .warning)
            }
            FormActions(onPrimary: { submitted = true }, onReset: { amount = ""; rate = "18"; submitted = false })
            if let r, let a = vAmount.value {
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: mode == .add ? "Total including GST" : "Amount before GST", value: rs(mode == .add ? r.total : r.base), emphasized: true),
                             ResultLine(label: "Amount before GST", value: rs(r.base)),
                             ResultLine(label: "GST @ \(rate)%", value: rs(r.gst))]
                    if interState { l.append(ResultLine(label: "IGST", value: rs(r.igst))) }
                    else { l += [ResultLine(label: "CGST", value: rs(r.cgst)), ResultLine(label: "SGST / UTGST", value: rs(r.sgst))] }
                    l.append(ResultLine(label: "Total", value: rs(r.total)))
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "GST calculation", note: "For estimates only. This isn't tax advice.")
                SaveToHistoryButton {
                    host.saveToHistory("GST \(rate)% on \(rs(a)) → \(rs(r.total))", detail: interState ? "IGST" : "CGST+SGST",
                                       payload: ["amount": amount, "rate": rate, "mode": mode.rawValue, "inter": interState])
                }
            }
        }
    }
}

// MARK: - Discount

struct DiscountView: View {
    let host: ToolHost
    @State private var price: String
    @State private var discount: String
    @State private var isPercent: Bool
    @State private var extra: String
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _price = State(initialValue: p?.str("price") ?? "")
        _discount = State(initialValue: p?.str("discount") ?? "")
        _isPercent = State(initialValue: p?.bool("pct", true) ?? true)
        _extra = State(initialValue: p?.str("extra") ?? "")
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let vPrice = Validate.positive(price, "original price", max: dec("1e12"))
        let vDiscount = Validate.nonNegative(discount, "discount", max: isPercent ? 100 : vPrice.value)
        let vExtra = Validate.number(extra, "extra discount", min: 0, max: 100, required: false)
        let r = (submitted && vPrice.isValid && vDiscount.isValid && vExtra.error == nil)
            ? try? DiscountCalculator.calculate(price: vPrice.value!, discount: vDiscount.value!, discountIsPercent: isPercent, extraPercent: vExtra.value ?? 0) : nil

        Form {
            Section {
                NumberField(label: "Original price", text: $price, prefix: "₹", error: submitted ? vPrice.error : nil)
                Picker("Discount type", selection: $isPercent) { Text("Percent off").tag(true); Text("Amount off").tag(false) }
                    .pickerStyle(.segmented)
                NumberField(label: "Discount", text: $discount, prefix: isPercent ? nil : "₹", suffix: isPercent ? "%" : nil, error: submitted ? vDiscount.error : nil)
                NumberField(label: "Extra discount (optional)", text: $extra, suffix: "%", error: submitted ? vExtra.error : nil,
                            supporting: "Applied after the first discount, like bank or coupon offers")
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { price = ""; discount = ""; extra = ""; submitted = false })
            if let r, let p = vPrice.value {
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: "You pay", value: rs(r.finalPrice), emphasized: true), ResultLine(label: "You save", value: rs(r.savings))]
                    if (vExtra.value ?? 0) > 0 { l.append(ResultLine(label: "Price after first discount", value: rs(r.afterFirst))) }
                    l.append(ResultLine(label: "Total discount", value: pct(r.effectivePercent)))
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "Discount")
                SaveToHistoryButton {
                    host.saveToHistory("\(rs(p)) → \(rs(r.finalPrice)) (save \(rs(r.savings)))", detail: "Discount",
                                       payload: ["price": price, "discount": discount, "pct": isPercent, "extra": extra])
                }
            }
        }
    }
}

// MARK: - Percentage

enum PercentMode: String, CaseIterable, Identifiable {
    case percentOf = "PercentOf", whatPercent = "WhatPercent", change = "Change", difference = "Difference", original = "Original"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .percentOf: return "X% of Y"; case .whatPercent: return "X is what % of Y"; case .change: return "Increase / decrease"
        case .difference: return "Difference"; case .original: return "Find original"
        }
    }
    var a: String {
        switch self { case .percentOf: return "Percentage (X)"; case .whatPercent: return "Value (X)"; case .change: return "From"; case .difference: return "First value"; case .original: return "Final value" }
    }
    var b: String {
        switch self { case .percentOf: return "Value (Y)"; case .whatPercent: return "Total (Y)"; case .change: return "To"; case .difference: return "Second value"; case .original: return "Change (use − for a decrease)" }
    }
    var aSuffix: String? { self == .percentOf ? "%" : nil }
    var bSuffix: String? { self == .original ? "%" : nil }
}

struct PercentageView: View {
    let host: ToolHost
    @State private var mode: PercentMode
    @State private var a: String
    @State private var b: String
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _mode = State(initialValue: PercentMode(rawValue: p?.str("mode") ?? "") ?? .percentOf)
        _a = State(initialValue: p?.str("a") ?? "")
        _b = State(initialValue: p?.str("b") ?? "")
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let va = Validate.number(a, mode.a.lowercased())
        let vb = Validate.number(b, mode.b.lowercased())
        let outcome: Result<[ResultLine], CalcError>? = (submitted && va.isValid && vb.isValid) ? Result { try lines(va.value!, vb.value!) }.mapError { $0 as? CalcError ?? .invalid("Check the values") } : nil

        Form {
            Section {
                Picker("Calculation", selection: Binding(get: { mode }, set: { mode = $0; submitted = false })) {
                    ForEach(PercentMode.allCases) { Text($0.label).tag($0) }
                }
                NumberField(label: mode.a, text: $a, suffix: mode.aSuffix, error: submitted ? va.error : nil, allowNegative: true)
                NumberField(label: mode.b, text: $b, suffix: mode.bSuffix, error: submitted ? vb.error : nil, allowNegative: true)
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { a = ""; b = ""; submitted = false })
            switch outcome {
            case .failure(let e)?: Section { InfoBanner(text: e.message, tone: .error) }
            case .success(let lines)?:
                ResultSection(host: host, lines: lines, title: mode.label, shareTitle: mode.label)
                SaveToHistoryButton {
                    host.saveToHistory("\(mode.label): \(lines[0].label) \(lines[0].value)", detail: mode.label, payload: ["mode": mode.rawValue, "a": a, "b": b])
                }
            case nil: EmptyView()
            }
        }
    }

    private func lines(_ x: Decimal, _ y: Decimal) throws -> [ResultLine] {
        switch mode {
        case .percentOf: return [ResultLine(label: "\(num(x))% of \(num(y))", value: num(PercentageMath.percentOf(x, y)), emphasized: true)]
        case .whatPercent: return [ResultLine(label: "\(num(x)) is", value: pct(try PercentageMath.whatPercent(x, y)) + " of \(num(y))", emphasized: true)]
        case .change:
            let c = try PercentageMath.change(x, y)
            return [ResultLine(label: c >= 0 ? "Increase" : "Decrease", value: pct(c.absValue), emphasized: true), ResultLine(label: "Difference", value: num(y - x))]
        case .difference:
            return [ResultLine(label: "Percentage difference", value: pct(try PercentageMath.difference(x, y)), emphasized: true),
                    ResultLine(label: "Absolute difference", value: num((x - y).absValue)),
                    ResultLine(label: "First as % of second", value: y != 0 ? pct(try PercentageMath.whatPercent(x, y)) : "—")]
        case .original: return [ResultLine(label: "Original value", value: num(try PercentageMath.original(x, y)), emphasized: true)]
        }
    }
}

// MARK: - Tip

private let tipPresets = ["5", "10", "15", "20"]

struct TipView: View {
    let host: ToolHost
    @State private var bill: String
    @State private var tip: String
    @State private var people: String
    @State private var roundUp: Bool
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _bill = State(initialValue: p?.str("bill") ?? "")
        _tip = State(initialValue: p?.str("tip", "10") ?? "10")
        _people = State(initialValue: p?.str("people", "1") ?? "1")
        _roundUp = State(initialValue: p?.bool("round") ?? false)
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let vBill = Validate.positive(bill, "bill amount", max: dec("1e10"))
        let vTip = Validate.nonNegative(tip, "tip", max: 100)
        let vPeople = Validate.number(people, "number of people", min: 1, max: 1000)
        let peopleWhole = vPeople.value.map { $0 == $0.truncated } ?? true
        let r = (submitted && vBill.isValid && vTip.isValid && vPeople.isValid && peopleWhole)
            ? try? TipCalculator.calculate(bill: vBill.value!, tipPercent: vTip.value!, people: vPeople.value!.intValue, roundUp: roundUp) : nil

        Form {
            Section {
                NumberField(label: "Bill amount", text: $bill, prefix: "₹", error: submitted ? vBill.error : nil)
            } footer: { Text(host.tool.description) }
            Section("Tip") {
                Picker("Tip", selection: Binding(get: { tipPresets.contains(tip) ? tip : "" }, set: { if !$0.isEmpty { tip = $0 } })) {
                    ForEach(tipPresets, id: \.self) { Text("\($0)%").tag($0) }
                }
                .pickerStyle(.segmented)
                NumberField(label: "Tip percentage", text: $tip, suffix: "%", error: submitted ? vTip.error : nil)
                NumberField(label: "Number of people", text: $people, error: submitted ? (vPeople.error ?? (peopleWhole ? nil : "Use a whole number of people")) : nil, allowDecimal: false)
                Toggle("Round each share up to the next rupee", isOn: $roundUp)
            }
            FormActions(onPrimary: { submitted = true }, onReset: { bill = ""; tip = "10"; people = "1"; roundUp = false; submitted = false })
            if let r, let b = vBill.value {
                let count = vPeople.value!.intValue
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: count > 1 ? "Each person pays" : "Total to pay", value: rs(r.perPerson), emphasized: true),
                             ResultLine(label: "Tip", value: rs(r.tip)), ResultLine(label: "Total with tip", value: rs(r.total))]
                    if r.roundedUp { l.append(ResultLine(label: "Effective tip", value: pct((r.tip * 100 / b).rounded(4)))) }
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "Bill split")
                SaveToHistoryButton {
                    host.saveToHistory("\(rs(b)) + \(tip)% tip ÷ \(people) = \(rs(r.perPerson)) each", detail: "Tip",
                                       payload: ["bill": bill, "tip": tip, "people": people, "round": roundUp])
                }
            }
        }
    }
}
