import SwiftUI
import SwiftData
import CalculatorHubCore

/// A DatePicker bound to a calendar date (no time zone surprises).
private struct CivilDatePicker: View {
    let label: String
    @Binding var date: CivilDate
    var body: some View {
        DatePicker(label, selection: Binding(get: { date.date() }, set: { date = CivilDate($0) }), displayedComponents: .date)
    }
}

/// A DatePicker for clock times, in 12- or 24-hour style.
private struct ClockPicker: View {
    let label: String
    @Binding var time: ClockTime
    let use24h: Bool
    var body: some View {
        DatePicker(label, selection: Binding(
            get: { Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date() },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); time = ClockTime(c.hour ?? 0, c.minute ?? 0) }),
                   displayedComponents: .hourAndMinute)
            .environment(\.locale, Locale(identifier: use24h ? "en_GB" : "en_US"))
    }
}

// MARK: - Age

struct AgeView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \AgeProfile.name, order: .forward) private var profiles: [AgeProfile]
    @State private var dob: CivilDate?
    @State private var asOf: CivilDate
    @State private var name = ""
    @State private var submitted: Bool
    @State private var notice: String?
    @State private var toDelete: AgeProfile?

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _dob = State(initialValue: p.flatMap { CivilDate(iso: $0.str("dob")) })
        _asOf = State(initialValue: p.flatMap { CivilDate(iso: $0.str("asOf")) } ?? .today())
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let dobError: String? = dob == nil ? "Choose a date of birth" : (dob! > asOf ? "Date of birth can't be after \(formatDate(asOf))" : nil)
        let r = (submitted && dobError == nil) ? try? AgeMath.age(dob: dob!, asOf: asOf) : nil

        Form {
            Section {
                if let d = dob {
                    CivilDatePicker(label: "Date of birth", date: Binding(get: { d }, set: { dob = $0; submitted = true }))
                } else {
                    Button("Choose date of birth") { dob = CivilDate.today().plusMonths(-12 * 25); submitted = false }
                }
                if submitted, let dobError { Label(dobError, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(Kolam.danger) }
                CivilDatePicker(label: "Age on", date: $asOf)
            } footer: { Text("“Age on” is today by default. " + host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { dob = nil; asOf = .today(); submitted = false })
            if let r, let dob {
                let lines = [
                    ResultLine(label: "Age", value: "\(r.years) years \(r.months) months \(r.days) days", emphasized: true),
                    ResultLine(label: "Total days", value: whole(r.totalDays)),
                    ResultLine(label: "Total weeks", value: whole(r.totalWeeks)),
                    ResultLine(label: "Total months", value: whole(r.totalMonths)),
                    ResultLine(label: "Next birthday", value: formatDay(r.nextBirthday)),
                    ResultLine(label: "Countdown", value: r.daysToNextBirthday == 0 ? "Today! Happy birthday 🎉" : "\(plural(r.daysToNextBirthday, "day")) (turns \(r.turningAge))"),
                ]
                ResultSection(host: host, lines: lines, shareTitle: "Age")
                SaveToHistoryButton {
                    host.saveToHistory("Age \(r.years)y \(r.months)m \(r.days)d (born \(formatDate(dob)))", detail: "Age",
                                       payload: ["dob": dob.description, "asOf": asOf.description])
                }
                Section {
                    HStack {
                        TextField("Name", text: $name).textContentType(.name)
                        Button { saveProfile(dob) } label: { Image(systemName: "person.badge.plus") }
                            .accessibilityLabel("Save profile")
                    }
                    if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                } header: { Text("Save as a profile") }
            }
            if !profiles.isEmpty {
                Section("Saved profiles") {
                    ForEach(profiles) { pr in
                        if let d = CivilDate(iso: pr.dob) {
                            let a = d > .today() ? nil : try? AgeMath.age(dob: d, asOf: .today())
                            Button {
                                dob = d; asOf = .today(); submitted = true
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(pr.name).foregroundStyle(.primary)
                                    Text(formatDate(d) + (a.map { " · \($0.years) yrs · birthday in \(plural($0.daysToNextBirthday, "day"))" } ?? ""))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions { Button("Delete", role: .destructive) { toDelete = pr } }
                        }
                    }
                }
            }
        }
        .confirmationDialog("Delete profile?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let p = toDelete { context.delete(p); try? context.save() }; toDelete = nil }
        } message: { Text("This removes the saved profile from this iPhone.") }
    }

    /// Name + date of birth is unique, as on Android.
    private func saveProfile(_ d: CivilDate) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { notice = "Enter a name for this profile"; return }
        if profiles.contains(where: { $0.name == trimmed && $0.dob == d.description }) {
            notice = "\(trimmed) with this date is already saved"
            return
        }
        context.insert(AgeProfile(name: trimmed, dob: d.description))
        try? context.save()
        notice = "Saved \(trimmed)"
        name = ""
    }
}

// MARK: - Date

enum DateMode: String, CaseIterable, Identifiable {
    case between = "Between", add = "Add", countdown = "Countdown"
    var id: String { rawValue }
    var label: String { switch self { case .between: return "Between dates"; case .add: return "Add / subtract"; case .countdown: return "Countdown" } }
}

struct DateToolView: View {
    let host: ToolHost
    @State private var mode: DateMode
    @State private var start: CivilDate
    @State private var end: CivilDate
    @State private var includeEnd: Bool
    @State private var days: String
    @State private var subtract: Bool
    @State private var workingOnly: Bool
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _mode = State(initialValue: DateMode(rawValue: p?.str("mode") ?? "") ?? .between)
        _start = State(initialValue: p.flatMap { CivilDate(iso: $0.str("start")) } ?? .today())
        _end = State(initialValue: p.flatMap { CivilDate(iso: $0.str("end")) } ?? CivilDate.today().plusDays(30))
        _includeEnd = State(initialValue: p?.bool("incl") ?? false)
        _days = State(initialValue: p?.str("days") ?? "")
        _subtract = State(initialValue: p?.bool("sub") ?? false)
        _workingOnly = State(initialValue: p?.bool("work") ?? false)
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let vDays = Validate.number(days, "number of days", min: 0, max: 100_000)
        let lines: [ResultLine]? = submitted ? results(vDays) : nil
        Form {
            Section {
                Picker("Calculation", selection: Binding(get: { mode }, set: { mode = $0; submitted = false })) {
                    ForEach(DateMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                switch mode {
                case .between:
                    CivilDatePicker(label: "Start date", date: $start)
                    CivilDatePicker(label: "End date", date: $end)
                    Toggle("Include the end date", isOn: $includeEnd)
                case .add:
                    CivilDatePicker(label: "Start date", date: $start)
                    Picker("Direction", selection: $subtract) { Text("Add").tag(false); Text("Subtract").tag(true) }
                        .pickerStyle(.segmented)
                    NumberField(label: "Days", text: $days, error: submitted ? (vDays.error ?? ((vDays.value.map { $0 != $0.truncated } ?? false) ? "Use whole days" : nil)) : nil, allowDecimal: false)
                    Toggle("Count working days only (skip Sat & Sun)", isOn: $workingOnly)
                case .countdown:
                    CivilDatePicker(label: "Event date", date: Binding(get: { end }, set: { end = $0; submitted = true }))
                }
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { start = .today(); end = CivilDate.today().plusDays(30); days = ""; submitted = false })
            if let lines {
                ResultSection(host: host, lines: lines, title: mode.label, shareTitle: mode.label,
                              note: "Working days skip Saturdays and Sundays only; public holidays aren't included.")
                SaveToHistoryButton {
                    host.saveToHistory("\(mode.label): \(lines[0].value)", detail: mode.label,
                                       payload: ["mode": mode.rawValue, "start": start.description, "end": end.description, "incl": includeEnd,
                                                 "days": days, "sub": subtract, "work": workingOnly])
                }
            }
        }
    }

    private func results(_ vDays: FieldResult) -> [ResultLine]? {
        switch mode {
        case .between:
            let d = DateMath.difference(start, end, includeEnd: includeEnd)
            return [ResultLine(label: "Difference", value: plural(d.days, "day"), emphasized: true),
                    ResultLine(label: "In weeks", value: "\(plural(d.weeks, "week")) \(plural(d.remainderDays, "day"))"),
                    ResultLine(label: "In years, months, days", value: "\(d.period.years) y \(d.period.months) m \(d.period.days) d"),
                    ResultLine(label: "Working days (Mon–Fri)", value: whole(d.workingDays)),
                    ResultLine(label: "Weekend days", value: whole(d.weekendDays))]
        case .add:
            guard let amount = vDays.value, amount == amount.truncated else { return nil }
            let k = subtract ? -amount.intValue : amount.intValue
            let result = DateMath.addDays(start, k, skipWeekends: workingOnly)
            return [ResultLine(label: "Result", value: formatDay(result), emphasized: true),
                    ResultLine(label: "Calendar days apart", value: whole(abs(CivilDate.daysBetween(start, result))))]
        case .countdown:
            let today = CivilDate.today()
            let d = DateMath.difference(today, end, includeEnd: false)
            let past = end < today
            return [ResultLine(label: past ? "Days since" : (d.days == 0 ? "It's today" : "Days to go"), value: plural(d.days, "day"), emphasized: true),
                    ResultLine(label: "Working days", value: whole(d.workingDays)),
                    ResultLine(label: "Date", value: formatDay(end))]
        }
    }
}

// MARK: - Time

enum TimeMode: String, CaseIterable, Identifiable {
    case durations = "Durations", clock = "Clock", elapsed = "Elapsed", convert = "Convert"
    var id: String { rawValue }
    var label: String { switch self { case .durations: return "Add / subtract"; case .clock: return "Clock time ±"; case .elapsed: return "Elapsed"; case .convert: return "Convert" } }
}

enum TimeUnitKind: String, CaseIterable, Identifiable {
    case seconds = "Seconds", minutes = "Minutes", hours = "Hours", days = "Days"
    var id: String { rawValue }
    var seconds: Double { switch self { case .seconds: return 1; case .minutes: return 60; case .hours: return 3600; case .days: return 86_400 } }
}

struct TimeToolView: View {
    let host: ToolHost
    @Environment(AppSettings.self) private var settings
    @State private var mode: TimeMode
    @State private var h1: String
    @State private var m1: String
    @State private var s1: String
    @State private var h2: String
    @State private var m2: String
    @State private var s2: String
    @State private var subtract: Bool
    @State private var t1: ClockTime
    @State private var t2: ClockTime
    @State private var value: String
    @State private var unit: TimeUnitKind
    @State private var use24: Bool?
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _mode = State(initialValue: TimeMode(rawValue: p?.str("mode") ?? "") ?? .durations)
        _h1 = State(initialValue: p?.str("h1") ?? ""); _m1 = State(initialValue: p?.str("m1") ?? ""); _s1 = State(initialValue: p?.str("s1") ?? "")
        _h2 = State(initialValue: p?.str("h2") ?? ""); _m2 = State(initialValue: p?.str("m2") ?? ""); _s2 = State(initialValue: p?.str("s2") ?? "")
        _subtract = State(initialValue: p?.bool("sub") ?? false)
        _t1 = State(initialValue: p.flatMap { ClockTime(iso: $0.str("t1")) } ?? ClockTime(9, 0))
        _t2 = State(initialValue: p.flatMap { ClockTime(iso: $0.str("t2")) } ?? ClockTime(17, 30))
        _value = State(initialValue: p?.str("value") ?? "")
        _unit = State(initialValue: TimeUnitKind(rawValue: p?.str("unit") ?? "") ?? .minutes)
        _submitted = State(initialValue: p != nil)
    }

    private func secs(_ h: String, _ m: String, _ s: String) -> Int { TimeMath.toSeconds(Int(h) ?? 0, Int(m) ?? 0, Int(s) ?? 0) }

    var body: some View {
        let is24 = use24 ?? settings.use24HourClock
        let lines: [ResultLine]? = submitted ? results(is24) : nil
        Form {
            Section {
                Picker("Calculation", selection: Binding(get: { mode }, set: { mode = $0; submitted = false })) {
                    ForEach(TimeMode.allCases) { Text($0.label).tag($0) }
                }
                if mode == .clock || mode == .elapsed {
                    Picker("Clock", selection: Binding(get: { is24 }, set: { use24 = $0 })) { Text("12-hour").tag(false); Text("24-hour").tag(true) }
                        .pickerStyle(.segmented)
                }
            } footer: { Text(host.tool.description) }
            switch mode {
            case .durations:
                Section("First duration") { hms($h1, $m1, $s1) }
                Section {
                    Picker("Operation", selection: $subtract) { Text("+ Add").tag(false); Text("− Subtract").tag(true) }.pickerStyle(.segmented)
                }
                Section("Second duration") { hms($h2, $m2, $s2) }
            case .clock:
                Section {
                    ClockPicker(label: "Start time", time: $t1, use24h: is24)
                    Picker("Operation", selection: $subtract) { Text("+ Add").tag(false); Text("− Subtract").tag(true) }.pickerStyle(.segmented)
                    hms($h2, $m2, $s2)
                }
            case .elapsed:
                Section {
                    ClockPicker(label: "From", time: $t1, use24h: is24)
                    ClockPicker(label: "To", time: $t2, use24h: is24)
                }
            case .convert:
                Section {
                    NumberField(label: "Value", text: $value)
                    Picker("Unit", selection: $unit) { ForEach(TimeUnitKind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    if submitted && Double(value) == nil { InfoBanner(text: "Enter a number", tone: .error) }
                }
            }
            FormActions(onPrimary: { submitted = true }, onReset: {
                h1 = ""; m1 = ""; s1 = ""; h2 = ""; m2 = ""; s2 = ""; value = ""; t1 = ClockTime(9, 0); t2 = ClockTime(17, 30); submitted = false
            })
            if let lines {
                ResultSection(host: host, lines: lines, title: mode.label, shareTitle: mode.label)
                SaveToHistoryButton {
                    host.saveToHistory("\(mode.label): \(lines[0].value)", detail: mode.label,
                                       payload: ["mode": mode.rawValue, "h1": h1, "m1": m1, "s1": s1, "h2": h2, "m2": m2, "s2": s2, "sub": subtract,
                                                 "t1": t1.iso, "t2": t2.iso, "value": value, "unit": unit.rawValue])
                }
            }
        }
    }

    @ViewBuilder private func hms(_ h: Binding<String>, _ m: Binding<String>, _ s: Binding<String>) -> some View {
        NumberField(label: "Hours", text: h, allowDecimal: false)
        NumberField(label: "Minutes", text: m, allowDecimal: false)
        NumberField(label: "Seconds", text: s, allowDecimal: false)
    }

    private func results(_ is24: Bool) -> [ResultLine]? {
        switch mode {
        case .durations:
            let total = secs(h1, m1, s1) + (subtract ? -1 : 1) * secs(h2, m2, s2)
            return [ResultLine(label: "Result", value: TimeMath.formatDuration(total), emphasized: true),
                    ResultLine(label: "In minutes", value: NumberFormats.decimal(Double(total) / 60, maxFractionDigits: 2)),
                    ResultLine(label: "In seconds", value: whole(total))]
        case .clock:
            let (t, dayShift) = TimeMath.addToClock(t1, (subtract ? -1 : 1) * secs(h2, m2, s2))
            let shift = dayShift == 0 ? "Same day" : (dayShift > 0 ? "+\(plural(dayShift, "day"))" : "−\(plural(-dayShift, "day"))")
            return [ResultLine(label: "Time", value: t.formatted(use24h: is24) + (t.second != 0 ? String(format: ":%02d", t.second) : ""), emphasized: true),
                    ResultLine(label: "Day", value: shift)]
        case .elapsed:
            let e = TimeMath.elapsed(t1, t2)
            var l = [ResultLine(label: "Elapsed", value: TimeMath.formatDuration(e), emphasized: true),
                     ResultLine(label: "In hours", value: NumberFormats.decimal(Double(e) / 3600, maxFractionDigits: 2))]
            if t2.secondOfDay < t1.secondOfDay { l.append(ResultLine(label: "Note", value: "Ends the next day")) }
            return l
        case .convert:
            guard let v = Double(value) else { return nil }
            let seconds = v * unit.seconds
            let all = TimeUnitKind.allCases.map { ResultLine(label: $0.rawValue, value: NumberFormats.decimal(seconds / $0.seconds, maxFractionDigits: 4), emphasized: $0 == unit) }
            return all.filter(\.emphasized) + all.filter { !$0.emphasized } + [ResultLine(label: "As h m s", value: TimeMath.formatDuration(Int(seconds)))]
        }
    }
}
