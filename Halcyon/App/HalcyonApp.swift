import SwiftUI
import HalcyonCore

@main
struct HalcyonApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app: AppState
    @StateObject private var settings: AppSettings

    init() {
        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        _app = State(wrappedValue: AppState(settings: settings))
    }

    var body: some Scene {
        WindowGroup("Halcyon", id: "main") {
            RootView()
                .environment(app)
                .environmentObject(settings)
                .frame(minWidth: 920, minHeight: 620)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Scan") {
                Button("Smart Scan") {
                    app.navigation = .smartScan
                    app.smartScan.run()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(app.smartScan.isRunning)
                Divider()
                Button("Dashboard") { app.navigation = .dashboard }.keyboardShortcut("1", modifiers: .command)
                Button("System Junk") { app.navigation = .systemJunk }.keyboardShortcut("2", modifiers: .command)
                Button("Large Files") { app.navigation = .largeFiles }.keyboardShortcut("3", modifiers: .command)
                Button("Malware Scanner") { app.navigation = .malware }.keyboardShortcut("4", modifiers: .command)
                Button("Disk Analyzer") { app.navigation = .disk }.keyboardShortcut("5", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .padding(24)
                .frame(width: 640, height: 560)
                .environment(app)
                .environmentObject(settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
