import AppKit
import SwiftUI

struct SuggestionsPanelView: View {
    @ObservedObject var model: SuggestionPanelModel

    let onUse: (String) -> Void
    let onCopy: (String) -> Void
    let onRetry: () -> Void
    let onOpenSettings: () -> Void
    let onSwitchAPI: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 10)

            Divider()
                .opacity(0.45)

            if model.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Improving selected text...")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
            } else if let errorMessage = model.errorMessage {
                errorView(errorMessage)
                    .padding(12)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(model.suggestions.enumerated()), id: \.offset) { index, suggestion in
                            suggestionRow(index: index, suggestion: suggestion)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(
            width: model.panelSize.width,
            height: model.panelSize.height,
            alignment: .topLeading
        )
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.07))
        )
    }

    private var header: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(0.80))
                    .shadow(color: .black.opacity(0.07), radius: 5, x: 0, y: 2)

                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.09, green: 0.78, blue: 0.82).opacity(0.18),
                                Color(red: 0.45, green: 0.88, blue: 0.46).opacity(0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color(red: 0.08, green: 0.78, blue: 0.82),
                                Color(red: 0.36, green: 0.82, blue: 0.46)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("WritingPolish")
                    .font(.system(size: 13, weight: .semibold))
                Text(model.appName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onSwitchAPI) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(model.apiName)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Color(red: 0.04, green: 0.58, blue: 0.64))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .disabled(model.isLoading)
            .help("Switch API and retry")
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Close")
        }
    }

    private func suggestionRow(index: Int, suggestion: String) -> some View {
        let isSelected = model.selectedSuggestionIndex == index

        return VStack(alignment: .leading, spacing: 0) {
            Text("Option \(index + 1)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.06, green: 0.72, blue: 0.76),
                                    Color(red: 0.34, green: 0.80, blue: 0.46)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .padding(.bottom, 10)

            Text(suggestion)
                .font(.system(size: 14, weight: .regular))
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)

            Divider()
                .opacity(0.42)
                .padding(.horizontal, -12)
                .padding(.bottom, 8)

            HStack(alignment: .center, spacing: 8) {
                Label("More natural  •  Clearer  •  Concise", systemImage: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)

                Spacer(minLength: 0)

                ActionButton(title: "Replace", systemImageName: "checkmark", isPrimary: true) {
                    NSLog("WritingPolish: Replace AppKit button fired (suggestion len=%d)", suggestion.count)
                    onUse(suggestion)
                }
                .disabled(!isSelected)

                ActionButton(title: "Copy", systemImageName: "doc.on.doc", isPrimary: false) {
                    onCopy(suggestion)
                }
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.62))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isSelected ? Color(red: 0.04, green: 0.70, blue: 0.75).opacity(0.75) : Color.primary.opacity(0.065))
        )
        .shadow(color: .black.opacity(0.035), radius: 5, x: 0, y: 2)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture {
            model.selectedSuggestionIndex = index
        }
        .help(isSelected ? "Ready to replace selected text" : "Select this suggestion before replacing")
    }

    private func errorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    onRetry()
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    onOpenSettings()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ActionButton: View {
    let title: String
    let systemImageName: String
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImageName)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 12)

                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isPrimary ? Color.white : Color(red: 0.04, green: 0.58, blue: 0.64))
            .frame(width: isPrimary ? 96 : 74, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isPrimary
                            ? Color(red: 0.04, green: 0.70, blue: 0.75)
                            : Color.primary.opacity(0.075)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isPrimary ? Color.clear : Color.primary.opacity(0.035), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(title)
    }
}
