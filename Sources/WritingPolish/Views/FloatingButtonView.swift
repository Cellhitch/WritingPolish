import SwiftUI

struct FloatingButtonView: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(Color.accentColor)
                        .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
                )
        }
        .buttonStyle(.plain)
        .help("Improve selected writing")
        .frame(width: 40, height: 40)
    }
}
