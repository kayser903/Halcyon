import SwiftUI
import AppKit

struct AboutView: View {
    static let developerName = "Md Kayser Ahmed Hridoy"
    static let developerEmail = "kayserahmed903@gmail.com"
    static let linkedInURL = URL(string: "https://www.linkedin.com/in/kayser903/")!

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header
            DeveloperCard()
            principles
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionTitle(title: "Privacy policy")
                    Text("Halcyon does not collect, store remotely or transmit any personal data, file names, directory listings or metadata. Settings, scan summaries and your optional profile are stored locally in your user Library. If you choose to sign in, Halcyon contacts only Apple or Google to confirm who you are. If you use the optional malware scanner, ClamAV’s own updater downloads signature databases over HTTPS; no file data is uploaded.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    SectionTitle(title: "Acknowledgements & licences")
                    Text("Halcyon is released under the MIT License.").font(.callout)
                    Text("Optional integration: ClamAV® (GPL-2.0), an open-source antivirus engine by Cisco Talos. ClamAV is not bundled; Halcyon runs your own installation as a separate program.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text("SF Symbols are provided by Apple and used in accordance with the Apple SDK licence.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Text("© 2026 \(Self.developerName). All rights reserved.")
                .font(.caption).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, Theme.Spacing.s)
        }
        .pageContainer()
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.l) {
            Image("HalcyonLogo")
                .resizable()
                .frame(width: 88, height: 88)
                .shadow(color: Theme.accent.opacity(0.2), radius: 12, y: 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Halcyon").font(.system(size: 32, weight: .semibold))
                Text("A calm, careful Mac cleaner.").font(.title3).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Pill(text: version, tint: Theme.slate)
                    Pill(text: "Free forever", tint: Theme.leaf)
                    Pill(text: "Private by design", tint: Theme.accent)
                }
            }
        }
    }

    private var principles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Spacing.m), GridItem(.flexible(), spacing: Theme.Spacing.m)], spacing: Theme.Spacing.m) {
            principle("gift", Theme.leaf, "Free forever", "No subscriptions, advertisements, paid tiers or artificial limits.")
            principle("hand.raised", Theme.accent, "Private", "No analytics or tracking. Scans run entirely on your Mac; accounts are optional.")
            principle("checkmark.shield", Theme.teal, "Careful", "Nothing is removed without your review and confirmation, and everything goes to the Trash.")
            principle("info.circle", Theme.amber, "Honest", "Halcyon is not a replacement for dedicated endpoint security software.")
        }
    }

    private func principle(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        Card(padding: Theme.Spacing.m + 4) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                IconBadge(symbol: symbol, tint: tint, size: 28)
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        }
    }
}

/// "Meet the developer" card with photo, credentials and contact links.
private struct DeveloperCard: View {
    @State private var copied = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                // Soft banner
                ZStack(alignment: .topTrailing) {
                    Theme.softWash.opacity(scheme == .dark ? 0.35 : 0.6)
                    HeroGlow().opacity(0.6)
                    Text("MEET THE DEVELOPER")
                        .font(.caption.weight(.semibold)).tracking(1.4)
                        .foregroundStyle(.secondary)
                        .padding(Theme.Spacing.l)
                }
                .frame(height: 86)
                .clipped()

                HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                    Image("DeveloperPhoto")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 136, height: 136)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        .offset(y: -62)
                        .padding(.bottom, -62)
                        .accessibilityLabel("Photo of \(AboutView.developerName)")

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Designed & developed by").font(.subheadline).foregroundStyle(.secondary)
                        Text(AboutView.developerName).font(.system(size: 26, weight: .semibold))
                        VStack(alignment: .leading, spacing: 3) {
                            Label("MSc Applied Computer Science · Vrije Universiteit Brussel", systemImage: "graduationcap")
                            Label("B.Tech Electronics & Communication Engineering · NIT Silchar", systemImage: "building.columns")
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .labelStyle(DetailLabelStyle())

                        Text("Halcyon is an independent project, built with care for safety, privacy and thoughtful design.")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)

                        HStack(spacing: Theme.Spacing.s) {
                            Link(destination: AboutView.linkedInURL) {
                                Label("Connect on LinkedIn", systemImage: "person.crop.square.filled.and.at.rectangle")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .help(AboutView.linkedInURL.absoluteString)

                            Link(destination: URL(string: "mailto:\(AboutView.developerEmail)")!) {
                                Label(AboutView.developerEmail, systemImage: "envelope")
                            }
                            .buttonStyle(SecondaryButtonStyle())

                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(AboutView.developerEmail, forType: .string)
                                copied = true
                                Task {
                                    try? await Task.sleep(for: .seconds(1.6))
                                    copied = false
                                }
                            } label: {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(width: 16)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .help("Copy email address")
                            .accessibilityLabel(copied ? "Email address copied" : "Copy email address")
                        }
                        .padding(.top, Theme.Spacing.s)

                        Text("Questions, ideas or bug reports are always welcome.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.top, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.xl)
            }
        }
    }
}

private struct DetailLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(Theme.accent).frame(width: 18)
            configuration.title
        }
    }
}
