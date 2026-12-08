import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var store: CustomerStore
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.dismiss) private var dismiss

    private enum Stage { case recording, review }

    @State private var stage: Stage = .recording
    @State private var name = ""
    @State private var address = ""
    @State private var text = ""
    @State private var pulse = false
    @State private var remind = false
    @State private var remindDate = RecordView.tomorrowAtNine()
    @State private var remindKeywords = ""
    @State private var remindDetected = false

    private var existingCustomer: Customer? {
        store.match(name: name, address: address)
    }

    private static func tomorrowAtNine() -> Date {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .recording: recordingBody
                case .review: reviewBody
                }
            }
            .navigationTitle(stage == .recording ? "Optager" : "Gennemse notat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuller") {
                        recorder.cancel()
                        recorder.reset()
                        dismiss()
                    }
                }
            }
        }
        .task {
            if stage == .recording, !recorder.isRecording {
                await recorder.start()
            }
        }
    }

    private var recordingBody: some View {
        VStack(spacing: 20) {
            Image(systemName: "mic.fill")
                .font(.system(size: 64))
                .foregroundStyle(.red)
                .scaleEffect(pulse ? 1.15 : 1.0)
                .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }
                .padding(.top, 24)

            Text("Sig kundens navn, adresse og hvad de skal have lavet. Sig fx \"påmind mig om en uge klokken 9\" for en påmindelse.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            ScrollView {
                Text(recorder.liveText.isEmpty ? "Lytter …" : recorder.liveText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)

            if let error = recorder.errorMessage {
                Text(error).foregroundStyle(.red).font(.footnote).padding(.horizontal)
            }

            Button {
                Task { await finishRecording() }
            } label: {
                Label("Stop og gennemse", systemImage: "stop.fill")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.red, in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(.white)
            }
            .padding([.horizontal, .bottom])
        }
    }

    private func finishRecording() async {
        let result = await recorder.stop()
        text = result

        let parsed = NoteParser.parse(result)
        name = parsed.name
        address = parsed.address
        if let match = store.match(name: parsed.name, address: parsed.address) {
            if name.isEmpty { name = match.name }
            if address.isEmpty { address = match.address }
        }

        if let followUp = FollowUpParser.parse(result, name: name, address: address) {
            remind = true
            remindDetected = true
            remindDate = followUp.date
            remindKeywords = followUp.keywords
        } else {
            remind = false
            remindDetected = false
            remindDate = Self.tomorrowAtNine()
            remindKeywords = FollowUpParser.keywords(in: result, excluding: [name, address])
        }
        stage = .review
    }

    private var reviewBody: some View {
        Form {
            Section("Kunde") {
                TextField("Navn", text: $name)
                    .textContentType(.name)
                TextField("Adresse", text: $address)
                    .textContentType(.fullStreetAddress)
                if let existing = existingCustomer {
                    Label(
                        "Findes allerede: \(existing.name). Notatet tilføjes.",
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                    .font(.footnote)
                    .foregroundStyle(.green)
                }
            }

            Section {
                Toggle("Mind mig om opfølgning", isOn: $remind)
                if remind {
                    DatePicker(
                        "Tidspunkt",
                        selection: $remindDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .environment(\.locale, Locale(identifier: "da_DK"))
                    TextField("Stikord", text: $remindKeywords, axis: .vertical)
                        .lineLimit(1...4)
                }
            } header: {
                Text("Påmindelse")
            } footer: {
                if remindDetected {
                    Text("Fundet i din optagelse. Ret tidspunkt og stikord, hvis noget er forkert.")
                }
            }

            Section("Notat") {
                TextEditor(text: $text)
                    .frame(minHeight: 200)
            }

            Section {
                Button {
                    let draft: FollowUpDraft? = remind
                        ? FollowUpDraft(
                            due: remindDate,
                            keywords: remindKeywords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "Følg op"
                                : remindKeywords
                        )
                        : nil
                    store.save(name: name, address: address, text: text, followUp: draft)
                    recorder.reset()
                    dismiss()
                } label: {
                    Label("Gem notat", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(role: .destructive) {
                    recorder.reset()
                    dismiss()
                } label: {
                    Label("Kassér", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}
