import SwiftUI

/// "What your partner sees" — consent toggles next to a live preview of the
/// exact payload that would leave the device. Consent that can't be inspected
/// isn't consent, so the preview renders from `model.outboundSignal`, the same
/// value the sync service publishes.
struct PartnerVisibilityView: View {
    @Environment(AppModel.self) private var model
    @State private var showUnlinkConfirmation = false

    var body: some View {
        Form {
            Section {
                Toggle("visibility.upcoming", isOn: binding(\.sharesUpcomingPeriod))
                Toggle("visibility.phase", isOn: binding(\.sharesCurrentPhase))
                Toggle("visibility.fertile", isOn: binding(\.sharesFertileWindow))
                Toggle("visibility.symptoms", isOn: binding(\.sharesSymptomSummary))
            } header: {
                SectionHeader(titleKey: "visibility.section.sharing", subtitleKey: "visibility.section.sharingFooter")
            }

            Section {
                Stepper(value: leadTimeBinding, in: 1...7) {
                    Text("visibility.leadTime \(model.settings.partnerLeadTimeDays)")
                }
            } header: {
                SectionHeader(titleKey: "visibility.section.timing")
            }

            Section {
                preview
            } header: {
                SectionHeader(titleKey: "visibility.section.preview", subtitleKey: "visibility.section.previewFooter")
            }

            Section {
                Toggle("visibility.pause", isOn: pauseBinding)
                Button(role: .destructive) {
                    showUnlinkConfirmation = true
                } label: {
                    Text("visibility.unlink")
                }
            } footer: {
                Text("visibility.unlinkFooter").font(Theme.Font.caption)
            }
        }
        .navigationTitle(Text("visibility.title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("visibility.unlink.confirm", isPresented: $showUnlinkConfirmation, titleVisibility: .visible) {
            Button("visibility.unlink", role: .destructive) {
                Task { await model.unlinkPartner() }
            }
            Button("common.cancel", role: .cancel) {}
        }
    }

    /// The literal outbound payload, field by field. Anything absent here is
    /// absent from the network.
    private var preview: some View {
        let signal = model.outboundSignal
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            row("visibility.preview.date", value: signal.predictedStartDate.map {
                $0.formatted(.dateTime.month().day())
            })
            row("visibility.preview.phase", value: signal.phase.map { String(localized: $0.labelKey) })
            row("visibility.preview.fertile", value: signal.fertileWindow.map {
                "\($0.start.formatted(.dateTime.month().day())) – \($0.end.formatted(.dateTime.month().day()))"
            })
            row("visibility.preview.symptoms", value: signal.symptomSummary?.joined(separator: ", "))

            Divider()
            Label {
                Text("visibility.preview.never").font(Theme.Font.caption)
            } icon: {
                Image(systemName: "eye.slash")
            }
            .foregroundStyle(Theme.Color.inkSoft)
        }
    }

    private func row(_ key: LocalizedStringKey, value: String?) -> some View {
        HStack {
            Text(key).font(Theme.Font.body)
            Spacer()
            Text(value ?? String(localized: "visibility.preview.hidden"))
                .font(Theme.Font.caption)
                .foregroundStyle(value == nil ? Theme.Color.inkSoft : Theme.Color.ink)
        }
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<UserSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { newValue in model.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }

    private var leadTimeBinding: Binding<Int> {
        Binding(
            get: { model.settings.partnerLeadTimeDays },
            set: { newValue in model.updateSettings { $0.partnerLeadTimeDays = newValue } }
        )
    }

    private var pauseBinding: Binding<Bool> {
        Binding(
            get: { model.partnerLink?.status == .paused },
            set: { model.setSharingPaused($0) }
        )
    }
}
