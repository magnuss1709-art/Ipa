import AppIntents
import Foundation

struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "Optag kundenotat"
    static let description = IntentDescription("Åbner Kundenotat og starter en optagelse.")
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        RecordingTrigger.pending = true
        NotificationCenter.default.post(name: .startRecording, object: nil)
        return .result()
    }
}
