import SwiftUI

@MainActor
func summaryCard(title: String, value: String, valueColor: Color, subtitle: String, highlighted: Bool = false, action: (() -> Void)? = nil) -> some View {
    let card = VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
            if action != nil {
                Image(systemName: "pencil").font(.caption2).foregroundStyle(.secondary)
            }
        }
        Text(value)
            .font(.system(size: 18, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(valueColor)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        Text(subtitle)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }
    .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
    .padding(10)
    .background(
        highlighted ? Color.accentColor.opacity(0.11) : Color.secondary.opacity(0.08),
        in: RoundedRectangle(cornerRadius: 10)
    )
    if let action {
        return AnyView(Button(action: action) { card }.buttonStyle(.plain))
    }
    return AnyView(card)
}
