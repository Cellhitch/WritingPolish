import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissionController: AccessibilityPermissionController
    @ObservedObject var inputMonitoringController: InputMonitoringPermissionController

    let onSettingsSaved: () -> Void

    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var isTestingConnection = false
    @State private var usageSummary = UsageSummary()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("WritingPolish")
                .font(.system(.title2, design: .rounded).weight(.bold))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Active API", selection: $settings.activeProfileIndex) {
                        ForEach(0..<AppSettings.profileCount, id: \.self) { index in
                            Text(settings.profiles[index].name.isEmpty ? "API \(index + 1)" : settings.profiles[index].name)
                                .tag(index)
                        }
                    }
                    .pickerStyle(.segmented)

                    labeledTextField("Profile name", text: Binding(
                        get: { settings.activeProfile.name },
                        set: { settings.activeProfile.name = $0 }
                    ))
                    labeledTextField("API endpoint", text: $settings.endpoint)
                    labeledTextField("Model", text: $settings.model)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("API key")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField("sk-...", text: $settings.apiKey)
                            .textFieldStyle(.roundedBorder)
                    }

                    promptEditor(
                        title: "Prompt for Option 1",
                        text: $settings.promptOne,
                        reset: settings.resetPromptOne
                    )

                    promptEditor(
                        title: "Prompt for Option 2",
                        text: $settings.promptTwo,
                        reset: settings.resetPromptTwo
                    )

                    promptEditor(
                        title: "Default prompt for Custom",
                        text: $settings.customPrompt,
                        reset: settings.resetCustomPrompt
                    )
                    Text("Custom requests include this default prompt, your instruction, and the input text. Save settings to apply changes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider()

                    labeledTextField("1-click button name", text: $settings.quickActionName)

                    promptEditor(
                        title: "Prompt for 1-click button",
                        text: $settings.quickActionPrompt,
                        reset: settings.resetQuickActionPrompt
                    )
                    Text("Clicking this button on the floating bar runs its prompt immediately on the selected text.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("The app always adds the JSON format instruction needed for two suggestions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle("Selection helper", isOn: $settings.isSelectionHelperEnabled)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Toggle("Log token usage locally", isOn: $settings.isUsageLoggingEnabled)
                    Spacer()
                    if usageSummary.totalCalls > 0 {
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([UsageLogger.logFileURL])
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)

                        Button("Clear") {
                            UsageLogger.clear()
                            usageSummary = UsageSummary()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                    }
                }
                if settings.isUsageLoggingEnabled || usageSummary.totalCalls > 0 {
                    Text("Today: \(usageSummary.todayCalls) calls (\(usageSummary.todayTokens) tokens)  •  Yesterday: \(usageSummary.yesterdayCalls) calls (\(usageSummary.yesterdayTokens) tokens)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Label(
                    permissionController.isTrusted ? "Accessibility granted" : "Accessibility needed",
                    systemImage: permissionController.isTrusted ? "checkmark.circle" : "lock"
                )
                .foregroundStyle(permissionController.isTrusted ? .green : .orange)

                Spacer()

                Button {
                    permissionController.request()
                } label: {
                    Label("Request", systemImage: "hand.raised")
                }

                Button {
                    permissionController.openSystemSettings()
                } label: {
                    Image(systemName: "gear")
                }
                .help("Open Accessibility settings")
            }

            HStack(spacing: 10) {
                Label(
                    inputMonitoringController.isTrusted ? "Input monitoring granted" : "Input monitoring needed",
                    systemImage: inputMonitoringController.isTrusted ? "checkmark.circle" : "lock"
                )
                .foregroundStyle(inputMonitoringController.isTrusted ? .green : .orange)

                Spacer()

                Button {
                    inputMonitoringController.request()
                } label: {
                    Label("Request", systemImage: "hand.raised")
                }

                Button {
                    inputMonitoringController.openSystemSettings()
                } label: {
                    Image(systemName: "gear")
                }
                .help("Open Input Monitoring settings")
            }

            HStack {
                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusIsError ? .red : .secondary)
                }

                Spacer()

                Button {
                    testConnection()
                } label: {
                    if isTestingConnection {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Test Connection", systemImage: "network")
                    }
                }
                .disabled(isTestingConnection)

                Button {
                    save()
                } label: {
                    Label("Save", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560, height: 580)
        .tint(Theme.accent)
        .onAppear {
            permissionController.refresh()
            inputMonitoringController.refresh()
            usageSummary = UsageLogger.summary()
        }
    }

    private func promptEditor(
        title: String,
        text: Binding<String>,
        reset: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    reset()
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }

            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: 92)
                .padding(6)
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func labeledTextField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func save() {
        do {
            try settings.save()
            permissionController.refresh()
            onSettingsSaved()
            statusIsError = false
            statusMessage = "Saved."
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func testConnection() {
        isTestingConnection = true
        statusIsError = false
        statusMessage = "Testing connection..."

        Task {
            do {
                try settings.validate()
                try await LLMClient(settings: settings).testConnection()
                await MainActor.run {
                    statusIsError = false
                    statusMessage = "Connected."
                    isTestingConnection = false
                }
            } catch {
                await MainActor.run {
                    statusIsError = true
                    statusMessage = error.localizedDescription
                    isTestingConnection = false
                }
            }
        }
    }
}
