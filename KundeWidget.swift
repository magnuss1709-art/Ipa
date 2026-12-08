import SwiftUI
import WidgetKit
import AppIntents

struct MicEntry: TimelineEntry {
    let date: Date
}

struct MicProvider: TimelineProvider {
    func placeholder(in context: Context) -> MicEntry { MicEntry(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (MicEntry) -> Void) {
        completion(MicEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MicEntry>) -> Void) {
        completion(Timeline(entries: [MicEntry(date: Date())], policy: .never))
    }
}

struct MicWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
                    .font(.title2)
            }
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "mic.fill")
                    .font(.title2)
                VStack(alignment: .leading) {
                    Text("Optag").font(.headline)
                    Text("Kundenotat").font(.caption)
                }
                Spacer(minLength: 0)
            }
        case .accessoryInline:
            Label("Optag kundenotat", systemImage: "mic.fill")
        default:
            VStack(spacing: 8) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(.red)
                Text("Optag").font(.headline)
            }
        }
    }
}

struct KundeNotatWidget: Widget {
    let kind = "KundeNotatWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MicProvider()) { _ in
            MicWidgetView()
                .widgetURL(URL(string: "vmemo://record"))
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Optag kundenotat")
        .description("Tryk for at åbne appen og starte optagelse.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .systemSmall])
    }
}

@available(iOS 18.0, *)
struct KundeNotatControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "KundeNotatControl") {
            ControlWidgetButton(action: StartRecordingIntent()) {
                Label("Optag", systemImage: "mic.fill")
            }
        }
        .displayName("Optag kundenotat")
        .description("Åbner appen og starter optagelse.")
    }
}

@main
struct KundeWidgetBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        KundeNotatWidget()
        if #available(iOS 18.0, *) {
            KundeNotatControl()
        }
    }
}
