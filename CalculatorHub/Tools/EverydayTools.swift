import SwiftUI
import SwiftData
import CalculatorHubCore

private func decimals(_ v: Decimal, _ digits: Int = 2) -> String { NumberFormats.indian(v.rounded(digits, .halfEven), maxFractionDigits: digits) }

// MARK: - Fuel

struct FuelView: View {
    let host: ToolHost
    @State private var distance: String
    @State private var mileage: String
    @State private var unit: EfficiencyUnit
    @State private var price: String
    @State private var roundTrip: Bool
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _distance = State(initialValue: p?.str("distance") ?? "")
        _mileage = State(initialValue: p?.str("mileage") ?? "")
        _unit = State(initialValue: EfficiencyUnit(rawValue: p?.str("unit") ?? "") ?? .kmPerLitre)
        _price = State(initialValue: p?.str("price") ?? "")
        _roundTrip = State(initialValue: p?.bool("round") ?? false)
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let vD = Validate.positive(distance, "distance", max: 1_000_000)
        let vM = Validate.positive(mileage, "mileage", max: 1000)
        let vP = Validate.nonNegative(price, "fuel price", max: 10_000)
        let r = (submitted && vD.isValid && vM.isValid && vP.isValid)
            ? try? FuelMath.calculate(distanceKm: vD.value!, efficiency: vM.value!, unit: unit, pricePerLitre: vP.value!, roundTrip: roundTrip) : nil

        Form {
            Section {
                NumberField(label: "Distance (one way)", text: $distance, suffix: "km", error: submitted ? vD.error : nil)
                Picker("Mileage unit", selection: $unit) { ForEach(EfficiencyUnit.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented)
                NumberField(label: unit == .kmPerLitre ? "Mileage" : "Fuel use", text: $mileage, suffix: unit.label, error: submitted ? vM.error : nil)
                NumberField(label: "Fuel price per litre", text: $price, prefix: "₹", error: submitted ? vP.error : nil)
                Toggle("Round trip (there and back)", isOn: $roundTrip)
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { distance = ""; mileage = ""; price = ""; roundTrip = false; submitted = false })
            if let r {
                let lines = [
                    ResultLine(label: "Journey cost", value: rs(r.cost), emphasized: true),
                    ResultLine(label: "Fuel needed", value: "\(decimals(r.litres)) L"),
                    ResultLine(label: "Total distance", value: "\(decimals(r.distance, 1)) km"),
                    ResultLine(label: "Cost per km", value: rs(r.costPerKm)),
                ]
                ResultSection(host: host, lines: lines, shareTitle: "Fuel cost", note: "Real mileage changes with traffic, load and driving style.")
                SaveToHistoryButton {
                    host.saveToHistory("\(decimals(r.distance, 0)) km → \(rs(r.cost)) (\(decimals(r.litres)) L)", detail: "Fuel",
                                       payload: ["distance": distance, "mileage": mileage, "unit": unit.rawValue, "price": price, "round": roundTrip])
                }
            }
        }
    }
}

// MARK: - Electricity

private struct SlabRow: Identifiable, Equatable {
    let id = UUID()
    var upTo: String
    var rate: String
}

/// Starting point only; users edit it to match their own bill. Not any board's official tariff.
private let exampleSlabs = [SlabRow(upTo: "100", rate: "3"), SlabRow(upTo: "200", rate: "4.5"), SlabRow(upTo: "", rate: "6")]

struct ElectricityView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \TariffProfile.name) private var profiles: [TariffProfile]
    @State private var units: String
    @State private var slabs: [SlabRow]
    @State private var fixed: String
    @State private var duty: String
    @State private var profileName: String
    @State private var submitted: Bool
    @State private var toDelete: TariffProfile?

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _units = State(initialValue: p?.str("units") ?? "")
        let saved = p?.str("slabs") ?? ""
        _slabs = State(initialValue: saved.isEmpty ? exampleSlabs : saved.split(separator: ";").map {
            let bits = $0.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            return SlabRow(upTo: bits.first == "-" ? "" : (bits.first ?? ""), rate: bits.count > 1 ? bits[1] : "")
        })
        _fixed = State(initialValue: p?.str("fixed", "0") ?? "0")
        _duty = State(initialValue: p?.str("duty", "0") ?? "0")
        _profileName = State(initialValue: p?.str("name") ?? "")
        _submitted = State(initialValue: p != nil)
    }

    private var parsedSlabs: Result<[TariffSlab], CalcError> {
        Result {
            let list = try slabs.enumerated().map { i, s -> TariffSlab in
                guard let rate = NumberFormats.parse(s.rate) else { throw CalcError.invalid("Slab \(i + 1): enter a rate") }
                if i == slabs.count - 1 && s.upTo.trimmingCharacters(in: .whitespaces).isEmpty { return TariffSlab(upTo: nil, rate: rate) }
                guard let upTo = NumberFormats.parse(s.upTo) else { throw CalcError.invalid("Slab \(i + 1): enter the upper unit limit") }
                return TariffSlab(upTo: upTo, rate: rate)
            }
            try ElectricityMath.validateSlabs(list)
            if list.last?.upTo != nil { throw CalcError.invalid("Leave the last slab's limit empty so it covers all higher units") }
            return list
        }.mapError { $0 as? CalcError ?? .invalid("Check the slabs") }
    }

    var body: some View {
        let vUnits = Validate.nonNegative(units, "units consumed", max: 1_000_000)
        let vFixed = Validate.nonNegative(fixed, "fixed charge")
        let vDuty = Validate.nonNegative(duty, "duty", max: 100)
        let slabResult = parsedSlabs
        let r: ElectricityResult? = {
            guard submitted, vUnits.isValid, vFixed.isValid, vDuty.isValid, case .success(let list) = slabResult else { return nil }
            return try? ElectricityMath.calculate(units: vUnits.value!, slabs: list, fixedCharge: vFixed.value!, dutyPercent: vDuty.value!)
        }()

        Form {
            Section {
                InfoBanner(text: "Enter the slab rates printed on your bill or your electricity board's tariff order. The example slabs are not any board's real tariff.", tone: .warning)
            }
            if !profiles.isEmpty {
                Section("Saved tariffs") {
                    ForEach(profiles) { t in
                        Button { load(t) } label: {
                            VStack(alignment: .leading) {
                                Text(verbatim: t.name).foregroundStyle(.primary)
                                Text("\(SlabCodec.decode(t.slabs).count) slabs · fixed \(rs(NumberFormats.parse(t.fixedCharge) ?? 0))").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button("Delete", role: .destructive) { toDelete = t } }
                    }
                }
            }
            Section {
                NumberField(label: "Units consumed", text: $units, suffix: "kWh", error: submitted ? vUnits.error : nil)
            } footer: { Text(host.tool.description) }
            Section {
                ForEach($slabs) { $slab in
                    let i = slabs.firstIndex(of: slab) ?? 0
                    let last = i == slabs.count - 1
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(last ? "Up to (blank = above)" : "Up to units").font(.caption).foregroundStyle(.secondary)
                            TextField(last ? "All higher" : "Units", text: $slab.upTo).keyboardType(.numberPad)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("₹ per unit").font(.caption).foregroundStyle(.secondary)
                            TextField("Rate", text: $slab.rate).keyboardType(.decimalPad)
                        }
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Slab \(i + 1)")
                }
                .onDelete { offsets in if slabs.count > offsets.count { slabs.remove(atOffsets: offsets) } }
                Button { slabs.append(SlabRow(upTo: "", rate: "")) } label: { Label("Add slab", systemImage: "plus") }
                if submitted, case .failure(let e) = slabResult { InfoBanner(text: e.message, tone: .error) }
            } header: { Text("Tariff slabs") } footer: { Text("Swipe a slab to remove it.") }
            Section {
                NumberField(label: "Fixed charge", text: $fixed, prefix: "₹", error: submitted ? vFixed.error : nil)
                NumberField(label: "Duty / tax", text: $duty, suffix: "%", error: submitted ? vDuty.error : nil)
                HStack {
                    TextField("Tariff name (to save it)", text: $profileName)
                    Button("Save") { saveTariff() }.buttonStyle(.bordered)
                }
            }
            FormActions(onPrimary: { submitted = true }, onReset: { units = ""; slabs = exampleSlabs; fixed = "0"; duty = "0"; profileName = ""; submitted = false })
            if let r {
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: "Estimated bill", value: rs(r.total), emphasized: true)]
                    l += r.slabCharges.map { ResultLine(label: "\(decimals($0.fromUnits, 0))–\(decimals($0.toUnits, 0)) units @ ₹\($0.rate.plainString)", value: rs($0.amount)) }
                    l += [ResultLine(label: "Energy charge", value: rs(r.energyCharge)), ResultLine(label: "Fixed charge", value: rs(r.fixedCharge))]
                    if r.duty > 0 { l.append(ResultLine(label: "Duty", value: rs(r.duty))) }
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "Electricity bill estimate",
                              note: "Estimate only — not an official bill. Your board may add fuel adjustment charges, subsidies or minimum charges.")
                SaveToHistoryButton {
                    let name = profileName.trimmingCharacters(in: .whitespaces)
                    host.saveToHistory("\(units) units → \(rs(r.total))" + (name.isEmpty ? "" : " (\(name))"), detail: "Electricity",
                                       payload: ["units": units, "slabs": slabs.map { ($0.upTo.isEmpty ? "-" : $0.upTo) + ":" + $0.rate }.joined(separator: ";"),
                                                 "fixed": fixed, "duty": duty, "name": profileName])
                }
            }
        }
        .confirmationDialog("Delete tariff?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let t = toDelete { context.delete(t); try? context.save() }; toDelete = nil }
        } message: { Text("This removes the saved tariff from this iPhone.") }
    }

    private func load(_ t: TariffProfile) {
        slabs = SlabCodec.decode(t.slabs).map { SlabRow(upTo: $0.upTo?.plainString ?? "", rate: $0.rate.plainString) }
        fixed = (NumberFormats.parse(t.fixedCharge) ?? 0).plainString
        duty = (NumberFormats.parse(t.dutyPercent) ?? 0).plainString
        profileName = t.name
    }

    /// Saving under an existing name updates that tariff instead of duplicating it.
    private func saveTariff() {
        let name = profileName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return host.show("Enter a name for this tariff") }
        guard case .success(let list) = parsedSlabs else {
            if case .failure(let e) = parsedSlabs { host.show(e.message) }
            return
        }
        let fixedText = (NumberFormats.parse(fixed) ?? 0).plainString, dutyText = (NumberFormats.parse(duty) ?? 0).plainString
        if let existing = profiles.first(where: { $0.name == name }) {
            existing.slabs = SlabCodec.encode(list); existing.fixedCharge = fixedText; existing.dutyPercent = dutyText; existing.updatedAt = .now
        } else {
            context.insert(TariffProfile(name: name, slabs: SlabCodec.encode(list), fixedCharge: fixedText, dutyPercent: dutyText))
        }
        try? context.save()
        host.show("Tariff saved")
    }
}

// MARK: - BMI

struct BmiView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \BmiRecord.measuredAt, order: .reverse) private var records: [BmiRecord]
    @State private var metric: Bool
    @State private var cm: String
    @State private var ft: String
    @State private var inch: String
    @State private var weight: String
    @State private var submitted: Bool
    @State private var savedNotice = false
    @State private var toDelete: BmiRecord?

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _metric = State(initialValue: p?.bool("metric", true) ?? true)
        _cm = State(initialValue: p?.str("cm") ?? "")
        _ft = State(initialValue: p?.str("ft") ?? "")
        _inch = State(initialValue: p?.str("in") ?? "")
        _weight = State(initialValue: p?.str("w") ?? "")
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let heightCm: Decimal? = metric ? NumberFormats.parse(cm) : NumberFormats.parse(ft).map { BmiMath.feetInchesToCm($0, NumberFormats.parse(inch) ?? 0) }
        let weightKg: Decimal? = NumberFormats.parse(weight).map { metric ? $0 : BmiMath.lbToKg($0) }
        let outcome: Result<BmiResult, CalcError>? = (submitted && heightCm != nil && weightKg != nil)
            ? Result { try BmiMath.calculate(heightCm: heightCm!, weightKg: weightKg!) }.mapError { $0 as? CalcError ?? .invalid("Check the values") } : nil

        Form {
            Section {
                Picker("Units", selection: $metric) { Text("Metric (cm, kg)").tag(true); Text("Imperial (ft, lb)").tag(false) }
                    .pickerStyle(.segmented)
                if metric {
                    NumberField(label: "Height", text: $cm, suffix: "cm", error: submitted && heightCm == nil ? "Enter height" : nil)
                } else {
                    NumberField(label: "Feet", text: $ft, suffix: "ft", error: submitted && heightCm == nil ? "Enter height" : nil, allowDecimal: false)
                    NumberField(label: "Inches", text: $inch, suffix: "in")
                }
                NumberField(label: "Weight", text: $weight, suffix: metric ? "kg" : "lb", error: submitted && weightKg == nil ? "Enter weight" : nil)
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true; savedNotice = false }, onReset: { cm = ""; ft = ""; inch = ""; weight = ""; submitted = false })
            switch outcome {
            case .failure(let e)?: Section { InfoBanner(text: e.message, tone: .error) }
            case .success(let r)?:
                let range = metric ? "\(decimals(r.healthyMinKg, 1))–\(decimals(r.healthyMaxKg, 1)) kg"
                    : "\(decimals((r.healthyMinKg / BmiMath.kgPerLb).rounded(1), 1))–\(decimals((r.healthyMaxKg / BmiMath.kgPerLb).rounded(1), 1)) lb"
                let lines = [ResultLine(label: "BMI", value: r.bmi.plainString, emphasized: true),
                             ResultLine(label: "Category", value: r.category.label),
                             ResultLine(label: "Healthy weight for your height", value: range)]
                ResultSection(host: host, lines: lines, shareTitle: "BMI",
                              note: "BMI is a screening number for adults, not a diagnosis. It doesn't account for muscle, age, sex or body shape, and lower cut-offs are often used for South Asian adults. Talk to a doctor about your health.")
                if r.category != .healthy {
                    Section { InfoBanner(text: "Categories use WHO adult ranges: under 18.5, 18.5–24.9, 25–29.9, 30 and above.") }
                }
                Section {
                    Button {
                        context.insert(BmiRecord(heightCm: heightCm!.doubleValue, weightKg: weightKg!.doubleValue, bmi: r.bmi.doubleValue))
                        try? context.save()
                        savedNotice = true
                        host.saveToHistory("BMI \(r.bmi.plainString) · \(r.category.label)", detail: "BMI",
                                           payload: ["metric": metric, "cm": cm, "ft": ft, "in": inch, "w": weight], announce: false)
                    } label: { Label(savedNotice ? "Saved to your measurements" : "Save measurement", systemImage: savedNotice ? "checkmark" : "square.and.arrow.down") }
                    .disabled(savedNotice)
                }
            case nil: EmptyView()
            }
            if !records.isEmpty {
                Section("Your measurements") {
                    ForEach(Array(records.enumerated()), id: \.element.id) { i, rec in
                        let change: String = {
                            guard i + 1 < records.count else { return "" }
                            let d = rec.bmi - records[i + 1].bmi
                            return d > 0 ? String(format: " ▲ %.1f", d) : (d < 0 ? String(format: " ▼ %.1f", -d) : "")
                        }()
                        VStack(alignment: .leading) {
                            Text(String(format: "BMI %.1f", rec.bmi) + change).monospacedDigit()
                            Text("\(rec.measuredAt.formatted(date: .abbreviated, time: .omitted)) · \(String(format: "%.1f kg · %.0f cm", rec.weightKg, rec.heightCm))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button("Delete", role: .destructive) { toDelete = rec } }
                    }
                }
            }
        }
        .confirmationDialog("Delete measurement?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let r = toDelete { context.delete(r); try? context.save() }; toDelete = nil }
        } message: { Text("This removes it from this iPhone.") }
    }
}

// MARK: - Salary

struct SalaryView: View {
    let host: ToolHost
    @State private var annualInput: Bool
    @State private var basic: String
    @State private var hra: String
    @State private var other: String
    @State private var pf: Bool
    @State private var pfCap: Bool
    @State private var pt: String
    @State private var otherDed: String
    @State private var taxMode: TaxMode
    @State private var tds: String
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _annualInput = State(initialValue: p?.bool("annual") ?? false)
        _basic = State(initialValue: p?.str("basic") ?? "")
        _hra = State(initialValue: p?.str("hra") ?? "")
        _other = State(initialValue: p?.str("other") ?? "")
        _pf = State(initialValue: p?.bool("pf", true) ?? true)
        _pfCap = State(initialValue: p?.bool("pfCap") ?? false)
        _pt = State(initialValue: p?.str("pt", "200") ?? "200")
        _otherDed = State(initialValue: p?.str("od") ?? "")
        _taxMode = State(initialValue: TaxMode(rawValue: p?.str("tax") ?? "") ?? .none)
        _tds = State(initialValue: p?.str("tds") ?? "")
        _submitted = State(initialValue: p != nil)
    }

    private func monthly(_ s: String) -> Decimal? { NumberFormats.parse(s).map { annualInput ? ($0 / 12).rounded(10) : $0 } }

    var body: some View {
        let per = annualInput ? "per year" : "per month"
        let vBasic = Validate.positive(basic, "basic salary")
        let fieldsOK = [hra, other, pt, otherDed, tds].allSatisfy { Validate.number($0, "amount", min: 0, required: false).error == nil }
        let outcome: Result<SalaryResult, CalcError>? = (submitted && vBasic.isValid && fieldsOK) ? Result {
            try SalaryMath.calculate(SalaryInput(basicMonthly: monthly(basic)!, hraMonthly: monthly(hra) ?? 0, otherAllowancesMonthly: monthly(other) ?? 0,
                                                 pfEnabled: pf, pfCapped: pfCap, professionalTaxMonthly: NumberFormats.parse(pt) ?? 0,
                                                 otherDeductionsMonthly: NumberFormats.parse(otherDed) ?? 0, taxMode: taxMode,
                                                 manualTdsMonthly: NumberFormats.parse(tds) ?? 0))
        }.mapError { $0 as? CalcError ?? .invalid("Check the values") } : nil

        Form {
            Section {
                Picker("Enter", selection: $annualInput) { Text("Enter monthly").tag(false); Text("Enter yearly").tag(true) }
                    .pickerStyle(.segmented)
            } footer: { Text(host.tool.description) }
            Section("Earnings \(per)") {
                NumberField(label: "Basic salary", text: $basic, prefix: "₹", error: submitted ? vBasic.error : nil)
                NumberField(label: "HRA", text: $hra, prefix: "₹")
                NumberField(label: "Other allowances", text: $other, prefix: "₹", supporting: "Special, conveyance…")
            }
            Section("Deductions per month") {
                Toggle("Employee PF (12% of basic)", isOn: $pf)
                if pf { Toggle("Cap PF at ₹15,000 basic (₹1,800/month)", isOn: $pfCap) }
                NumberField(label: "Professional tax", text: $pt, prefix: "₹", supporting: "Varies by state; ₹200 is common, some states have none")
                NumberField(label: "Other deductions", text: $otherDed, prefix: "₹", supporting: "Insurance, loans…")
            }
            Section("Income tax") {
                Picker("Income tax", selection: $taxMode) { ForEach(TaxMode.allCases) { Text($0.label).tag($0) } }
                    .pickerStyle(.segmented)
                switch taxMode {
                case .manual: NumberField(label: "TDS per month", text: $tds, prefix: "₹", supporting: "From your payslip")
                case .newRegime: InfoBanner(text: "\(IncomeTaxNewRegime.label): ₹75,000 standard deduction, 87A rebate up to ₹12 lakh taxable income, 4% cess. Surcharge and exemptions aren't included. Check the slabs for the current year.", tone: .warning)
                case .none: EmptyView()
                }
            }
            FormActions(onPrimary: { submitted = true }, onReset: { basic = ""; hra = ""; other = ""; otherDed = ""; tds = ""; pt = "200"; submitted = false })
            switch outcome {
            case .failure(let e)?: Section { InfoBanner(text: e.message, tone: .error) }
            case .success(let r)?:
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: "Estimated take-home per month", value: rs(r.takeHomeMonthly), emphasized: true),
                             ResultLine(label: "Take-home per year", value: rs(r.takeHomeAnnual)),
                             ResultLine(label: "Gross per month", value: rs(r.grossMonthly)),
                             ResultLine(label: "Gross per year", value: rs(r.grossAnnual))]
                    if r.pfMonthly > 0 { l.append(ResultLine(label: "Employee PF", value: rs(r.pfMonthly))) }
                    if r.professionalTaxMonthly > 0 { l.append(ResultLine(label: "Professional tax", value: rs(r.professionalTaxMonthly))) }
                    if r.otherDeductionsMonthly > 0 { l.append(ResultLine(label: "Other deductions", value: rs(r.otherDeductionsMonthly))) }
                    if taxMode != .none { l.append(ResultLine(label: "Income tax per month", value: rs(r.taxMonthly))) }
                    if taxMode == .newRegime { l.append(ResultLine(label: "Income tax per year", value: rs(r.taxAnnual))) }
                    l.append(ResultLine(label: "Total deductions per month", value: rs(r.totalDeductionsMonthly)))
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "Salary estimate",
                              note: "Estimate only — not a tax assessment or payslip. Your employer's figures depend on your actual salary structure and declarations.")
                SaveToHistoryButton {
                    host.saveToHistory("Take-home \(rs(r.takeHomeMonthly))/month (gross \(rs(r.grossMonthly)))", detail: "Salary",
                                       payload: ["annual": annualInput, "basic": basic, "hra": hra, "other": other, "pf": pf, "pfCap": pfCap,
                                                 "pt": pt, "od": otherDed, "tax": taxMode.rawValue, "tds": tds])
                }
            case nil: EmptyView()
            }
        }
    }
}
