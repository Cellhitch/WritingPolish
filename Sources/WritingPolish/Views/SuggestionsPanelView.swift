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

            Divider().overlay(Theme.lineSoft)

            if model.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(model.loadingMessage)
                        .font(.callout)
                        .foregroundStyle(Theme.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(12)
            } else if let errorMessage = model.errorMessage {
                errorView(errorMessage)
                    .padding(16)
            } else if model.quickActionMode, let result = model.quickActionResult {
                resultLayout(suggestion: result) {
                    Text(model.quickActionTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.amberText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.amberFill))
                }
            } else if model.customMode {
                VStack(alignment: .leading, spacing: 0) {
                    optionPicker
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                    ScrollView {
                        customEditor
                            .padding(16)
                    }
                }
            } else if let index = model.selectedSuggestionIndex, model.suggestions.indices.contains(index) {
                resultLayout(suggestion: model.suggestions[index]) {
                    optionPicker
                }
            }
        }
        .frame(
            width: model.panelSize.width,
            height: model.panelSize.height,
            alignment: .topLeading
        )
        .tint(Theme.ink)
        .background(Theme.paper)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: Theme.menuBarImage())
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 14)
                .foregroundStyle(Theme.ink)

            Text("WritingPolish")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.ink)

            Text(model.appName)
                .font(.system(size: 12))
                .foregroundStyle(Theme.inkMuted)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button(action: onSwitchAPI) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                    Text(model.apiName)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.amberText)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.amberFill))
            }
            .buttonStyle(.plain)
            .disabled(model.isLoading || model.customMode)
            .help("Switch API and retry")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Close")
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    // MARK: Option picker

    private var optionPicker: some View {
        HStack(spacing: 2) {
            ForEach(Array(model.suggestions.enumerated()), id: \.offset) { index, _ in
                SegmentButton(
                    title: "Option \(index + 1)",
                    isSelected: !model.customMode && model.selectedSuggestionIndex == index
                ) {
                    model.customMode = false
                    model.selectedSuggestionIndex = index
                }
            }
            SegmentButton(title: "Custom", isSelected: model.customMode) {
                model.customMode = true
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.paperSunken))
    }

    // MARK: Redline result

    private func resultLayout<Top: View>(
        suggestion: String,
        @ViewBuilder top: () -> Top
    ) -> some View {
        let original = model.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let proposed = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = TextDiff.pieces(from: original, to: proposed)

        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    top()
                        .padding(.bottom, 14)

                    if !original.isEmpty {
                        sectionLabel("Original")
                        Text(original)
                            .font(Font(Theme.serifFont(size: 14)))
                            .foregroundStyle(Theme.inkMuted)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                            .padding(.bottom, 14)

                        Rectangle()
                            .fill(Theme.lineSoft)
                            .frame(height: 1)
                            .padding(.bottom, 14)
                    }

                    sectionLabel("Suggested")
                    Text(redlineText(pieces))
                        .font(Font(Theme.serifFont(size: 16.5)))
                        .foregroundStyle(Theme.ink)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
            }

            Divider().overlay(Theme.lineSoft)

            HStack(spacing: 8) {
                Text(changeSummary(TextDiff.changeCount(pieces)))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.inkFaint)
                Spacer(minLength: 0)
                PanelButton(title: "Copy", systemImage: "doc.on.doc", isPrimary: false) {
                    onCopy(suggestion)
                }
                PanelButton(title: "Accept & replace", systemImage: "arrow.left.arrow.right", isPrimary: true) {
                    onUse(suggestion)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(Theme.inkFaint)
    }

    private func changeSummary(_ count: Int) -> String {
        switch count {
        case 0: return "No changes"
        case 1: return "1 change"
        default: return "\(count) changes"
        }
    }

    private func redlineText(_ pieces: [TextDiff.Piece]) -> AttributedString {
        var result = AttributedString()
        for piece in pieces {
            switch piece {
            case .same(let text):
                result += AttributedString(text)
            case .change(let removed, let inserted):
                if !removed.isEmpty {
                    var run = AttributedString(removed)
                    run.foregroundColor = Theme.removedText
                    run.backgroundColor = Theme.removedFill
                    run.strikethroughStyle = .single
                    result += run
                }
                if !removed.isEmpty, !inserted.isEmpty {
                    result += AttributedString("\u{200A}")
                }
                if !inserted.isEmpty {
                    var run = AttributedString(inserted)
                    run.foregroundColor = Theme.addedText
                    run.backgroundColor = Theme.addedFill
                    result += run
                }
            }
        }
        return result
    }

    // MARK: Custom

    private var customEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Text to use")
            TextEditor(text: $model.customInput)
                .font(Font(Theme.serifFont(size: 14)))
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 75)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.paperSunken))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.line, lineWidth: 1))
                .onChange(of: model.customInput) { _ in model.customResults = [] }
                .disabled(model.customLoading)

            sectionLabel("Your instruction")
                .padding(.top, 4)
            HStack {
                Text("Uses your default Custom prompt from Settings.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
                Button("Settings", action: onOpenSettings)
                    .buttonStyle(.link)
                    .font(.caption)
            }
            TextField("e.g. Make this more polite", text: $model.customPrompt)
                .textFieldStyle(.roundedBorder)
                .onChange(of: model.customPrompt) { _ in model.customResults = [] }
                .disabled(model.customLoading)

            HStack {
                if model.customLoading { ProgressView().controlSize(.small) }
                Spacer()
                PanelButton(title: "Generate", systemImage: "sparkles", isPrimary: true) {
                    onCustom(model.customInput, model.customPrompt)
                }
                .disabled(
                    model.customLoading
                        || model.customInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || model.customInput.count > 4000
                        || model.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if model.customInput.count > 4000 {
                Text("Use 4,000 characters or fewer.").font(.caption).foregroundStyle(Theme.removedText)
            }
            if let error = model.customError {
                Text(error).foregroundStyle(Theme.removedText).font(.caption)
            }

            ForEach(Array(model.customResults.enumerated()), id: \.offset) { index, result in
                Divider().overlay(Theme.lineSoft)
                sectionLabel("Result \(index + 1)")
                Text(result)
                    .font(Font(Theme.serifFont(size: 15)))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Spacer()
                    PanelButton(title: "Copy", systemImage: "doc.on.doc", isPrimary: false) { onCopy(result) }
                    PanelButton(title: "Replace", systemImage: "arrow.left.arrow.right", isPrimary: true) { onUse(result) }
                        .disabled(model.originalText.isEmpty || model.customInput != model.originalText)
                }
            }

            if model.customInput != model.originalText {
                Text("Edited text can be copied; replacement is available for the original selection.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
            }
        }
    }

    // MARK: Error

    private func errorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(Theme.removedText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                PanelButton(title: "Retry", systemImage: "arrow.clockwise", isPrimary: true, action: onRetry)
                PanelButton(title: "Settings", systemImage: "gearshape", isPrimary: false, action: onOpenSettings)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct PanelButton: View {
    let title: String
    let systemImage: String
    let isPrimary: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isPrimary ? Theme.paper : Theme.ink)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isPrimary ? Theme.ink : Theme.paper)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isPrimary ? Color.clear : Theme.line, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .help(title)
    }
}

private struct SegmentButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isSelected ? Theme.ink : Theme.inkMuted)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Theme.paper : Color.clear)
                        .shadow(color: isSelected ? Theme.shadow.opacity(0.7) : .clear, radius: 1, x: 0, y: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
