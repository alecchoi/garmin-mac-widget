import AppIntents
import SwiftUI
import WidgetKit

enum RunUnits: String, AppEnum, Codable {
    case miles, kilometers
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Distance and pace"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .miles: "Miles", .kilometers: "Kilometers"
    ]
    var symbol: String { self == .miles ? "mi" : "km" }
    func convert(miles: Double) -> Double { self == .miles ? miles : miles * 1.609344 }
}

enum RecoveryMetric: String, AppEnum, Codable {
    case restingHeart, hrv, sleepScore
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Recovery metric"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .restingHeart: "Resting heart rate", .hrv: "HRV", .sleepScore: "Sleep score"
    ]
    var label: String {
        switch self {
        case .restingHeart: "Rest HR"
        case .hrv: "HRV"
        case .sleepScore: "Sleep score"
        }
    }
    func reading(_ snapshot: Snapshot) -> String {
        let number: Int? = switch self {
        case .restingHeart: snapshot.heart
        case .hrv: snapshot.hrv
        case .sleepScore: snapshot.sleepScore
        }
        return number.map(String.init) ?? "—"
    }
    func sourceDay(_ snapshot: Snapshot) -> String? {
        switch self {
        case .restingHeart: snapshot.heartDay
        case .hrv: snapshot.hrvDay
        case .sleepScore: snapshot.sleepScoreDay
        }
    }
    func datedLabel(_ snapshot: Snapshot) -> String {
        guard let day = sourceDay(snapshot) else { return label }
        return label + " · " + Snapshot.dateLabel(day, compact: true)
    }
}

enum RouteColor: String, AppEnum, Codable {
    case cyan, mint, pink
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Route color"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .cyan: "Cyan", .mint: "Mint", .pink: "Pink"
    ]
    func stroke(luminous: Bool) -> Color {
        switch self {
        case .cyan: luminous ? Color(red: 0.26, green: 0.96, blue: 1) : Color(red: 0, green: 0.37, blue: 0.74)
        case .mint: luminous ? Color(red: 0.31, green: 1, blue: 0.68) : Color(red: 0, green: 0.43, blue: 0.32)
        case .pink: luminous ? Color(red: 1, green: 0.43, blue: 0.72) : Color(red: 0.77, green: 0.02, blue: 0.34)
        }
    }
}

enum RunAppearance: String, AppEnum, Codable {
    case useApp, track, paper, graphite, sunset, clear
    static let looks: [Self] = [.track, .paper, .graphite, .sunset, .clear]
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Widget style"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .useApp: "Match app", .track: "Track", .paper: "Paper",
        .graphite: "Graphite", .sunset: "Sunset", .clear: "Clear"
    ]
    var title: String { self == .useApp ? "Match app" : rawValue.capitalized }
    func dark(_ scheme: ColorScheme) -> Bool {
        switch self {
        case .track, .useApp, .clear: scheme == .dark
        case .paper: false
        case .graphite, .sunset: true
        }
    }
    var typeface: Font.Design {
        switch self {
        case .graphite: .monospaced
        case .paper, .sunset, .clear: .default
        default: .rounded
        }
    }
}

// Only the choices explicitly changed in the app override a placement's original
// configuration. Two Medium copies can share a caption setting and keep distinct styles.
struct WidgetEdits: Codable, Equatable {
    var units: RunUnits?
    var recovery: RecoveryMetric?
    var routeColor: RouteColor?
    var appearance: RunAppearance?
    var showLabels: Bool?
}

struct WidgetLayout: Codable, Equatable {
    var defaultStyle: RunAppearance = .track
    var smallEdits: WidgetEdits?
    var mediumEdits: WidgetEdits?
    var copyEdits: [String: WidgetEdits]?

    // Read existing complete profiles and keep saving only the fields actually set.
    enum CodingKeys: String, CodingKey {
        case defaultStyle, copyEdits
        case smallEdits = "small"
        case mediumEdits = "medium"
    }

    func resolved(_ native: WidgetOptions, medium: Bool, separate: Bool = false) -> WidgetOptions {
        let linked = medium ? mediumEdits : smallEdits
        let edits = separate ? copyEdits?[WidgetCopy(medium: medium, native: native).id] : linked
        let fallback = separate ? (linked?.appearance ?? defaultStyle) : defaultStyle
        return WidgetOptions(units: edits?.units ?? native.units,
                             recovery: edits?.recovery ?? native.recovery,
                             routeColor: edits?.routeColor ?? native.routeColor,
                             appearance: edits?.appearance ?? native.resolving(fallback).appearance,
                             showLabels: edits?.showLabels ?? native.showLabels)
    }
}

extension Store {
    private var appearanceFile: URL? { file?.deletingLastPathComponent().appending(path: "widget-style.txt") }

    var layout: WidgetLayout {
        let bytes: Data?
        if privateFiles {
            bytes = read()?.renderStyle.map { Data($0.utf8) }
        } else if let appearanceFile {
            bytes = try? data(at: appearanceFile)
        } else { bytes = nil }
        guard let bytes else { return WidgetLayout() }
        if let stored = try? JSONDecoder().decode(WidgetLayout.self, from: bytes),
           stored.defaultStyle != .useApp {
            return stored
        }
        // 1.1.0 stored just the raw style name.
        guard let legacy = RunAppearance(rawValue: String(decoding: bytes, as: UTF8.self)),
              legacy != .useApp else { return WidgetLayout() }
        return WidgetLayout(defaultStyle: legacy)
    }

    func setLayout(_ layout: WidgetLayout) throws {
        guard layout.defaultStyle != .useApp else { throw CocoaError(.fileWriteNoPermission) }
        let bytes = try JSONEncoder().encode(layout)
        if privateFiles {
            guard let file, var summary = read() else { throw CocoaError(.fileReadCorruptFile) }
            summary.renderStyle = String(decoding: bytes, as: UTF8.self)
            try write(JSONEncoder().encode(summary), to: file)
        } else {
            guard let appearanceFile else { throw CocoaError(.fileWriteNoPermission) }
            try write(bytes, to: appearanceFile)
        }
    }
}

// WidgetKit exposes a configuration, not a persistent placement ID. Identical
// custom configurations share edits. A different native configuration wins.
struct WidgetCopy: Identifiable, Hashable {
    let medium: Bool
    let native: WidgetOptions
    var id: String {
        [medium ? "m" : "s", native.appearance.rawValue, native.units.rawValue,
         native.recovery.rawValue, native.routeColor.rawValue, native.showLabels ? "1" : "0"]
            .joined(separator: "-")
    }
}

struct WidgetOptions: Hashable {
    var units: RunUnits = .miles
    var recovery: RecoveryMetric = .restingHeart
    var routeColor: RouteColor = .cyan
    var appearance: RunAppearance = .track
    var showLabels: Bool = true
    func resolving(_ fallback: RunAppearance) -> Self {
        guard appearance == .useApp else { return self }
        return previewing(fallback)
    }
    func previewing(_ look: RunAppearance) -> Self {
        var resolved = self
        resolved.appearance = look
        return resolved
    }
    var orderedRecovery: [RecoveryMetric] { [recovery] + RecoveryMetric.allCases.filter { $0 != recovery } }
}

struct GarminDisplayIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Garmin Mac Widget"
    static let description = IntentDescription("Customize separately to edit just this copy. Please wait 10 seconds for changes to appear on your widget.")

    @Parameter(title: "Customize separately", default: false)
    var separate: Bool

    @Parameter(title: "Style", default: .useApp)
    var appearance: RunAppearance

    @Parameter(title: "Distance and pace", default: .miles)
    var units: RunUnits
    @Parameter(title: "Primary recovery metric", default: .restingHeart)
    var recovery: RecoveryMetric
    @Parameter(title: "Route color", default: .cyan)
    var routeColor: RouteColor

    @Parameter(title: "Show metric labels", default: true)
    var showLabels: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$separate, .equalTo, true) {
            Summary {
                \.$separate
                \.$appearance
                \.$units
                \.$recovery
                \.$routeColor
                \.$showLabels
            }
        } otherwise: {
            Summary { \.$separate }
        }
    }

    var options: WidgetOptions {
        rawOptions.resolving(.track)
    }
    var rawOptions: WidgetOptions {
        WidgetOptions(units: units, recovery: recovery, routeColor: routeColor, appearance: appearance, showLabels: showLabels)
    }
}
