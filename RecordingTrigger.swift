import Foundation

enum RecordingTrigger {
    /// Sættes af widget/knap-intent. Appen læser og nulstiller den, når den bliver aktiv.
    static var pending = false
}

extension Notification.Name {
    static let startRecording = Notification.Name("dk.malerfirma.kundenotat.startRecording")
}
