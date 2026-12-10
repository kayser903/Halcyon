import SwiftUI
import HalcyonCore

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(AppState.self) private var app
    @State private var loginItem = false
    @State private var loginError: String?
    @State private var tab = "general"

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            Text("Settings").font(.system(size: 26, weight: .bold, design: .rounded))
            Picker("Section", selection: $tab) {
                Text("General").tag("general")
                Text("Scanning").tag("scanning")
                Text("Security").tag("security")
                Text("Cleanup").tag("cleanup")
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case "scanning": scanning
            case "security": security
            case "cleanup": cleanup
            default: general
            }
        }
        .onAppear { loginItem = LoginItem.isEnabled }
    }

    // MARK: General

    private var general: some View {
        Form {
            Section("Appearance") {
                Picker("Mode", selection: $settings.appearance) {
                    ForEach(AppearancePreference.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Colour theme") {
                    PalettePicker(selection: $settings.themePalette)
                }
                LabeledContent("Launch animation") {
                    HStack(spacing: Theme.Spacing.s) {
                        Toggle("Play when Halcyon opens", isOn: $settings.showLaunchAnimation)
                        Button("Watch now") { app.showSplash = true }
                    }
                }
            }
            Section("Startup") {
                Toggle("Open Halcyon at login", isOn: Binding(get: { loginItem }, set: { value in
                    do {
                        try LoginItem.set(value)
                        loginItem = LoginItem.isEnabled
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                    }
                }))
                Text("Uses the macOS Login Items API. Halcyon installs no background agents. Status: \(LoginItem.statusDescription)")
                    .font(.caption).foregroundStyle(.secondary)
                if let loginError { Text(loginError).font(.caption).foregroundStyle(Theme.coral) }
            }
            Section("Welcome") {
                Button("Show Welcome Screen Again") { settings.hasCompletedOnboarding = false }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Scanning

    private var scanning: some View {
        Form {
            Section("Large files") {
                Stepper(value: $settings.largeFileThresholdMB, in: 10...100_000, step: 50) {
                    Text("Minimum size: \(settings.largeFileThresholdMB) MB")
                }
                Toggle("Include hidden files and folders", isOn: $settings.includeHiddenFiles)
            }
            Section("Duplicates") {
                Stepper(value: $settings.duplicateMinimumKB, in: 1...1_048_576, step: 256) {
                    Text("Ignore files smaller than \(Format.bytes(Int64(settings.duplicateMinimumKB) * 1024))")
                }
                Toggle("Confirm matches byte by byte", isOn: $settings.duplicateByteComparison)
            }
            Section {
                ForEach(settings.excludedPaths, id: \.self) { path in
                    HStack {
                        Text(Format.path(path)).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove") { settings.excludedPaths.removeAll { $0 == path } }.buttonStyle(.link)
                    }
                }
                Button("Add Excluded Location…") {
                    if let chosen = Workspace.chooseFolders(message: "Choose locations Halcyon should never scan or clean.") {
                        settings.excludedPaths = Array(Set(settings.excludedPaths + chosen)).sorted()
                    }
                }
            } header: {
                Text("Excluded locations")
            } footer: {
                Text("Excluded locations are skipped by every scan and can never be cleaned.").font(.caption)
            }
            Section("History") {
                Picker("Keep scan history for", selection: $settings.historyRetentionDays) {
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                    Text("Forever").tag(0)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Security

    private var security: some View {
        Form {
            Section("Malware scanner") {
                LabeledContent("Status") {
                    switch app.malware.engineState {
                    case .ready(let info): Text("ClamAV \(info.engineVersion), signatures \(info.signatureVersion ?? "unknown")")
                    case .unavailable: Text("ClamAV not found").foregroundStyle(Theme.amber)
                    case .failed(let message): Text(message).foregroundStyle(Theme.coral)
                    case .checking: Text("Checking…")
                    }
                }
                TextField("Custom clamscan path", text: $settings.clamscanPath, prompt: Text("Detected automatically"))
                Button("Check Again") { Task { await app.malware.refreshEngine() } }
            }
            Section("Setting up ClamAV") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Install ClamAV in Terminal: brew install clamav")
                    Text("2. Press Update Signatures in the Malware Scanner. Halcyon keeps its own signature folder and settings, so nothing else needs configuring.")
                    Text("Signatures are stored in \(Format.path(app.locations.signatureDirectory)).")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("ClamAV is GPL-licensed software that Halcyon runs as a separate program; it is not bundled or modified.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            Section("Quarantine") {
                LabeledContent("Location") {
                    Text(Format.path(app.locations.quarantineDirectory)).lineLimit(1).truncationMode(.middle)
                }
                Button("Show Quarantine Folder") {
                    try? FileManager.default.createDirectory(atPath: app.locations.quarantineDirectory, withIntermediateDirectories: true)
                    Workspace.open(app.locations.quarantineDirectory)
                }
            }
            Section("Permissions") {
                Button("Review Permissions") { app.navigation = .permissions }
                Button("Open Privacy & Security") { Workspace.openSettings(.privacySecurity) }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Cleanup

    private var cleanup: some View {
        Form {
            Section("Behaviour") {
                LabeledContent("Removed items go to") { Text("The Trash (restorable with Put Back)") }
                Toggle("Show a confirmation before every cleanup", isOn: .constant(true))
                    .disabled(true)
                Text("Confirmation can’t be turned off. Halcyon never cleans, moves or deletes anything without your explicit approval, and never empties the Trash.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Cleanup history") {
                Toggle("Keep a record of cleanups", isOn: $settings.keepCleanupHistory)
                Text("Records contain totals only — never file names or paths.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
