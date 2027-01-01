import SwiftUI

struct ToolCategory: Hashable, Identifiable {
    let id: String
    let title: String
}

struct ToolDefinition: Hashable, Identifiable {
    let id: String
    let title: String
    let description: String
    let category: ToolCategory
    /// SF Symbol
    let icon: String
    var keywords: [String] = []
    var featured = false

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return true }
        return tr(title).lowercased().contains(q) || tr(description).lowercased().contains(q) || title.lowercased().contains(q) || description.lowercased().contains(q) || keywords.contains { $0.contains(q) }
    }
}

/// Calculator Hub catalogue: the same 15 tools, categories and search keywords as the Android app.
enum Catalog {
    static let everyday = ToolCategory(id: "everyday", title: "Everyday")
    static let money = ToolCategory(id: "money", title: "Money & tax")
    static let converters = ToolCategory(id: "convert", title: "Converters")
    static let dateTime = ToolCategory(id: "datetime", title: "Date & time")
    static let health = ToolCategory(id: "health", title: "Health")
    static let categories = [everyday, money, converters, dateTime, health]

    static let all: [ToolDefinition] = [
        ToolDefinition(id: "basic", title: "Basic Calculator", description: "Add, subtract, multiply, divide and percentages, with history", category: everyday, icon: "plus.forwardslash.minus",
                       keywords: ["calculator", "add", "plus", "minus", "multiply", "divide", "sum", "math"], featured: true),
        ToolDefinition(id: "emi", title: "EMI Calculator", description: "Monthly instalment, total interest and repayment schedule for any loan", category: money, icon: "building.columns",
                       keywords: ["loan", "home loan", "car loan", "personal loan", "interest", "amortisation", "amortization", "mortgage", "instalment"], featured: true),
        ToolDefinition(id: "gst", title: "GST Calculator", description: "Add or remove GST with CGST, SGST and IGST split", category: money, icon: "doc.text",
                       keywords: ["tax", "cgst", "sgst", "igst", "invoice", "inclusive", "exclusive"], featured: true),
        ToolDefinition(id: "discount", title: "Discount Calculator", description: "Sale price and savings, including extra discounts", category: money, icon: "tag",
                       keywords: ["sale", "offer", "off", "price", "savings", "coupon", "deal"]),
        ToolDefinition(id: "percentage", title: "Percentage Calculator", description: "Percent of a value, change, difference and original value", category: everyday, icon: "percent",
                       keywords: ["percent", "increase", "decrease", "growth", "marks", "ratio", "compare"]),
        ToolDefinition(id: "tip", title: "Tip Calculator", description: "Tip amount and each person's share of the bill", category: everyday, icon: "fork.knife",
                       keywords: ["restaurant", "split", "bill", "service", "gratuity", "share"]),
        ToolDefinition(id: "age", title: "Age Calculator", description: "Exact age in years, months and days, and your next birthday", category: dateTime, icon: "birthday.cake",
                       keywords: ["birthday", "dob", "date of birth", "born", "how old", "profile"], featured: true),
        ToolDefinition(id: "date", title: "Date Calculator", description: "Days between dates, working days, and adding or subtracting days", category: dateTime, icon: "calendar",
                       keywords: ["days between", "difference", "working days", "business days", "weekend", "countdown", "deadline", "add days"]),
        ToolDefinition(id: "time", title: "Time Calculator", description: "Add and subtract times, elapsed time and unit conversion", category: dateTime, icon: "clock",
                       keywords: ["hours", "minutes", "seconds", "duration", "elapsed", "clock", "24 hour", "12 hour"]),
        ToolDefinition(id: "units", title: "Unit Converter", description: "Length, weight, temperature, area, volume, speed and more", category: converters, icon: "ruler",
                       keywords: ["convert", "length", "weight", "temperature", "celsius", "fahrenheit", "area", "volume", "speed", "pressure", "energy", "power", "data", "kg", "pound", "km", "mile", "feet", "acre", "gb", "mb"]),
        ToolDefinition(id: "currency", title: "Currency Converter", description: "Convert between rupees and 30 major currencies", category: converters, icon: "dollarsign.arrow.circlepath",
                       keywords: ["exchange rate", "forex", "dollar", "usd", "euro", "pound", "inr", "rupee", "money"], featured: true),
        ToolDefinition(id: "fuel", title: "Fuel Cost Calculator", description: "Fuel needed and cost for a trip", category: everyday, icon: "fuelpump",
                       keywords: ["petrol", "diesel", "mileage", "trip", "travel", "journey", "car", "bike", "cng"]),
        ToolDefinition(id: "electricity", title: "Electricity Bill Calculator", description: "Estimate your bill from units and slab rates", category: money, icon: "bolt",
                       keywords: ["power bill", "current bill", "units", "kwh", "tariff", "slab", "eb bill"]),
        ToolDefinition(id: "bmi", title: "BMI Calculator", description: "Body mass index with history of your measurements", category: health, icon: "scalemass",
                       keywords: ["weight", "height", "body mass", "obesity", "fitness", "health"]),
        ToolDefinition(id: "salary", title: "Salary Calculator", description: "Estimated take-home pay after PF, tax and deductions", category: money, icon: "indianrupeesign",
                       keywords: ["ctc", "in hand", "take home", "net pay", "pf", "income tax", "hra", "payslip"]),
    ]

    static func tool(_ id: String) -> ToolDefinition? { all.first { $0.id == id } }

    @MainActor @ViewBuilder
    static func content(for tool: ToolDefinition, host: ToolHost) -> some View {
        switch tool.id {
        case "basic": BasicCalculatorView(host: host)
        case "emi": EmiView(host: host)
        case "gst": GstView(host: host)
        case "discount": DiscountView(host: host)
        case "percentage": PercentageView(host: host)
        case "tip": TipView(host: host)
        case "age": AgeView(host: host)
        case "date": DateToolView(host: host)
        case "time": TimeToolView(host: host)
        case "units": UnitConverterView(host: host)
        case "currency": CurrencyView(host: host)
        case "fuel": FuelView(host: host)
        case "electricity": ElectricityView(host: host)
        case "bmi": BmiView(host: host)
        case "salary": SalaryView(host: host)
        default: ContentUnavailableView("Tool not found", systemImage: "questionmark.circle")
        }
    }
}
