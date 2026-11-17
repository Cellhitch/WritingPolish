import SwiftUI

struct FloatingButtonView: View {
    let onImprove: () -> Void
    let onQuickReplace: () -> Void
    let onCustom: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            sparkButton(
                systemImage: "sparkle",
                help: "Improve selected writing"
            ) {
                onImprove()
            }

            sparkButton(
                systemImage: "bolt.fill",
                help: "Quick replace with option 2"
            ) {
                onQuickReplace()
            }
            sparkButton(systemImage: "text.bubble", help: "Use a custom instruction") {
                onCustom()
            }
        }
        .frame(width: 144, height: 48)
        .background(Color.clear)
    }

    private func sparkButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.08, green: 0.78, blue: 0.84).opacity(0.95),
                                Color(red: 0.33, green: 0.86, blue: 0.55).opacity(0.92)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 30, height: 30)
                    .shadow(color: Color(red: 0.04, green: 0.22, blue: 0.25).opacity(0.22), radius: 7, x: 0, y: 4)

                Image(systemName: systemImage)
                    .font(.system(size: systemImage == "sparkle" ? 17 : 16, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.16), radius: 1.5, x: 0, y: 1)
            }
            .frame(width: 38, height: 38)
            .overlay(
                Circle()
                    .stroke(.white.opacity(0.72), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(help)
        .frame(width: 48, height: 48)
    }
}
