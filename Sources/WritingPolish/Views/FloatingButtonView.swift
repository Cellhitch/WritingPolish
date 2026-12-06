import AppKit
import SwiftUI

enum FloatingBarLayout {
    static let windowHeight: CGFloat = 52
    static let barHeight: CGFloat = 38
    static let outerPadding: CGFloat = 8
    static let barPadding: CGFloat = 4
    static let buttonSpacing: CGFloat = 2
    static let buttonHeight: CGFloat = 30
    static let horizontalPadding: CGFloat = 10
    static let iconWidth: CGFloat = 14
    static let iconGap: CGFloat = 6
    static let maxLabelWidth: CGFloat = 120
    static let labelFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)

    static let polishLabel = "Polish"
    static let quickLabel = "Quick"
    static let askLabel = "Ask…"

    static func buttonWidth(label: String) -> CGFloat {
        let textWidth = (label as NSString).size(withAttributes: [.font: labelFont]).width
        return horizontalPadding * 2 + iconWidth + iconGap + min(ceil(textWidth) + 2, maxLabelWidth)
    }

    static func windowWidth(quickActionTitle: String) -> CGFloat {
        let widths = [polishLabel, quickLabel, askLabel, quickActionTitle].map(buttonWidth(label:))
        return widths.reduce(0, +)
            + buttonSpacing * 3
            + barPadding * 2
            + outerPadding * 2
    }
}

final class FloatingButtonModel: ObservableObject {
    @Published var quickActionTitle: String = AppSettings.defaultQuickActionName
}

struct FloatingButtonView: View {
    @ObservedObject var model: FloatingButtonModel

    let onImprove: () -> Void
    let onQuickReplace: () -> Void
    let onCustom: () -> Void
    let onQuickAction: () -> Void

    var body: some View {
        HStack(spacing: FloatingBarLayout.buttonSpacing) {
            barButton(
                title: FloatingBarLayout.polishLabel,
                systemImage: "sparkles",
                isPrimary: true,
                help: "Improve selected writing",
                action: onImprove
            )
            barButton(
                title: FloatingBarLayout.quickLabel,
                systemImage: "bolt.fill",
                isPrimary: false,
                help: "Quick replace with option 2",
                action: onQuickReplace
            )
            barButton(
                title: FloatingBarLayout.askLabel,
                systemImage: "bubble.left.fill",
                isPrimary: false,
                help: "Use a custom instruction",
                action: onCustom
            )
            barButton(
                title: model.quickActionTitle,
                systemImage: "wand.and.stars",
                isPrimary: false,
                help: "\(model.quickActionTitle) (1-click)",
                action: onQuickAction
            )
        }
        .padding(FloatingBarLayout.barPadding)
        .frame(height: FloatingBarLayout.barHeight)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.paper)
                .shadow(color: Theme.shadow, radius: 5, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
        .frame(
            width: FloatingBarLayout.windowWidth(quickActionTitle: model.quickActionTitle),
            height: FloatingBarLayout.windowHeight
        )
        .background(Color.clear)
    }

    private func barButton(
        title: String,
        systemImage: String,
        isPrimary: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        BarButton(
            title: title,
            systemImage: systemImage,
            isPrimary: isPrimary,
            action: action
        )
        .help(help)
    }
}

private struct BarButton: View {
    let title: String
    let systemImage: String
    let isPrimary: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: FloatingBarLayout.iconGap) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: FloatingBarLayout.iconWidth)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(isPrimary ? Theme.paper : Theme.ink.opacity(0.82))
            .frame(
                width: FloatingBarLayout.buttonWidth(label: title),
                height: FloatingBarLayout.buttonHeight
            )
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(fill)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var fill: Color {
        if isPrimary { return Theme.ink }
        return isHovering ? Theme.paperHover : Color.clear
    }
}
