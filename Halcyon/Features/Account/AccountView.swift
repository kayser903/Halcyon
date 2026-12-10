import SwiftUI
import AuthenticationServices

/// Round profile picture: the user's photo, or initials on the palette gradient.
struct AvatarView: View {
    let account: AccountStore
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let image = account.avatar {
                Image(nsImage: image).resizable().scaledToFill()
            } else if let profile = account.profile {
                ZStack {
                    Circle().fill(Theme.accentGradient)
                    Text(profile.initials)
                        .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            } else {
                ZStack {
                    Circle().fill(Theme.subtleFill)
                    Image(systemName: "person.fill").font(.system(size: size * 0.45)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: size > 40 ? 3 : 1))
        .accessibilityLabel(account.profile.map { "Profile picture of \($0.displayName)" } ?? "Not signed in")
    }
}

struct AccountView: View {
    @Environment(AppState.self) private var app
    @EnvironmentObject private var settings: AppSettings

    private var account: AccountStore { app.account }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            PageHeader(title: "Your Account",
                       subtitle: "Optional. Sign in to personalise Halcyon — every feature works without an account.",
                       symbol: "person.crop.circle", tint: Theme.pink)
            if let message = account.message {
                InfoBanner(kind: message.kind, text: message.text, actionTitle: "Dismiss") { account.message = nil }
            }
            if account.isSignedIn {
                ProfileEditor(account: account)
                appearanceCard
            } else {
                SignInCard(account: account)
            }
            privacyCard
        }
        .pageContainer()
        .onAppear { account.verifyAppleCredential() }
    }

    private var appearanceCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: "Look & feel")
                PalettePicker(selection: $settings.themePalette)
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppearancePreference.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            }
        }
    }

    private var privacyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                SectionTitle(title: "Your privacy")
                Label("Your profile is stored only on this Mac. Halcyon has no server and no analytics.", systemImage: "lock.fill")
                Label("Signing in contacts only Apple or Google, to confirm who you are. Google access is revoked right after your name, email and photo are read.", systemImage: "network")
                Label("Your account is never linked to scans, file names or cleanup history.", systemImage: "eye.slash")
                Label("Signing out deletes your profile and photo from this Mac.", systemImage: "trash")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .labelStyle(BulletLabelStyle(tint: Theme.accent))
        }
    }
}

/// Signed-out state: Apple, Google and email options.
private struct SignInCard: View {
    let account: AccountStore
    @Environment(\.colorScheme) private var scheme
    @State private var showEmailForm = false
    @State private var name = ""
    @State private var email = ""

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ZStack {
                    Theme.softWash
                    HeroGlow()
                    VStack(spacing: Theme.Spacing.s) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 46, weight: .light))
                            .foregroundStyle(Theme.accent)
                        Text("Make Halcyon yours").font(.system(size: 26, weight: .semibold))
                        Text("Add your name and photo, get a personal greeting and keep your colour theme.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(Theme.Spacing.xl)
                }
                .frame(height: 210)
                .clipped()

                VStack(spacing: Theme.Spacing.m) {
                    appleButton
                    googleButton
                    if showEmailForm {
                        emailForm
                    } else {
                        Button {
                            withAnimation(.spring(duration: 0.3)) { showEmailForm = true }
                        } label: {
                            Label("Continue with Email", systemImage: "envelope.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ProviderButtonStyle(kind: .email))
                    }
                }
                .frame(maxWidth: 340)
                .padding(Theme.Spacing.xl)
            }
        }
    }

    @ViewBuilder private var appleButton: some View {
        if AccountStore.isAppleSignInAvailable {
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                account.handleAppleSignIn(result)
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            .frame(height: 40)
        } else {
            VStack(spacing: 4) {
                Label("Sign in with Apple", systemImage: "apple.logo").frame(maxWidth: .infinity)
                    .modifier(ProviderLabel(kind: .apple))
                    .opacity(0.45)
                Text("Available once Halcyon is signed with an Apple Developer account.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var googleButton: some View {
        Button {
            Task { await account.signInWithGoogle() }
        } label: {
            HStack {
                if account.isWorking { ProgressView().controlSize(.small) }
                Label("Continue with Google", systemImage: "g.circle.fill")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ProviderButtonStyle(kind: .google))
        .disabled(!AccountStore.isGoogleSignInAvailable || account.isWorking)
        if !AccountStore.isGoogleSignInAvailable {
            Text("Google sign-in needs a Google client ID — see Documentation/Accounts.md.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var emailForm: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            TextField("Your name", text: $name).textFieldStyle(.roundedBorder)
            TextField("Email address", text: $email).textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            Text("Halcyon has no server, so it can’t send a confirmation email. Your address is saved on this Mac and shown as unverified.")
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { withAnimation { showEmailForm = false } }.buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("Create Profile", action: submit)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || email.isEmpty)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func submit() {
        if account.continueWithEmail(name: name, email: email) {
            name = ""
            email = ""
        }
    }
}

/// Signed-in state: photo, name, bio and greeting.
private struct ProfileEditor: View {
    let account: AccountStore
    @State private var confirmSignOut = false

    var body: some View {
        if let profile = account.profile {
            Card(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomLeading) {
                        Theme.softWash.frame(height: 120)
                        HeroGlow().frame(height: 120)
                    }
                    .clipped()
                    HStack(alignment: .bottom, spacing: Theme.Spacing.l) {
                        AvatarView(account: account, size: 104)
                            .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.displayName).font(.system(size: 26, weight: .semibold))
                            HStack(spacing: 6) {
                                Label(profile.provider.title, systemImage: profile.provider.symbol)
                                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                                if let email = profile.email {
                                    Text("·").foregroundStyle(.tertiary)
                                    Text(email).font(.caption).textSelection(.enabled)
                                    Pill(text: profile.emailVerified ? "Verified" : "Not verified",
                                         tint: profile.emailVerified ? Theme.leaf : Theme.amber)
                                }
                            }
                            Text("Member since \(profile.createdAt.formatted(date: .long, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 6)
                        Spacer()
                    }
                    .padding(.horizontal, Theme.Spacing.xl)
                    .offset(y: -40)
                    .padding(.bottom, -28)

                    HStack(spacing: Theme.Spacing.s) {
                        Button("Change Photo…") { account.chooseAvatar() }.buttonStyle(SecondaryButtonStyle())
                        if account.avatar != nil {
                            Button("Remove Photo") { account.removeAvatar() }.buttonStyle(.link)
                        }
                        Spacer()
                        Button("Sign Out…") { confirmSignOut = true }.buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.bottom, Theme.Spacing.l)
                }
            }
            .confirmationDialog("Sign out of Halcyon?", isPresented: $confirmSignOut) {
                Button("Sign Out and Remove Profile", role: .destructive) { account.signOut() }
            } message: {
                Text("Your name, photo and profile settings will be removed from this Mac. Your files and scan history are not affected.")
            }

            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    SectionTitle(title: "Profile")
                    LabeledContent("Display name") {
                        TextField("Display name", text: Binding(
                            get: { account.profile?.displayName ?? "" },
                            set: { value in account.update { $0.displayName = value } }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    }
                    LabeledContent("About you") {
                        TextField("A short note, e.g. “Keeping my MacBook tidy”", text: Binding(
                            get: { account.profile?.bio ?? "" },
                            set: { value in account.update { $0.bio = String(value.prefix(160)) } }
                        ), axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    }
                    Toggle("Greet me by name on the Dashboard", isOn: Binding(
                        get: { account.profile?.showGreeting ?? true },
                        set: { value in account.update { $0.showGreeting = value } }
                    ))
                    .toggleStyle(.switch)
                }
            }
        }
    }
}

// MARK: Provider buttons

private enum ProviderKind { case apple, google, email }

private struct ProviderLabel: ViewModifier {
    let kind: ProviderKind
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.vertical, 10)
            .background(background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(kind == .google ? 0.18 : 0)))
    }

    private var foreground: Color {
        switch kind {
        case .apple: scheme == .dark ? .black : .white
        case .google: .primary
        case .email: .white
        }
    }

    private var background: AnyShapeStyle {
        switch kind {
        case .apple: AnyShapeStyle(scheme == .dark ? Color.white : Color.black)
        case .google: AnyShapeStyle(scheme == .dark ? Color(hex: 0x1F2230) : Color.white)
        case .email: AnyShapeStyle(Theme.accentGradient)
        }
    }
}

private struct ProviderButtonStyle: ButtonStyle {
    let kind: ProviderKind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ProviderLabel(kind: kind))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Rectangle())
    }
}
