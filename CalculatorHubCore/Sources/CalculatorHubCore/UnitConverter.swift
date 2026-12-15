import Foundation

/// A unit is defined by how many base units it equals (exact where the definition is exact).
public struct MeasureUnit: Hashable, Identifiable {
    public let id: String, label: String, symbol: String, toBase: Decimal
}

public enum UnitCategory: String, CaseIterable, Identifiable {
    case length = "Length", weight = "Weight", temperature = "Temperature", area = "Area", volume = "Volume"
    case speed = "Speed", pressure = "Pressure", energy = "Energy", power = "Power", data = "Data"
    public var id: String { rawValue }
    public var label: String { self == .data ? "Data storage" : rawValue }
}

public enum UnitConverter {
    private static func u(_ id: String, _ label: String, _ symbol: String, _ toBase: String) -> MeasureUnit {
        MeasureUnit(id: id, label: label, symbol: symbol, toBase: dec(toBase))
    }

    // Base units: metre, kilogram, square metre, litre, m/s, pascal, joule, watt, byte. Temperature is affine (handled separately).
    public static let units: [UnitCategory: [MeasureUnit]] = [
        .length: [
            u("mm", "Millimetre", "mm", "0.001"), u("cm", "Centimetre", "cm", "0.01"), u("m", "Metre", "m", "1"),
            u("km", "Kilometre", "km", "1000"), u("in", "Inch", "in", "0.0254"), u("ft", "Foot", "ft", "0.3048"),
            u("yd", "Yard", "yd", "0.9144"), u("mi", "Mile", "mi", "1609.344"), u("nmi", "Nautical mile", "nmi", "1852"),
        ],
        .weight: [
            u("mg", "Milligram", "mg", "0.000001"), u("g", "Gram", "g", "0.001"), u("kg", "Kilogram", "kg", "1"),
            u("t", "Tonne", "t", "1000"), u("quintal", "Quintal", "q", "100"), u("oz", "Ounce", "oz", "0.028349523125"),
            u("lb", "Pound", "lb", "0.45359237"), u("st", "Stone", "st", "6.35029318"), u("ct", "Carat", "ct", "0.0002"),
            u("tola", "Tola", "tola", "0.01166375"),
        ],
        .temperature: [u("c", "Celsius", "°C", "1"), u("f", "Fahrenheit", "°F", "1"), u("k", "Kelvin", "K", "1")],
        .area: [
            u("cm2", "Square centimetre", "cm²", "0.0001"), u("m2", "Square metre", "m²", "1"), u("km2", "Square kilometre", "km²", "1000000"),
            u("ft2", "Square foot", "ft²", "0.09290304"), u("yd2", "Square yard (gaj)", "yd²", "0.83612736"), u("acre", "Acre", "ac", "4046.8564224"),
            u("ha", "Hectare", "ha", "10000"), u("in2", "Square inch", "in²", "0.00064516"), u("mi2", "Square mile", "mi²", "2589988.110336"),
        ],
        .volume: [
            u("ml", "Millilitre", "ml", "0.001"), u("l", "Litre", "L", "1"), u("m3", "Cubic metre", "m³", "1000"),
            u("tsp", "Teaspoon (metric)", "tsp", "0.005"), u("tbsp", "Tablespoon (metric)", "tbsp", "0.015"), u("cup", "Cup (metric)", "cup", "0.25"),
            u("usgal", "US gallon", "US gal", "3.785411784"), u("ukgal", "UK gallon", "UK gal", "4.54609"),
            u("usfloz", "US fluid ounce", "US fl oz", "0.0295735295625"), u("ft3", "Cubic foot", "ft³", "28.316846592"),
        ],
        .speed: [
            u("mps", "Metre per second", "m/s", "1"), u("kmh", "Kilometre per hour", "km/h", "0.27777777777777777777777777777778"),
            u("mph", "Mile per hour", "mph", "0.44704"), u("kn", "Knot", "kn", "0.51444444444444444444444444444444"), u("fps", "Foot per second", "ft/s", "0.3048"),
        ],
        .pressure: [
            u("pa", "Pascal", "Pa", "1"), u("kpa", "Kilopascal", "kPa", "1000"), u("bar", "Bar", "bar", "100000"),
            u("atm", "Atmosphere", "atm", "101325"), u("psi", "Pound per sq. inch", "psi", "6894.757293168361"),
            u("mmhg", "Millimetre of mercury", "mmHg", "133.322387415"), u("hpa", "Hectopascal", "hPa", "100"),
        ],
        .energy: [
            u("j", "Joule", "J", "1"), u("kj", "Kilojoule", "kJ", "1000"), u("cal", "Calorie", "cal", "4.184"),
            u("kcal", "Kilocalorie", "kcal", "4184"), u("wh", "Watt-hour", "Wh", "3600"), u("kwh", "Kilowatt-hour (unit)", "kWh", "3600000"),
            u("btu", "BTU", "BTU", "1055.05585262"), u("ev", "Electronvolt", "eV", "1.602176634e-19"),
        ],
        .power: [
            u("w", "Watt", "W", "1"), u("kw", "Kilowatt", "kW", "1000"), u("mw", "Megawatt", "MW", "1000000"),
            u("hp", "Horsepower (metric)", "PS", "735.49875"), u("hpi", "Horsepower (imperial)", "hp", "745.69987158227022"),
            u("btuh", "BTU per hour", "BTU/h", "0.29307107017222"), u("ton", "Ton of refrigeration", "TR", "3516.8528420667"),
        ],
        .data: [
            u("bit", "Bit", "bit", "0.125"), u("b", "Byte", "B", "1"),
            u("kb", "Kilobyte", "kB", "1000"), u("mb", "Megabyte", "MB", "1000000"), u("gb", "Gigabyte", "GB", "1000000000"), u("tb", "Terabyte", "TB", "1000000000000"),
            u("kib", "Kibibyte", "KiB", "1024"), u("mib", "Mebibyte", "MiB", "1048576"), u("gib", "Gibibyte", "GiB", "1073741824"), u("tib", "Tebibyte", "TiB", "1099511627776"),
        ],
    ]

    /// Starting from/to pair for each category: the conversion people most often need.
    public static let defaults: [UnitCategory: (String, String)] = [
        .length: ("m", "ft"), .weight: ("kg", "lb"), .temperature: ("c", "f"), .area: ("ft2", "m2"), .volume: ("l", "ml"),
        .speed: ("kmh", "mph"), .pressure: ("bar", "psi"), .energy: ("kcal", "kj"), .power: ("kw", "hp"), .data: ("gb", "gib"),
    ]

    public static func convert(_ category: UnitCategory, _ value: Decimal, from: MeasureUnit, to: MeasureUnit) throws -> Decimal {
        if category == .temperature { return try convertTemperature(value, from.id, to.id) }
        return value * from.toBase / to.toBase
    }

    static let zeroK = dec("273.15")
    static let nineFifths = dec("1.8")

    static func convertTemperature(_ v: Decimal, _ from: String, _ to: String) throws -> Decimal {
        let celsius: Decimal
        switch from { case "f": celsius = (v - 32) / nineFifths; case "k": celsius = v - zeroK; default: celsius = v }
        try require(celsius >= -zeroK, "That's below absolute zero")
        switch to { case "f": return celsius * nineFifths + 32; case "k": return celsius + zeroK; default: return celsius }
    }

    /// Up to 10 significant digits; scientific notation only for very small/large magnitudes.
    public static func format(_ v: Decimal) -> String {
        if v == 0 { return "0" }
        let r = v.roundedSignificant(10, .halfEven)
        let a = r.absValue
        guard a >= dec("1e15") || a < dec("1e-6") else { return r.plainString }
        // Scientific: "1.602176634e-19", "2.5e15" (BigDecimal.toString style, lower-case e, no "+").
        let exp = a.magnitude10
        var mantissa = a
        if exp > 0 { for _ in 0..<exp { mantissa /= 10 } } else { for _ in 0..<(-exp) { mantissa *= 10 } }
        return (r < 0 ? "-" : "") + mantissa.rounded(9, .halfEven).plainString + "e" + String(exp)
    }
}
