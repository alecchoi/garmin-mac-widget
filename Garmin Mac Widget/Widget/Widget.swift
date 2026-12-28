import WidgetKit
import SwiftUI
import OSLog

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    var options = WidgetOptions()
    var copyID: String?

    func link(medium: Bool) -> URL? {
        let base = Store.scheme + (medium ? "://summary/medium" : "://summary/small")
        return URL(string: base + (copyID.map { "?copy=" + $0 } ?? ""))
    }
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
        let medium = context.family == .systemMedium
        let raw = configuration.rawOptions
        return Entry(date: .now, snapshot: context.isPreview ? .fixture() : store.read(),
                     options: store.layout.resolved(raw, medium: medium, separate: configuration.separate),
                     copyID: configuration.separate ? WidgetCopy(medium: medium, native: raw).id : nil)
    }
    func timeline(now: Date, options: WidgetOptions = WidgetOptions(appearance: .useApp),
                  medium: Bool = false, separate: Bool = false) -> Timeline<Entry> {
        let copyID = separate ? WidgetCopy(medium: medium, native: options).id : nil
        let options = store.layout.resolved(options, medium: medium, separate: separate)
        let value = store.read()
        var entries = [Entry(date: now, snapshot: value, options: options, copyID: copyID)]
        if let value, value.expires > now {
            entries.append(Entry(date: value.expires, snapshot: value, options: options, copyID: copyID))
        }
        // Retire the old week's miles on Monday even if the Mac misses a sync.
        if let value, !value.sample, value.weekEnd > entries.last!.date {
            entries.append(Entry(date: value.weekEnd, snapshot: value, options: options, copyID: copyID))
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
            let route = timeline.entries.first?.options.routeColor.rawValue ?? "none"
            let separate = configuration.separate
            // No route, times, identifiers, readings or credentials are logged.
            Self.log.info("Delivery \(family, privacy: .public) source=\(source, privacy: .public) mapBytes=\(snapshot?.streetMap != nil, privacy: .public) style=\(style, privacy: .public) labels=\(labels, privacy: .public) route=\(route, privacy: .public) separate=\(separate, privacy: .public)")
        }
        return timeline
    }
}

struct WidgetFace: View {
    @Environment(\.widgetFamily) private var size
    let entry: Entry
    var body: some View {
        StyledFace(value: entry.snapshot, now: entry.date, medium: size == .systemMedium, options: entry.options)
            .widgetURL(entry.link(medium: size == .systemMedium))
            .containerBackground(for: .widget) { Color.clear }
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
            .description("Click for live previews. Please wait 10 seconds for changes to appear on your widget.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}
