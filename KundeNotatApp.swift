import SwiftUI

@main
struct KundeNotatApp: App {
    @StateObject private var store = CustomerStore()
    @StateObject private var recorder = Recorder()
    @State private var showRecorder = false
    @AppStorage("autoStart") private var autoStart = true
    @Environment(\.scenePhase) private var scenePhase

    init() {
        ReminderManager.shared.configure()
        CalendarMatcher.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(showRecorder: $showRecorder)
                .environmentObject(store)
                .environmentObject(recorder)
                .onOpenURL { url in
                    if url.scheme == "vmemo", url.host == "record" {
                        showRecorder = true
                    }
                }
                .onChange(of: scenePhase) { old, phase in
                    if phase == .active {
                        consumePending()
                        if old == .background, autoStart, !ReminderManager.shared.openedFromReminder {
                            showRecorder = true
                        }
                        ReminderManager.shared.openedFromReminder = false
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .startRecording)) { _ in
                    consumePending()
                }
                .onReceive(NotificationCenter.default.publisher(for: .openedFromReminder)) { _ in
                    if !recorder.isRecording { showRecorder = false }
                }
                .task {
                    consumePending()
                    if autoStart, !ReminderManager.shared.openedFromReminder {
                        showRecorder = true
                    }
                }
        }
    }

    private func consumePending() {
        if RecordingTrigger.pending {
            RecordingTrigger.pending = false
            showRecorder = true
        }
    }
}
