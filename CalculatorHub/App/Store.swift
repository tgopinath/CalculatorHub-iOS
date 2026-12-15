import Foundation
import SwiftData
import CalculatorHubCore

// MARK: - Saved records (the Android app's Room tables)

/// A saved result. Reopening it refills the tool's form from `payload`.
@Model final class HistoryEntry {
    var toolId: String
    var summary: String
    var detail: String
    /// JSON object of the tool's inputs, as on Android.
    var payload: String
    var createdAt: Date

    init(toolId: String, summary: String, detail: String, payload: String, createdAt: Date = .now) {
        self.toolId = toolId; self.summary = summary; self.detail = detail; self.payload = payload; self.createdAt = createdAt
    }
}

/// Age Calculator profile. Name + date of birth is unique.
@Model final class AgeProfile {
    var name: String
    /// ISO yyyy-MM-dd
    var dob: String
    var createdAt: Date
    init(name: String, dob: String, createdAt: Date = .now) { self.name = name; self.dob = dob; self.createdAt = createdAt }
}

/// One BMI measurement.
@Model final class BmiRecord {
    var measuredAt: Date
    var heightCm: Double
    var weightKg: Double
    var bmi: Double
    init(measuredAt: Date = .now, heightCm: Double, weightKg: Double, bmi: Double) {
        self.measuredAt = measuredAt; self.heightCm = heightCm; self.weightKg = weightKg; self.bmi = bmi
    }
}

/// Saved electricity tariff. Slabs use the Android format "upTo:rate;…;-:rate". Saving under an existing name updates it.
@Model final class TariffProfile {
    var name: String
    var slabs: String
    var fixedCharge: String
    var dutyPercent: String
    var updatedAt: Date
    init(name: String, slabs: String, fixedCharge: String, dutyPercent: String, updatedAt: Date = .now) {
        self.name = name; self.slabs = slabs; self.fixedCharge = fixedCharge; self.dutyPercent = dutyPercent; self.updatedAt = updatedAt
    }
}

enum AppSchema {
    static let models: [any PersistentModel.Type] = [HistoryEntry.self, AgeProfile.self, BmiRecord.self, TariffProfile.self]
}

// MARK: - Preferences, favourites and recents (the Android app's DataStore)

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

@Observable final class AppSettings {
    private let defaults: UserDefaults
    var use24HourClock: Bool { didSet { defaults.set(use24HourClock, forKey: "use24h") } }
    var theme: ThemeMode { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    private(set) var favoriteIds: [String] { didSet { defaults.set(favoriteIds, forKey: "favorites") } }
    private(set) var recentIds: [String] { didSet { defaults.set(recentIds, forKey: "recents") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        use24HourClock = defaults.bool(forKey: "use24h")
        theme = ThemeMode(rawValue: defaults.string(forKey: "theme") ?? "") ?? .system
        favoriteIds = defaults.stringArray(forKey: "favorites") ?? []
        recentIds = defaults.stringArray(forKey: "recents") ?? []
    }

    func isFavorite(_ id: String) -> Bool { favoriteIds.contains(id) }
    func toggleFavorite(_ id: String) {
        if let i = favoriteIds.firstIndex(of: id) { favoriteIds.remove(at: i) } else { favoriteIds.append(id) }
    }
    func opened(_ id: String) { recentIds = Array(([id] + recentIds.filter { $0 != id }).prefix(8)) }
    func clearRecents() { recentIds = [] }
    func resetAll() { favoriteIds = []; recentIds = []; use24HourClock = false; theme = .system }
}

// MARK: - Exchange rates (Frankfurter / ECB, cached for offline use)

struct RateTable: Codable, Equatable {
    var provider: String
    var base: String
    /// Date the provider published the rates.
    var date: String
    var names: [String: String]
    /// Units of each currency per one unit of `base`, as plain decimal strings.
    var perBase: [String: String]
    var fetchedAt: Date

    func rate(_ code: String) -> Decimal? { perBase[code].flatMap(NumberFormats.parse) }
}

/// Frankfurter (https://frankfurter.dev): free, no key, European Central Bank reference rates published once per
/// working day (~30 currencies; no AED/SAR). The last good table is kept, so the converter works offline.
@MainActor @Observable final class RateStore {
    private(set) var table: RateTable?
    private(set) var refreshing = false
    private(set) var error: String?
    private let cacheURL: URL
    private let baseURL = "https://api.frankfurter.dev/v1"
    static let providerName = "European Central Bank via Frankfurter"

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheURL = dir.appendingPathComponent("exchange-rates.json")
        if let data = try? Data(contentsOf: cacheURL) { table = try? JSONDecoder().decode(RateTable.self, from: data) }
    }

    /// Downloads when there are no rates yet or they are older than 6 hours.
    func refreshIfStale() async {
        if let t = table, Date().timeIntervalSince(t.fetchedAt) < 6 * 3600 { return }
        await refresh()
    }

    /// On failure the previous table is kept and an error is shown.
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            async let namesData = get("\(baseURL)/currencies")
            async let latestData = get("\(baseURL)/latest?base=EUR")
            let names = try JSONDecoder().decode([String: String].self, from: try await namesData)
            let latest = try JSONSerialization.jsonObject(with: try await latestData) as? [String: Any] ?? [:]
            guard let rates = latest["rates"] as? [String: Any], let base = latest["base"] as? String, let date = latest["date"] as? String,
                  !rates.isEmpty else { throw URLError(.cannotParseResponse) }
            var perBase = [base: "1"]
            for (code, value) in rates { perBase[code] = "\(value)" }
            let t = RateTable(provider: Self.providerName, base: base, date: date, names: names, perBase: perBase, fetchedAt: .now)
            table = t
            error = nil
            if let data = try? JSONEncoder().encode(t) { try? data.write(to: cacheURL, options: .atomic) }
        } catch {
            self.error = "Couldn't update rates. Check your internet connection."
        }
    }

    func clear() {
        table = nil
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func get(_ url: String) async throws -> Data {
        var request = URLRequest(url: URL(string: url)!, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
