import SwiftUI

/// Pairing, from the tracker's side: generate a one-time invite, show it as a
/// QR code or 26 typed characters, and say plainly what the other person will
/// and won't be able to see.
struct PairingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var partnerName = ""
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.l) {
                    if let invite = model.pendingInvite {
                        inviteCard(invite)
                    } else {
                        setupCard
                    }
                    consentSummary
                }
                .padding(Theme.Space.m)
            }
            .background(Theme.Color.canvas)
            .navigationTitle(Text("pairing.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.done") { dismiss() }
                }
            }
        }
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader(titleKey: "pairing.setup.title", subtitleKey: "pairing.setup.subtitle")

            TextField("pairing.name.placeholder", text: $partnerName)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.words)

            Button {
                isWorking = true
                Task {
                    await model.createInvite(partnerName: partnerName)
                    isWorking = false
                }
            } label: {
                if isWorking {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("pairing.generate").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(partnerName.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
        }
        .card()
    }

    private func inviteCard(_ invite: PairingInvite) -> some View {
        VStack(spacing: Theme.Space.m) {
            SectionHeader(titleKey: "pairing.invite.title", subtitleKey: "pairing.invite.subtitle")

            if let url = invite.qrURL {
                QRCodeView(url: url)
                    .padding(Theme.Space.m)
                    .background(.white, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            }

            Text(invite.humanReadableCode)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .multilineTextAlignment(.center)
                .padding(Theme.Space.s)
                .frame(maxWidth: .infinity)
                .background(Theme.Color.neutral, in: RoundedRectangle(cornerRadius: Theme.Radius.control))

            Label {
                Text("pairing.invite.expiry \(invite.expiresAt, format: .dateTime.hour().minute())")
            } icon: {
                Image(systemName: "clock")
            }
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.Color.inkSoft)

            // In production this transition is driven by a CloudKit
            // subscription firing when the invite record is consumed.
            Button("pairing.confirm") { model.confirmPairing() }
                .buttonStyle(.bordered)
        }
        .card()
    }

    private var consentSummary: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionHeader(titleKey: "pairing.consent.title")
            ForEach(["pairing.consent.point1", "pairing.consent.point2", "pairing.consent.point3"], id: \.self) { key in
                Label {
                    Text(LocalizedStringKey(key)).font(Theme.Font.caption)
                } icon: {
                    Image(systemName: "checkmark.shield").foregroundStyle(Theme.Color.fertile)
                }
            }
        }
        .card()
    }
}

/// Pairing, from the partner's side: type the code (or arrive here from a
/// scanned QR deep link).
struct RedeemInviteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var code = ""
    @State private var trackerName = ""
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("redeem.name.placeholder", text: $trackerName)
                        .textInputAutocapitalization(.words)
                    TextField("redeem.code.placeholder", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                } header: {
                    SectionHeader(titleKey: "redeem.title", subtitleKey: "redeem.subtitle")
                } footer: {
                    if let error = model.lastError {
                        Text(error).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        isWorking = true
                        Task {
                            await model.redeemInvite(code: code, trackerName: trackerName)
                            isWorking = false
                            if model.partnerLink != nil { dismiss() }
                        }
                    } label: {
                        Text("redeem.action").frame(maxWidth: .infinity)
                    }
                    .disabled(code.count < 20 || isWorking)
                }
            }
            .navigationTitle(Text("redeem.nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
    }
}
