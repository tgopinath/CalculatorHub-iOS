import SwiftUI
import CalculatorHubCore

/// Basic Calculator: exact decimal maths, live preview, and every "=" with an operator saved to History.
struct BasicCalculatorView: View {
    let host: ToolHost
    @State private var expr: String
    @State private var shownResult = ""
    @State private var error = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    init(host: ToolHost) {
        self.host = host
        _expr = State(initialValue: host.restored?.str("expr") ?? "")
    }

    private var hasOperator: Bool { expr.contains { ExpressionEvaluator.operators.contains($0) || $0 == "%" } }

    private var preview: String {
        guard hasOperator, case .value(let v) = ExpressionEvaluator.evaluate(expr) else { return "" }
        return ExpressionEvaluator.format(v)
    }

    private let rows: [[String]] = [
        ["C", "⌫", "%", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["00", "0", ".", "="],
    ]

    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(expr.isEmpty ? "0" : expr)
                        .font(.system(size: expr.count > 14 ? 34 : 48, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .defaultScrollAnchor(.trailing)
                .accessibilityLabel("Expression \(expr.isEmpty ? "0" : expr)")
                Text(error.isEmpty ? (preview.isEmpty ? " " : "= \(preview)") : error)
                    .font(.title3).monospacedDigit()
                    .foregroundStyle(error.isEmpty ? Color.secondary : Kolam.danger)
                    .accessibilityLabel(error.isEmpty ? (preview.isEmpty ? "" : "Result \(preview)") : error)
                HStack(spacing: 20) {
                    Button {
                        host.copy((shownResult.isEmpty ? (preview.isEmpty ? expr : preview) : shownResult).replacingOccurrences(of: "−", with: "-"))
                    } label: { Image(systemName: "doc.on.doc") }
                    .accessibilityLabel("Copy result")
                    Button {
                        if case .value(let v) = ExpressionEvaluator.evaluate(expr) {
                            host.saveToHistory("\(expr) = \(ExpressionEvaluator.format(v))", detail: "Basic Calculator", payload: ["expr": expr])
                        } else { host.show("Nothing to save yet") }
                    } label: { Image(systemName: "bookmark") }
                    .accessibilityLabel("Save to History")
                }
                .font(.title3)
            }
            .padding(.horizontal, 8)

            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(rows, id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self) { key in
                            KeyButton(label: key) { press(key) }
                        }
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .sensoryFeedback(.selection, trigger: expr)
    }

    private func press(_ key: String) {
        switch key {
        case "C": expr = ""; shownResult = ""; error = ""
        case "⌫": expr = CalculatorInput.backspace(expr); shownResult = ""; error = ""
        case "=": equals()
        case "00": type("0"); type("0")
        default: type(Character(key))
        }
    }

    private func type(_ key: Character) {
        error = ""
        if !shownResult.isEmpty && (key.isNumber || key == ".") { expr = "" }
        shownResult = ""
        expr = CalculatorInput.append(expr, key)
    }

    private func equals() {
        switch ExpressionEvaluator.evaluate(expr) {
        case .value(let v):
            let formatted = ExpressionEvaluator.format(v)
            // Calculations land in History automatically on "=" (de-duplicated), as on Android.
            if hasOperator { host.saveToHistory("\(expr) = \(formatted)", detail: "Basic Calculator", payload: ["expr": expr], announce: false) }
            shownResult = formatted
            expr = formatted.replacingOccurrences(of: "-", with: "−")
        case .error(let message):
            error = message
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

private struct KeyButton: View {
    let label: String
    let action: () -> Void

    private enum Kind { case digit, op, function, equals }
    private var kind: Kind {
        switch label {
        case "=": return .equals
        case "C", "⌫", "%": return .function
        case "÷", "×", "−", "+": return .op
        default: return .digit
        }
    }
    private var spoken: String {
        switch label {
        case "⌫": return "Delete"; case "C": return "Clear"; case "×": return "Multiply"; case "÷": return "Divide"
        case "−": return "Minus"; case "+": return "Plus"; case "%": return "Percent"; case "=": return "Equals"
        case ".": return "Point"; default: return label
        }
    }

    var body: some View {
        Button(action: action) {
            Group {
                if label == "⌫" { Image(systemName: "delete.left") } else { Text(label) }
            }
            .font(.system(size: 28, weight: kind == .digit ? .regular : .medium, design: .rounded))
            .frame(maxWidth: .infinity, minHeight: 60)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(KeyPressStyle())
        .accessibilityLabel(spoken)
    }

    private var foreground: Color {
        switch kind { case .equals: return .white; case .op: return .accentColor; default: return .primary }
    }
    private var background: Color {
        switch kind {
        case .equals: return .accentColor
        case .op: return Color.accentColor.opacity(0.14)
        case .function: return Color(.tertiarySystemFill)
        case .digit: return Color(.secondarySystemGroupedBackground)
        }
    }
}

private struct KeyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
