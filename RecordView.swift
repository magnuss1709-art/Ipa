import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var store: CustomerStore
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.dismiss) private var dismiss

    private enum Stage { case recording, review }

    @State private var stage: Stage = .recording
    @State private var name = ""
    @State private var address = ""
    @State private var contact = ""
    @State private var photos: [String] = []
    @State private var photoMessage: String?
    @State private var phone = ""
    @State private var email = ""
    @State private var suggestions: [AppointmentSuggestion] = []
    @State private var selectedID: UUID?
    @State private var choosing = false
    @State private var calendarMissing = false
    @State private var spoken = (name: "", address: "", phone: "", email: "")
    @State private var startedAt = Date()
    @State private var finishing = false
    @State private var text = ""
    @State private var pulse = false
    @State private var remind = false
    @State private var remindDate = RecordView.tomorrowAtNine()
    @State private var remindKeywords = ""
    @State private var remindDetected = false

    private var reminderTitle: String {
        let own = remindKeywords.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }
        return ReminderManager.title(name: name.isEmpty ? contact : name, address: address)
    }

    private var existingCustomer: Customer? {
        store.match(name: name, address: address, phone: phone, email: email)
    }

    private var selected: AppointmentSuggestion? {
        suggestions.first { $0.id == selectedID }
    }

    /// Det indtalte vinder. Kalenderen udfylder det, der mangler.
    private func applySelection() {
        func pick(_ said: String, _ calendar: String?) -> String {
            said.isEmpty ? calendar ?? "" : said
        }
        name = pick(spoken.name, selected?.name)
        address = pick(spoken.address, selected?.address)
        contact = selected?.contact ?? ""
        phone = selected.flatMap { $0.phone.isEmpty ? nil : $0.phone } ?? spoken.phone
        email = pick(spoken.email, selected?.email)

        if let match = existingCustomer {
            if name.isEmpty { name = match.name }
            if address.isEmpty { address = match.address }
            if phone.isEmpty { phone = match.phone }
            if contact.isEmpty { contact = match.contact }
            if email.isEmpty { email = match.email }
        }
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
                        PhotoStore.delete(photos)
                        recorder.cancel()
                        recorder.reset()
                        dismiss()
                    }
                }
            }
        }
        .sheet(isPresented: $choosing) { chooser }
        .task {
            if stage == .recording, !recorder.isRecording {
                startedAt = Date()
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
            .disabled(finishing)
            .padding([.horizontal, .bottom])
        }
    }

    private func finishRecording() async {
        finishing = true
        let result = await recorder.stop()
        text = result

        let parsed = NoteParser.parse(result)
        spoken = (parsed.name, parsed.address, Matching.findPhone(in: result), Matching.findEmail(in: result))
        let found = await CalendarMatcher.suggestions(at: startedAt)
        suggestions = found.list
        calendarMissing = found.calendarMissing
        // Kun ét forslag vælges automatisk. Ellers skal brugeren vælge.
        selectedID = suggestions.count == 1 ? suggestions.first?.id : nil
        choosing = suggestions.count > 1
        applySelection()

        if let seconds = PhotoStore.requestedInterval(in: result) {
            let recent = await PhotoStore.recent(
                seconds: seconds, screenshots: !PhotoStore.excludesScreenshots(in: result))
            photos = recent.files
            photoMessage = recent.message
        }

        if let followUp = FollowUpParser.parse(result, name: name, address: address) {
            remind = true
            remindDetected = true
            remindDate = followUp.date
            remindKeywords = ""
        } else {
            remind = false
            remindDetected = false
            remindDate = Self.tomorrowAtNine()
            remindKeywords = ""
        }
        stage = .review
    }

    private var chooser: some View {
        NavigationStack {
            List {
                ForEach(suggestions) { s in
                    Button {
                        selectedID = s.id
                        applySelection()
                        choosing = false
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.label).font(.headline)
                            if !s.phone.isEmpty {
                                Text(s.phone).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if !s.address.isEmpty {
                                Text(s.address).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button("Ingen af dem") { choosing = false }
            }
            .navigationTitle("Vælg aftale")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var calendarSection: some View {
        if calendarMissing {
            Section {
                Text("Kalenderen \(CalendarMatcher.calendarName) under \(CalendarMatcher.accountName) blev ikke fundet.")
                    .foregroundStyle(.orange)
            }
        }
        if !suggestions.isEmpty {
            Section {
                Picker("Aftale", selection: $selectedID) {
                    Text("Ingen").tag(UUID?.none)
                    ForEach(suggestions) { s in
                        Text(s.label).tag(UUID?.some(s.id))
                    }
                }
                .pickerStyle(.navigationLink)
                .onChange(of: selectedID) { applySelection() }

                if let s = selected {
                    Button("Brug aftalens oplysninger") {
                        if !s.name.isEmpty { name = s.name }
                        if !s.contact.isEmpty { contact = s.contact }
                        if !s.address.isEmpty { address = s.address }
                        if !s.phone.isEmpty { phone = s.phone }
                        if !s.email.isEmpty { email = s.email }
                    }
                }
            } header: {
                Text("Fra kalenderen")
            } footer: {
                Text("Tjek at det er den rigtige aftale og person, før du gemmer.")
            }
        }
    }

    private var photoSection: some View {
        Section("Billeder (\(photos.count))") {
            if !photos.isEmpty {
                PhotoStrip(files: photos) { file in
                    PhotoStore.delete([file])
                    photos.removeAll { $0 == file }
                }
            }
            PhotoButtons { photos = PhotoStore.merge(photos, $0) }
            if let photoMessage {
                Text(photoMessage).font(.footnote).foregroundStyle(.orange)
            }
        }
    }

    private var reviewBody: some View {
        Form {
            calendarSection

            Section("Kunde") {
                TextField("Navn", text: $name)
                    .textContentType(.name)
                TextField("Kontaktperson", text: $contact)
                TextField("Adresse", text: $address)
                    .textContentType(.fullStreetAddress)
                TextField("Telefon", text: $phone)
                    .keyboardType(.phonePad)
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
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
                    LabeledContent("Titel", value: reminderTitle)
                    TextField("Skriv evt. en anden titel", text: $remindKeywords, axis: .vertical)
                        .lineLimit(1...4)
                }
            } header: {
                Text("Påmindelse")
            } footer: {
                if remindDetected {
                    Text("Fundet i din optagelse. Ret tidspunkt og titel, hvis noget er forkert.")
                }
            }

            photoSection

            Section("Notat") {
                TextEditor(text: $text)
                    .frame(minHeight: 200)
            }

            Section {
                Button {
                    let draft: FollowUpDraft? = remind
                        ? FollowUpDraft(
                            due: remindDate,
                            keywords: reminderTitle
                        )
                        : nil
                    store.save(
                        name: name,
                        address: address,
                        phone: phone,
                        email: email,
                        contact: contact,
                        appointment: selected?.title,
                        text: text,
                        followUp: draft,
                        photos: photos
                    )
                    recorder.reset()
                    dismiss()
                } label: {
                    Label("Gem notat", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photos.isEmpty)

                Button(role: .destructive) {
                    PhotoStore.delete(photos)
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
