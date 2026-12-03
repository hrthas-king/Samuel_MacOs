import SwiftUI

enum PortfolioPrivacy {
    static let preference = "portfolio.hideAmounts"
    static let mask = "••••"

    static func display(_ value: @autoclosure () -> String, hidden: Bool) -> String {
        hidden ? mask : value()
    }
}

struct PortfolioAmountsEye: View {
    let english: Bool
    @AppStorage(PortfolioPrivacy.preference) private var hidden = false

    private var action: String {
        if hidden { return english ? "Show amounts" : "显示金额" }
        return english ? "Hide amounts" : "隐藏金额"
    }

    var body: some View {
        Button {
            hidden.toggle()
        } label: {
            Image(systemName: hidden ? "eye.slash" : "eye")
        }
        .help(action)
        .accessibilityLabel(action)
    }
}

struct PortfolioPrivateField: View {
    let title: String
    @Binding var text: String
    @AppStorage(PortfolioPrivacy.preference) private var hidden = false

    init(_ title: String, text: Binding<String>) {
        self.title = title
        _text = text
    }

    var body: some View {
        if hidden {
            SecureField(title, text: $text)
        } else {
            TextField(title, text: $text)
        }
    }
}
