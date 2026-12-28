import AppIntents
import SwiftUI
import WidgetKit

enum RunUnits: String, AppEnum {
    case miles, kilometers
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Distance and pace"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .miles: "Miles", .kilometers: "Kilometers"
    ]
    var symbol: String { self == .miles ? "mi" : "km" }
    func convert(miles: Double) -> Double { self == .miles ? miles : miles * 1.609344 }
}

enum RecoveryMetric: String, AppEnum {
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

enum RouteColor: String, AppEnum {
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

enum RunAppearance: String, AppEnum {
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

extension Store {
    private var appearanceFile: URL? { file?.deletingLastPathComponent().appending(path: "widget-style.txt") }
    var appearance: RunAppearance {
        let name: String?
        if privateFiles {
            name = read()?.renderStyle
        } else if let appearanceFile, let bytes = try? data(at: appearanceFile) {
            name = String(data: bytes, encoding: .utf8)
        } else { name = nil }
        guard let name, let style = RunAppearance(rawValue: name), style != .useApp else { return .track }
        return style
    }
    func setAppearance(_ style: RunAppearance) throws {
        guard style != .useApp else { throw CocoaError(.fileWriteNoPermission) }
        if privateFiles {
            guard let file, var summary = read() else { throw CocoaError(.fileReadCorruptFile) }
            summary.renderStyle = style.rawValue
            try write(JSONEncoder().encode(summary), to: file)
        } else {
            guard let appearanceFile else { throw CocoaError(.fileWriteNoPermission) }
            try write(Data(style.rawValue.utf8), to: appearanceFile)
        }
    }
}

// WidgetKit stores edits per placement. These options never enter the shared run summary.
struct WidgetOptions: Equatable {
    var units: RunUnits = .miles
    var recovery: RecoveryMetric = .restingHeart
    var routeColor: RouteColor = .cyan
    var appearance: RunAppearance = .track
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
    static let description = IntentDescription("Choose a style, units, route color and which recovery metric comes first.")

    @Parameter(title: "Style", default: .useApp)
    var appearance: RunAppearance

    @Parameter(title: "Distance and pace", default: .miles)
    var units: RunUnits
    @Parameter(title: "Primary recovery metric", default: .restingHeart)
    var recovery: RecoveryMetric
    @Parameter(title: "Route color", default: .cyan)
    var routeColor: RouteColor

    var options: WidgetOptions {
        rawOptions.resolving(.track)
    }
    var rawOptions: WidgetOptions {
        WidgetOptions(units: units, recovery: recovery, routeColor: routeColor, appearance: appearance)
    }
}
