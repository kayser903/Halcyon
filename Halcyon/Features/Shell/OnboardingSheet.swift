import SwiftUI
import AppKit

/// First-launch introduction explaining Halcyon's safety promises.
struct OnboardingSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(AppState.self) private var app

    private let promises: [(String, String, String)] = [
        ("eye", "Scanning only reads", "Looking at your Mac never changes a single file."),
        ("hand.tap", "You choose every item", "Nothing is cleaned unless you select it and confirm."),
        ("trash", "Everything goes to the Trash", "Halcyon never deletes permanently. Use “Put Back” in the Trash to undo."),
        ("lock.shield", "Protected by design", "System files, keychains, photo libraries, backups and repositories are never touched."),
        ("network.slash", "Private and free", "No ads, no analytics, accounts optional. Your file names never leave your Mac."),
    ]

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            Image("HalcyonLogo")
                .resizable()
                .frame(width: 84, height: 84)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Welcome to Halcyon").font(.system(size: 28, weight: .semibold))
                Text("A calm, careful way to keep your Mac tidy.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(promises, id: \.0) { promise in
                    HStack(alignment: .top, spacing: Theme.Spacing.m) {
                        IconBadge(symbol: promise.0, tint: Theme.teal, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(promise.1).font(.headline)
                            Text(promise.2).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .frame(maxWidth: 440)
            HStack {
                Button("Review Permissions") {
                    settings.hasCompletedOnboarding = true
                    app.navigation = .permissions
                }
                .buttonStyle(SecondaryButtonStyle())
                Button("Get Started") { settings.hasCompletedOnboarding = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(36)
        .frame(width: 560)
    }
}
