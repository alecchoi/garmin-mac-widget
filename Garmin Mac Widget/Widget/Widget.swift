import WidgetKit
import SwiftUI
import OSLog

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    var options = WidgetOptions()
}

struct Provider: AppIntentTimelineProvider {
    let store: Store
    private static let log = Logger(
        subsystem: Bundle.main.object(forInfoDictionaryKey: "GarminHostBundleID") as? String ?? Store.kind,
        category: "Timeline"
    )
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: .fixture(), options: store.layout.resolved(WidgetOptions(appearance: .useApp), medium: context.family == .systemMedium))
    }
    func snapshot(for configuration: GarminDisplayIntent, in context: Context) async -> Entry {
        Entry(date: .now, snapshot: context.isPreview ? .fixture() : store.read(),
              options: store.layout.resolved(configuration.rawOptions, medium: context.family == .systemMedium, separate: configuration.separate))
    }
    func timeline(now: Date, options: WidgetOptions = WidgetOptions(appearance: .useApp),
                  medium: Bool = false, separate: Bool = false) -> Timeline<Entry> {
        let options = store.layout.resolved(options, medium: medium, separate: separate)
        let value = store.read()
        var entries = [Entry(date: now, snapshot: value, options: options)]
        if let value, value.expires > now {
            entries.append(Entry(date: value.expires, snapshot: value, options: options))
        }
        // Retire the old week's miles on Monday even if the Mac misses a sync.
        if let value, !value.sample, value.weekEnd > entries.last!.date {
            entries.append(Entry(date: value.weekEnd, snapshot: value, options: options))
        }
        // Retry transient failures to read shared storage without contacting Garmin.
        return Timeline(entries: entries, policy: value == nil ? .after(now.addingTimeInterval(900)) : .never)
    }
    func timeline(for configuration: GarminDisplayIntent, in context: Context) async -> Timeline<Entry> {
        let timeline = timeline(now: .now, options: configuration.rawOptions,
                                medium: context.family == .systemMedium, separate: configuration.separate)
        if !context.isPreview {
            let snapshot = timeline.entries.first?.snapshot
            let family = context.family == .systemMedium ? "medium" : "small"
            let source = snapshot.map { $0.sample ? "sample" : "saved" } ?? "empty"
            let labels = timeline.entries.first?.options.showLabels ?? true
            let style = timeline.entries.first?.options.appearance.rawValue ?? "none"
            // No route, times, identifiers, readings or credentials are logged.
            Self.log.info("Delivery \(family, privacy: .public) source=\(source, privacy: .public) streets=\(snapshot?.streetImage != nil, privacy: .public) style=\(style, privacy: .public) labels=\(labels, privacy: .public)")
        }
        return timeline
    }
}

struct WidgetFace: View {
    @Environment(\.widgetFamily) private var size
    let entry: Entry
    var body: some View {
        Face(value: entry.snapshot, now: entry.date, medium: size == .systemMedium, options: entry.options)
            .widgetURL(URL(string: Store.scheme + (size == .systemMedium ? "://summary/medium" : "://summary/small")))
            .containerBackground(for: .widget) { Paper(appearance: entry.options.appearance) }
    }
}

#if !PROOF
@main
#endif
struct GarminWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Store.kind, intent: GarminDisplayIntent.self, provider: Provider(store: Store())) {
            WidgetFace(entry: $0)
        }
            .configurationDisplayName(LocalizedStringKey(Store.displayName))
            .description("Click the widget for live previews. Customize separately to set up just this copy.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}
