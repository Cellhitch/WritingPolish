import AppKit
import SwiftUI

struct SuggestionsPanelView: View {
    @ObservedObject var model: SuggestionPanelModel

    let onUse: (String) -> Void
    let onCopy: (String) -> Void
    let onRetry: () -> Void
    let onOpenSettings: () -> Void
    let onSwitchAPI: () -> Void
    let onCustom: (String, String) -> Void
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
                    Text(model.loadingMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
            } else if let errorMessage = model.errorMessage {
                errorView(errorMessage)
                    .padding(12)
            } else if model.quickActionMode, let result = model.quickActionResult {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(model.quickActionTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(red: 0.04, green: 0.58, blue: 0.64))
                        suggestionRow(index: 0, suggestion: result)
                    }
                    .padding(16)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Suggestions")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(Array(model.suggestions.enumerated()), id: \.offset) { index, _ in
                                Button("Option \(index + 1)") {
                                    model.customMode = false
                                    model.selectedSuggestionIndex = index
                                }
                                .buttonStyle(.bordered)
                                .tint(!model.customMode && model.selectedSuggestionIndex == index ? .teal : .secondary)
                            }
                            Button("Custom") { model.customMode = true }
                                .buttonStyle(.bordered)
                                .tint(model.customMode ? .teal : .secondary)
                        }
                        if model.customMode {
                            customEditor
                        } else if let index = model.selectedSuggestionIndex, model.suggestions.indices.contains(index) {
                            suggestionRow(index: index, suggestion: model.suggestions[index])
                        }
                    }
                    .padding(16)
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

    private var customEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Text to use").font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $model.customInput).frame(height: 75).overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
                .onChange(of: model.customInput) { _ in model.customResults = [] }
                .disabled(model.customLoading)
            Text("Your instruction").font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("Uses your default Custom prompt from Settings.").font(.caption).foregroundStyle(.secondary)
                Button("Settings", action: onOpenSettings).buttonStyle(.link).font(.caption)
            }
            TextField("e.g. Make this more polite", text: $model.customPrompt)
                .textFieldStyle(.roundedBorder)
                .onChange(of: model.customPrompt) { _ in model.customResults = [] }
                .disabled(model.customLoading)
            HStack {
                if model.customLoading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Generate") { onCustom(model.customInput, model.customPrompt) }
                    .disabled(model.customLoading || model.customInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.customInput.count > 4000 || model.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if model.customInput.count > 4000 { Text("Use 4,000 characters or fewer.").font(.caption).foregroundStyle(.red) }
            if let error = model.customError { Text(error).foregroundStyle(.red).font(.caption) }
            ForEach(Array(model.customResults.enumerated()), id: \.offset) { index, result in
                Divider()
                Text("Result \(index + 1)").font(.caption).foregroundStyle(.secondary)
                Text(result).textSelection(.enabled)
                HStack {
                    Spacer()
                    Button("Copy") { onCopy(result) }
                    Button("Replace") { onUse(result) }
                        .disabled(model.originalText.isEmpty || model.customInput != model.originalText)
                }
            }
            if model.customInput != model.originalText {
                Text("Edited text can be copied; replacement is available for the original selection.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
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
            .disabled(model.isLoading || model.customMode)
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
        return VStack(alignment: .leading, spacing: 0) {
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
                Spacer(minLength: 0)

                ActionButton(title: "Copy", systemImageName: "doc.on.doc", isPrimary: false) {
                    onCopy(suggestion)
                }
                ActionButton(title: "Replace", systemImageName: "checkmark", isPrimary: true) {
                    onUse(suggestion)
                }
            }
            Text("Check the original text before replacing.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 10)
        }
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
