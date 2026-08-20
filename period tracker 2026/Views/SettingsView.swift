import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showPairing = false
    @State private var showRedeem = false

    var body: some View {
        Form {
            Section {
                if model.partnerLink == nil {
                    Button("settings.invitePartner") { showPairing = true }
                    Button("settings.redeemInvite") { showRedeem = true }
                } else {
                    NavigationLink {
                        PartnerVisibilityView()
                    } label: {
                        LabeledContent("settings.partner", value: model.partnerLink?.displayName ?? "")
                    }
                }
            } header: {
                SectionHeader(titleKey: "settings.section.partner", subtitleKey: "settings.section.partnerFooter")
            }

            Section {
                Toggle("settings.biometric", isOn: Binding(
                    get: { model.settings.requiresBiometricUnlock },
                    set: { value in model.updateSettings { $0.requiresBiometricUnlock = value } }
                ))
                Toggle("settings.discreet", isOn: Binding(
                    get: { model.settings.discreetMode },
                    set: { value in model.updateSettings { $0.discreetMode = value } }
                ))
            } header: {
                SectionHeader(titleKey: "settings.section.privacy", subtitleKey: "settings.section.privacyFooter")
            }

            Section {
                Stepper(value: Binding(
                    get: { model.settings.defaultCycleLength },
                    set: { value in model.updateSettings { $0.defaultCycleLength = value } }
                ), in: 20...45) {
                    Text("settings.cycleLength \(model.settings.defaultCycleLength)")
                }
                Stepper(value: Binding(
                    get: { model.settings.defaultPeriodLength },
                    set: { value in model.updateSettings { $0.defaultPeriodLength = value } }
                ), in: 2...10) {
                    Text("settings.periodLength \(model.settings.defaultPeriodLength)")
                }
            } header: {
                SectionHeader(titleKey: "settings.section.cycle")
            }

            Section {
                NavigationLink("settings.privacyPolicy") { PrivacyExplainerView() }
            }
        }
        .navigationTitle(Text("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPairing) { PairingView() }
        .sheet(isPresented: $showRedeem) { RedeemInviteView() }
    }
}

/// Plain-language privacy explainer, in the app rather than buried on a website.
struct PrivacyExplainerView: View {
    private let points = [
        ("lock.shield", "privacy.point.local"),
        ("key", "privacy.point.e2e"),
        ("eye.slash", "privacy.point.noAds"),
        ("hand.raised", "privacy.point.consent"),
        ("trash", "privacy.point.delete")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("privacy.headline")
                    .font(Theme.Font.display)
                ForEach(points, id: \.1) { icon, key in
                    Label {
                        Text(LocalizedStringKey(key)).font(Theme.Font.body)
                    } icon: {
                        Image(systemName: icon).foregroundStyle(Theme.Color.accent)
                    }
                }
            }
            .padding(Theme.Space.m)
        }
        .background(Theme.Color.canvas)
        .navigationTitle(Text("privacy.title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
