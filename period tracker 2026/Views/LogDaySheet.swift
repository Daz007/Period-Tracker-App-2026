import SwiftUI

/// Optional detail for one day. Nothing here is required, and nothing here is
/// ever shared with a partner — stated on screen, not just in the privacy page.
struct LogDaySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let date: Date

    @State private var flow: FlowIntensity = .medium
    @State private var symptoms: Set<Symptom> = []
    @State private var mood: Mood?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $flow) {
                        ForEach(FlowIntensity.allCases) { intensity in
                            Text(intensity.labelKey).tag(intensity)
                        }
                    } label: {
                        Text("log.flow")
                    }
                    .pickerStyle(.menu)
                } header: {
                    SectionHeader(titleKey: "log.section.flow")
                }

                Section {
                    ChipGrid(items: Symptom.allCases, selection: $symptoms) { Text($0.labelKey) }
                } header: {
                    SectionHeader(titleKey: "log.section.symptoms")
                }

                Section {
                    Picker(selection: $mood) {
                        Text("log.mood.unset").tag(Optional<Mood>.none)
                        ForEach(Mood.allCases) { value in
                            Text(value.labelKey).tag(Optional(value))
                        }
                    } label: {
                        Text("log.mood")
                    }
                } header: {
                    SectionHeader(titleKey: "log.section.mood")
                }

                Section {
                    TextField("log.note.placeholder", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                } header: {
                    SectionHeader(titleKey: "log.section.note")
                } footer: {
                    Text("log.privacyFooter")
                        .font(Theme.Font.caption)
                }
            }
            .navigationTitle(Text(date, format: .dateTime.weekday(.wide).month().day()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.save") {
                        model.log(DailyLog(
                            date: date,
                            flow: flow,
                            symptoms: Array(symptoms),
                            mood: mood,
                            note: note.isEmpty ? nil : note
                        ))
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Wrapping multi-select chips. Generic so it can be reused for any tag set.
struct ChipGrid<Item: Identifiable & Hashable, Label: View>: View {
    let items: [Item]
    @Binding var selection: Set<Item>
    @ViewBuilder let label: (Item) -> Label

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
            ForEach(items) { item in
                let isOn = selection.contains(item)
                Button {
                    if isOn { selection.remove(item) } else { selection.insert(item) }
                } label: {
                    label(item)
                        .font(Theme.Font.caption)
                        .padding(.vertical, Theme.Space.s)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                                .fill(isOn ? Theme.Color.accent.opacity(0.18) : Theme.Color.neutral)
                        )
                        .foregroundStyle(isOn ? Theme.Color.accent : Theme.Color.ink)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }
}
