import SwiftUI
import CalculatorHubCore

// MARK: - Unit converter

struct UnitConverterView: View {
    let host: ToolHost
    @State private var category: UnitCategory
    @State private var fromId: String
    @State private var toId: String
    @State private var value: String

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        let c = UnitCategory(rawValue: p?.str("cat") ?? "") ?? .length
        _category = State(initialValue: c)
        _fromId = State(initialValue: p?.str("from", UnitConverter.defaults[c]!.0) ?? UnitConverter.defaults[c]!.0)
        _toId = State(initialValue: p?.str("to", UnitConverter.defaults[c]!.1) ?? UnitConverter.defaults[c]!.1)
        _value = State(initialValue: p?.str("value", "1") ?? "1")
    }

    var body: some View {
        let units = UnitConverter.units[category]!
        let from = units.first { $0.id == fromId } ?? units[0]
        let to = units.first { $0.id == toId } ?? units[1]
        let v = Validate.number(value, "value")
        let converted: Result<Decimal, CalcError>? = v.value.map { input in
            Result { try UnitConverter.convert(category, input, from: from, to: to) }.mapError { $0 as? CalcError ?? .invalid("Can't convert") }
        }

        Form {
            Section {
                Picker("Category", selection: Binding(get: { category }, set: { c in
                    category = c
                    fromId = UnitConverter.defaults[c]!.0
                    toId = UnitConverter.defaults[c]!.1
                })) { ForEach(UnitCategory.allCases) { Text($0.label).tag($0) } }
                NumberField(label: "Value", text: $value, suffix: from.symbol, error: v.error, allowNegative: category == .temperature)
                Picker("From", selection: $fromId) { ForEach(units) { Text("\($0.label) (\($0.symbol))").tag($0.id) } }
                Button { let f = fromId; fromId = toId; toId = f } label: { Label("Swap units", systemImage: "arrow.up.arrow.down") }
                Picker("To", selection: $toId) { ForEach(units) { Text("\($0.label) (\($0.symbol))").tag($0.id) } }
            } footer: { Text(host.tool.description) }

            switch converted {
            case .failure(let e)?: Section { InfoBanner(text: e.message, tone: .error) }
            case .success(let result)?:
                let input = v.value!
                let headline = "\(UnitConverter.format(input)) \(from.symbol) = \(UnitConverter.format(result)) \(to.symbol)"
                let others = units.filter { $0.id != from.id && $0.id != to.id }.compactMap { u -> ResultLine? in
                    guard let x = try? UnitConverter.convert(category, input, from: from, to: u) else { return nil }
                    return ResultLine(label: u.label, value: "\(UnitConverter.format(x)) \(u.symbol)")
                }
                let lines = [ResultLine(label: to.label, value: "\(UnitConverter.format(result)) \(to.symbol)", emphasized: true)] + others
                ResultSection(host: host, lines: lines, title: "\(UnitConverter.format(input)) \(from.symbol) equals", shareTitle: headline,
                              note: category == .volume ? "Cup, tablespoon and teaspoon use metric sizes (250, 15, 5 ml)."
                                  : (category == .data ? "kB/MB/GB are powers of 1000; KiB/MiB/GiB are powers of 1024 (what phones often show as 'GB')." : nil))
                SaveToHistoryButton {
                    host.saveToHistory(headline, detail: category.label, payload: ["cat": category.rawValue, "from": from.id, "to": to.id, "value": value])
                }
            case nil: EmptyView()
            }
        }
    }
}

// MARK: - Currency

struct CurrencyView: View {
    let host: ToolHost
    @Environment(RateStore.self) private var rates
    @State private var amount: String
    @State private var from: String
    @State private var to: String
    @State private var picking: PickTarget?

    enum PickTarget: String, Identifiable { case from, to; var id: String { rawValue } }

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        _amount = State(initialValue: p?.str("amount", "1") ?? "1")
        _from = State(initialValue: p?.str("from", "USD") ?? "USD")
        _to = State(initialValue: p?.str("to", "INR") ?? "INR")
    }

    var body: some View {
        Form {
            if let table = rates.table {
                converter(table)
            } else if rates.refreshing {
                Section { HStack(spacing: 12) { ProgressView(); Text("Downloading exchange rates…") } }
            } else {
                Section {
                    ContentUnavailableView {
                        Label("No exchange rates yet", systemImage: "wifi.slash")
                    } description: {
                        Text(rates.error ?? "Connect to the internet once to download rates. They're then kept for offline use.")
                    } actions: {
                        Button("Try Again") { Task { await rates.refresh() } }.buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .task { await rates.refreshIfStale() }
        .refreshable { await rates.refresh() }
        .sheet(item: $picking) { target in
            if let table = rates.table {
                CurrencyPicker(table: table, selected: target == .from ? from : to) { code in
                    if target == .from { from = code } else { to = code }
                    picking = nil
                }
            }
        }
    }

    @ViewBuilder private func converter(_ table: RateTable) -> some View {
        let v = Validate.nonNegative(amount, "amount", max: dec("1e15"))
        Section {
            NumberField(label: "Amount", text: $amount, suffix: from, error: v.error)
            currencyRow("From", from, table) { picking = .from }
            Button { let f = from; from = to; to = f } label: { Label("Swap currencies", systemImage: "arrow.up.arrow.down") }
            currencyRow("To", to, table) { picking = .to }
        } footer: { Text(host.tool.description) }

        if let fr = table.rate(from), let tr = table.rate(to) {
            if let a = v.value, let result = try? CurrencyMath.convert(a, fromPerBase: fr, toPerBase: tr) {
                let rate = CurrencyMath.rate(fromPerBase: fr, toPerBase: tr)
                let lines = [
                    ResultLine(label: "\(NumberFormats.decimal(a.doubleValue, maxFractionDigits: 2)) \(from) =", value: "\(money(result)) \(to)", emphasized: true),
                    ResultLine(label: "Rate", value: "1 \(from) = \(rate.rounded(6).plainString) \(to)"),
                    ResultLine(label: "Inverse", value: "1 \(to) = \((1 / rate).rounded(6).plainString) \(from)"),
                    ResultLine(label: "Rates dated", value: table.date),
                    ResultLine(label: "Last updated", value: table.fetchedAt.formatted(date: .abbreviated, time: .shortened)),
                ]
                ResultSection(host: host, lines: lines, shareTitle: "Currency conversion",
                              note: "Reference rates from the \(table.provider), published once per working day. Banks and card networks charge different rates and fees.")
                SaveToHistoryButton {
                    host.saveToHistory("\(amount) \(from) = \(money(result)) \(to) (\(table.date))", detail: "Currency", payload: ["amount": amount, "from": from, "to": to])
                }
            }
        } else {
            Section { InfoBanner(text: "This currency isn't in the latest rate table. Choose another.", tone: .error) }
        }
        Section {
            Button { Task { await rates.refresh() } } label: {
                Label(rates.refreshing ? "Updating…" : "Update rates", systemImage: "arrow.clockwise")
            }
            .disabled(rates.refreshing)
            if let error = rates.error { InfoBanner(text: "\(error) Showing saved rates from \(table.date).", tone: .warning) }
        }
    }

    private func currencyRow(_ label: String, _ code: String, _ table: RateTable, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LabeledContent(label) {
                Text("\(code) · \(table.names[code] ?? "")").foregroundStyle(.primary)
            }
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Choose a currency")
    }

    private func money(_ v: Decimal) -> String {
        NumberFormats.decimal(v.rounded(4).doubleValue, maxFractionDigits: v.absValue < 1 ? 4 : 2)
    }
}

private struct CurrencyPicker: View {
    let table: RateTable
    let selected: String
    let onPick: (String) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let list = table.perBase.keys.sorted().filter {
            query.isEmpty || $0.localizedCaseInsensitiveContains(query) || (table.names[$0] ?? "").localizedCaseInsensitiveContains(query)
        }
        NavigationStack {
            List(list, id: \.self) { code in
                Button { onPick(code) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: code).font(.body.weight(.semibold)).foregroundStyle(.primary)
                            Text(table.names[code] ?? "").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if code == selected { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                }
            }
            .overlay { if list.isEmpty { ContentUnavailableView("No match", systemImage: "magnifyingglass", description: Text("Try a code like INR or a name like rupee.")) } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search code or name")
            .navigationTitle("Choose currency")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
