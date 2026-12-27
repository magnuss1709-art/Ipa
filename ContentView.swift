import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: CustomerStore
    @State private var showAdd = false
    @State private var showExport = false
    @State private var showColleagues = false
    @Binding var showRecorder: Bool
    @State private var search = ""
    @AppStorage("autoStart") private var autoStart = true
    @AppStorage(CalendarMatcher.enabledKey) private var useCalendar = true

    private var filtered: [Customer] {
        let sorted = store.customers.sorted { $0.lastActivity > $1.lastActivity }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sorted }
        return sorted.filter { c in
            c.name.lowercased().contains(q)
                || c.email.lowercased().contains(q)
                || c.contact.lowercased().contains(q)
                || Matching.phone(c.phone, matches: q)
                || ([c.address] + c.notes.compactMap(\.address) + c.followUps.compactMap(\.address))
                    .contains { Matching.address($0, matches: q) }
                || c.notes.contains { $0.text.lowercased().contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        search.isEmpty ? "Ingen kunder endnu" : "Ingen resultater",
                        systemImage: "mic.circle",
                        description: Text("Tryk på Optag efter din næste fremvisning.")
                    )
                }
                AddressHits(customers: store.customers, query: search)
                ForEach(filtered) { customer in
                    NavigationLink(value: customer.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(customer.name).font(.headline)
                            if !customer.address.isEmpty {
                                Text(customer.address)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            if let next = customer.nextFollowUp {
                                Label {
                                    Text(next.due, format: .dateTime.day().month().hour().minute())
                                } icon: {
                                    Image(systemName: "bell.fill")
                                }
                                .font(.caption)
                                .foregroundStyle(.orange)
                            }
                            if let last = customer.notes.last {
                                Text(last.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { filtered[$0].id }
                    ids.forEach { store.delete($0) }
                }
            }
            .navigationTitle("Kunder")
            .searchable(text: $search, prompt: "Søg navn, adresse, tlf, email")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Eksportér alt data") { showExport = true }
                        Button("Kollegaer (ignoreres)") { showColleagues = true }
                        Toggle("Tjek kalender efter optagelse", isOn: $useCalendar)
                        Toggle("Start optagelse når appen åbnes", isOn: $autoStart)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                CustomerDetailView(customerID: id)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    showRecorder = true
                } label: {
                    Label("Optag notat", systemImage: "mic.fill")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .padding()
                .background(.bar)
            }
        }
        .fullScreenCover(isPresented: $showRecorder) {
            RecordView()
        }
        .sheet(isPresented: $showAdd) { AddCustomerView() }
        .sheet(isPresented: $showExport) { ExportView() }
        .sheet(isPresented: $showColleagues) { ColleaguesView() }
        .alert("Opfølgning", isPresented: Binding(
            get: { store.reminderMessage != nil },
            set: { if !$0 { store.reminderMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(store.reminderMessage ?? "")
        }
    }
}
