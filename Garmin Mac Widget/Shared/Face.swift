import SwiftUI
import WidgetKit

private struct Palette {
    let dark: Bool
    let style: RunAppearance
    let fullColor: Bool

    private func color(_ track: Color, _ paper: Color, _ graphite: Color, _ sunset: Color) -> Color {
        guard fullColor else { return .primary }
        switch style {
        case .useApp, .track: return track
        case .paper: return paper
        case .graphite: return graphite
        case .sunset: return sunset
        case .clear: return .primary
        }
    }
    var ice: Color {
        color(dark ? Color(red: 0.45, green: 0.97, blue: 1) : Color(red: 0, green: 0.28, blue: 0.52),
              Color(red: 0.02, green: 0.30, blue: 0.21), .white, Color(red: 1, green: 0.91, blue: 0.69))
    }
    var blue: Color { color(dark ? Color(red: 0.34, green: 0.73, blue: 1) : ice, ice, .white, ice) }
    var muted: Color {
        guard fullColor, style != .clear else { return .primary.opacity(0.78) }
        return color(dark ? Color(red: 0.76, green: 0.86, blue: 0.96) : Color(red: 0.17, green: 0.28, blue: 0.40),
                     Color(red: 0.30, green: 0.28, blue: 0.20), Color(white: 0.83), Color(red: 1, green: 0.88, blue: 0.85))
    }
    var ink: Color {
        color(dark ? .white : Color(red: 0.025, green: 0.09, blue: 0.18),
              Color(red: 0.08, green: 0.16, blue: 0.12), .white, .white)
    }
    var sleep: Color {
        color(dark ? Color(red: 0.78, green: 0.74, blue: 1) : Color(red: 0.23, green: 0.21, blue: 0.64),
              Color(red: 0.32, green: 0.29, blue: 0.51), .white, Color(red: 0.87, green: 0.77, blue: 1))
    }
    var pulse: Color {
        color(dark ? Color(red: 1, green: 0.51, blue: 0.61) : Color(red: 0.75, green: 0.05, blue: 0.20),
              Color(red: 0.66, green: 0.23, blue: 0.12), .white, Color(red: 1, green: 0.62, blue: 0.65))
    }
    var warning: Color {
        guard fullColor, style != .clear else { return .primary }
        return dark ? Color(red: 1, green: 0.89, blue: 0.64) : Color(red: 0.55, green: 0.18, blue: 0)
    }
}

struct Paper: View {
    var appearance: RunAppearance = .track
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        if appearance == .clear {
            // macOS replaces this removable tint with its own glass in accented mode.
            (scheme == .dark ? Color.black : Color.white)
                .opacity(reduceTransparency ? 1 : 0.30)
        } else {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    // Keep the most saturated color near the title, away from the small
    // recovery labels along the bottom edge.
    private var colors: [Color] {
        switch appearance {
        case .clear: []
        case .paper:
            [Color(red: 1, green: 0.86, blue: 0.67),
             Color(red: 1, green: 0.97, blue: 0.89),
             Color(red: 0.84, green: 0.89, blue: 0.78)]
        case .graphite:
            [Color(white: 0.31), Color(white: 0.14), Color(white: 0.035), Color(white: 0.10)]
        case .sunset:
            [Color(red: 0.70, green: 0.24, blue: 0.10),
             Color(red: 0.54, green: 0.09, blue: 0.28),
             Color(red: 0.29, green: 0.09, blue: 0.38),
             Color(red: 0.11, green: 0.08, blue: 0.30)]
        case .track, .useApp:
            if scheme == .dark {
                [Color(red: 0.01, green: 0.32, blue: 0.38),
                 Color(red: 0.03, green: 0.15, blue: 0.30),
                 Color(red: 0.035, green: 0.05, blue: 0.14)]
            } else {
                [Color(red: 0.49, green: 0.88, blue: 0.98),
                 Color(red: 0.90, green: 0.96, blue: 1),
                 Color(red: 0.81, green: 0.81, blue: 1)]
            }
        }
    }
}

// Keep the type, map and gradient in one replacement view. A separate system
// background can otherwise fade at a different rate from the foreground.
struct StyledFace: View {
    let value: Snapshot?
    let now: Date
    let medium: Bool
    let options: WidgetOptions
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        Face(value: value, now: now, medium: medium, options: options)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if rendering == .fullColor && showsBackground {
                    Paper(appearance: options.appearance)
                }
            }
            .id(options)
            .transition(.identity)
            .contentTransition(.identity)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
    }
}

struct Face: View {
    let value: Snapshot?
    let now: Date
    let medium: Bool
    var options = WidgetOptions()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    private var palette: Palette {
        Palette(dark: options.appearance.dark(scheme), style: options.appearance,
                fullColor: rendering == .fullColor && showsBackground)
    }
    private var stale: Bool { value.map { now >= $0.expires } ?? false }
    private var status: String {
        guard let value else { return "Set up" }
        if stale { return value.sample ? "Sample · stale" : "Stale" }
        if value.sample { return value.last?.isRide == true ? "Sample · Ride" : "Sample" }
        guard let activity = value.last else { return value.latestActivity == true ? "No activity" : "No run" }
        return activity.sport == "running" ? "Last run" : activity.title
    }
    private func distanceText(_ miles: Double?, digits: Int = 1) -> String {
        guard let miles else { return "—" }
        return options.units.convert(miles: miles).formatted(.number.precision(.fractionLength(digits)))
    }
    private var unit: String { options.units.symbol }
    private var typeface: Font.Design { options.appearance.typeface }
    private var isClear: Bool { options.appearance == .clear }
    private var distanceWeight: Font.Weight {
        if isClear { return .regular }
        return options.appearance == .sunset ? .bold : .semibold
    }
    private let weekTitle = "This week"
    private var weeklyDistance: String { distanceText(value?.weeklyTotal(at: now)) }
    private var bars: [Double?] {
        guard let value, now < value.weekEnd else { return [] }
        return value.week
    }

    var body: some View {
        Group {
            if let value {
                if medium { expanded(value) }
                else { compact(value) }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    runLabel
                    Spacer()
                    Text("Connect Garmin").lineLimit(2).font(.headline)
                    Text("Click to get started").foregroundStyle(palette.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(palette.ink)
        .font(.system(size: 12, weight: .medium, design: .rounded))
        .lineLimit(1).minimumScaleFactor(0.72)
        .padding(.horizontal, medium ? 16 : 12)
        .padding(.top, medium ? 13 : 10)
        .padding(.bottom, medium ? 12 : 11)
        .privacySensitive(value?.sample == false)
    }

    private var runLabel: some View {
        // Typography and the shape of the map still distinguish the looks
        // when macOS removes the container background or tints every glyph.
        let graphite = options.appearance == .graphite
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(status)
                .textCase(graphite ? .uppercase : nil)
                .font(.system(size: 12, weight: .semibold))
                .tracking(graphite ? 0.45 : 0)
                .foregroundStyle(stale ? palette.warning : palette.ice)
                .widgetAccentable()
            if let value, !value.sample, let last = value.last {
                Text(Snapshot.dateLabel(String(last.startTimeLocal.prefix(10))))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.muted)
            }
        }
    }

    private func distance(_ snapshot: Snapshot) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: medium ? 4 : 3) {
            Text(snapshot.last?.distanceValue(options.units) ?? "—")
                .font(.system(size: medium ? 42 : 29, weight: distanceWeight, design: typeface))
                .italic(options.appearance == .sunset)
                .tracking(medium ? -1.0 : -0.5)
                .minimumScaleFactor(0.43)
            Text(snapshot.last?.distanceUnit(options.units) ?? unit).font(.system(size: medium ? 16 : 11, weight: .medium))
                .foregroundStyle(palette.muted)
        }.accessibilityElement(children: .combine)
            .accessibilityLabel("\(snapshot.last?.title ?? status), \(snapshot.last?.distanceValue(options.units) ?? "—") \(snapshot.last?.distanceUnit(options.units) ?? unit)")
    }

    private func performance(_ snapshot: Snapshot) -> some View {
        HStack(spacing: 3) {
            if !isClear { Image(systemName: "speedometer").foregroundStyle(palette.ice).font(.system(size: 11)) }
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(snapshot.last?.rate(options.units).value ?? "—")
                Text(snapshot.last?.rate(options.units).unit ?? "/" + unit).font(.system(size: 11)).foregroundStyle(palette.muted)
            }
            if isClear {
                Text("·").foregroundStyle(palette.muted).padding(.horizontal, 2)
            } else {
                Spacer(minLength: 1)
                Image(systemName: "stopwatch").foregroundStyle(palette.ice).font(.system(size: 11))
            }
            Text(snapshot.last?.time ?? "—")
        }.font(.system(size: 13, weight: isClear ? .medium : .semibold))
            .monospacedDigit().accessibilityElement(children: .combine)
    }

    private func compact(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            if let activity = snapshot.last, !snapshot.hasRoute {
                workoutSummary(activity, sample: snapshot.sample)
            } else {
                compactWithMap(snapshot)
            }
            compactWeek(snapshot)
        }
    }

    private func compactWithMap(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    compactLabel(snapshot)
                    distance(snapshot).frame(height: 28)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(snapshot.last?.rate(options.units).value ?? "—").fontWeight(.semibold)
                        Text(snapshot.last?.rate(options.units).unit ?? "/" + unit).font(.system(size: 10)).foregroundStyle(palette.muted)
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "stopwatch").font(.system(size: 9))
                        Text(snapshot.last?.time ?? "—")
                    }.foregroundStyle(palette.muted)
                }.font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .fixedSize().padding(.bottom, 2)
                    .accessibilityElement(children: .combine)
            }
            map(snapshot).padding(.vertical, 4)
        }
    }

    private func compactWeek(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                if options.showLabels {
                    Text(weekTitle).foregroundStyle(palette.muted).font(.system(size: 10.5, weight: .medium))
                } else {
                    weekIcon
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(weeklyDistance).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    Text(unit).foregroundStyle(palette.muted).font(.system(size: 10))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(weekTitle) \(weeklyDistance) \(options.units.rawValue)")
            rule.frame(height: 0.6).padding(.vertical, 4).accessibilityHidden(true)
            compactRecovery(snapshot)
        }
    }

    private func compactLabel(_ snapshot: Snapshot) -> some View {
        let date = snapshot.sample ? nil : snapshot.last.map { Snapshot.dateLabel(String($0.startTimeLocal.prefix(10))) }
        let shortTitle = date != nil && !stale ? snapshot.last?.title ?? "Run" : status
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(shortTitle).fontWeight(.semibold).foregroundStyle(stale ? palette.warning : palette.ice)
                .widgetAccentable()
            if let date { Text(date).foregroundStyle(palette.muted) }
        }
        .font(.system(size: 10))
        .frame(height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([status, date].compactMap { $0 }.joined(separator: ", "))
    }

    private func compactRecovery(_ snapshot: Snapshot) -> some View {
        let metrics = options.orderedRecovery
        // Share the day only when every metric comes from that day.
        let shared = snapshot.heartDay.flatMap { day in
            metrics.allSatisfy { $0.sourceDay(snapshot) == day } ? day : nil
        }
        return ViewThatFits(in: .horizontal) {
            recoveryRow(snapshot, metrics, shared, condensed: false)
            recoveryRow(snapshot, metrics, shared, condensed: true)
            // With very wide values, move days below their own readings
            // before a shared weekday can become unreadable or get clipped.
            recoveryRow(snapshot, metrics, nil, condensed: true, stackDates: true)
        }
    }

    private func recoveryRow(_ snapshot: Snapshot, _ metrics: [RecoveryMetric],
                             _ shared: String?, condensed: Bool, stackDates: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if let shared {
                Text(Snapshot.dateLabel(shared, compact: true)).font(.system(size: 9, weight: .medium))
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(palette.muted).accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            ForEach(metrics, id: \.self) { item in
                if item != metrics.first { Spacer(minLength: 0) }
                let layout = stackDates ? AnyLayout(VStackLayout(spacing: 0)) :
                                          AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 2))
                layout {
                    HStack(spacing: 2) {
                        recoveryIcon(item, snapshot).font(.system(size: condensed ? 9 : 10, weight: .medium))
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(item.reading(snapshot))
                            if item == .hrv {
                                Text("ms").font(.system(size: 9)).foregroundStyle(palette.muted)
                            }
                        }
                    }
                    if shared == nil, let day = item.sourceDay(snapshot) {
                        Text(Snapshot.dateLabel(day, compact: true))
                            .font(.system(size: 9)).foregroundStyle(palette.muted)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.datedLabel(snapshot)) \(item.reading(snapshot))\(item == .hrv ? " ms" : "")")
            }
        }
        .font(.system(size: condensed ? 10.5 : 11.5, weight: isClear ? .medium : .semibold))
    }

    // With no geographic route the activity itself gets the full space.
    // Duration becomes the primary value for sessions without distance.
    private func workoutSummary(_ activity: Run, sample: Bool) -> some View {
        let timed = activity.miles == nil
        let rate = activity.rate(options.units)
        let auxiliary = timed ? activity.meanHeart.map(String.init) : rate.value
        let subtitle = sample ? (stale ? "Sample · stale" : "Sample") :
            (stale ? "Stale" : Snapshot.dateLabel(String(activity.startTimeLocal.prefix(10))))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: activity.symbol).accessibilityHidden(true)
                Text(activity.title).fontWeight(.semibold)
                Spacer(minLength: 2)
                Text(subtitle).foregroundStyle(stale ? palette.warning : palette.muted)
                    .font(.system(size: medium ? 12 : 10, weight: .medium))
                    .layoutPriority(1)
            }
            .font(.system(size: medium ? 14 : 11))
            .foregroundStyle(palette.ice)
            Spacer(minLength: 1)
            let layout = medium ? AnyLayout(HStackLayout(alignment: .center, spacing: 10)) :
                                  AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            layout {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(timed ? activity.time : activity.distanceValue(options.units))
                        .font(.system(size: medium ? 46 : 34, weight: distanceWeight, design: typeface))
                        .tracking(-1).italic(options.appearance == .sunset)
                        .minimumScaleFactor(0.45)
                    if !timed {
                        Text(activity.distanceUnit(options.units))
                            .font(.system(size: medium ? 17 : 12, weight: .medium)).foregroundStyle(palette.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if auxiliary != nil || !timed {
                    let details = medium ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5)) :
                                           AnyLayout(HStackLayout(spacing: 4))
                    details {
                        if let auxiliary {
                            HStack(spacing: 3) {
                                Image(systemName: timed ? "heart.fill" : "speedometer")
                                    .foregroundStyle(timed ? palette.pulse : palette.ice)
                                    .font(.system(size: medium ? 14 : 10))
                                Text(auxiliary)
                                Text(timed ? "avg bpm" : rate.unit)
                                    .foregroundStyle(palette.muted).font(.system(size: medium ? 12 : 10))
                            }.accessibilityElement(children: .combine)
                        }
                        if !timed {
                            if !medium { Spacer(minLength: 0) }
                            HStack(spacing: 4) {
                                Image(systemName: "stopwatch").foregroundStyle(palette.ice)
                                    .font(.system(size: medium ? 14 : 10))
                                Text(activity.time)
                            }.accessibilityElement(children: .combine)
                        }
                    }
                    .font(.system(size: medium ? 20 : 12, weight: .semibold, design: typeface))
                    .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 1)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func expanded(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            if let activity = snapshot.last, !snapshot.hasRoute {
                workoutSummary(activity, sample: snapshot.sample)
            } else {
                mappedSummary(snapshot)
            }
            rule.frame(height: 0.7).padding(.vertical, 7).accessibilityHidden(true)
            expandedRecovery(snapshot)
        }
    }

    private func mappedSummary(_ snapshot: Snapshot) -> some View {
        GeometryReader { proxy in
                let left = max(110, min(proxy.size.width * 0.43, 155))
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        runLabel
                        Spacer(minLength: 0)
                        distance(snapshot)
                        Spacer(minLength: 1)
                        performance(snapshot)
                    }.frame(width: left, alignment: .leading)
                    map(snapshot)
                }
        }
    }

    private func expandedRecovery(_ snapshot: Snapshot) -> some View {
        HStack(alignment: .top, spacing: 6) {
                metric(weekTitle, weeklyDistance, unit: unit) { weekIcon }
                ForEach(options.orderedRecovery, id: \.self) { item in
                    if !options.showLabels { Spacer(minLength: 0) }
                    let day = item.sourceDay(snapshot)
                    let title = item == .sleepScore && day != nil ? "Sleep" : item.label
                    metric(title, item.reading(snapshot), unit: item == .hrv ? "ms" : nil, day: day) {
                        recoveryIcon(item, snapshot)
                    }
                    .accessibilityLabel("\(item.datedLabel(snapshot)) \(item.reading(snapshot))\(item == .hrv ? " ms" : "")")
                }
        }
    }

    private func map(_ snapshot: Snapshot) -> some View {
        RouteMap(snapshot: snapshot, accent: palette.ice, routeColor: options.routeColor, style: options.appearance)
    }

    @ViewBuilder private var rule: some View {
        switch options.appearance {
        case .clear: Color.clear
        case .graphite:
            Canvas { [color = palette.muted.opacity(0.60)] context, size in
                var line = Path()
                line.move(to: CGPoint(x: 0, y: size.height / 2))
                line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
        case .paper:
            Rectangle().fill(palette.ice.opacity(0.40))
        case .sunset, .track, .useApp:
            LinearGradient(colors: [palette.ice.opacity(0.60), palette.muted.opacity(0.20), palette.sleep.opacity(0.45)],
                           startPoint: .leading, endPoint: .trailing)
        }
    }

    @ViewBuilder private var weekIcon: some View {
        let week = bars
        // An empty bar chart looks like a dash, especially without a caption.
        if week.contains(where: { ($0 ?? 0) > 0 }) {
            WeekBars(week: week, color: palette.blue).frame(width: medium ? 17 : 27, height: 12)
        } else {
            Image(systemName: "calendar").foregroundStyle(palette.blue)
        }
    }

    @ViewBuilder private func recoveryIcon(_ item: RecoveryMetric, _ snapshot: Snapshot) -> some View {
        switch item {
        case .restingHeart: Image(systemName: "heart.fill").foregroundStyle(palette.pulse)
        case .hrv: Image(systemName: "waveform.path.ecg").foregroundStyle(palette.ice)
        case .sleepScore:
            if medium { SleepRing(score: snapshot.sleepScore, color: palette.sleep) }
            else { Image(systemName: "moon.fill").foregroundStyle(palette.sleep) }
        }
    }

    private func metric<Icon: View>(_ title: String, _ reading: String, unit: String? = nil,
                                    day: String? = nil, @ViewBuilder icon: () -> Icon) -> some View {
        let weekday = day.map { Snapshot.dateLabel($0, compact: true) }
        let caption = options.showLabels ? [title, weekday].compactMap { $0 }.joined(separator: " · ") : weekday
        return VStack(alignment: options.showLabels ? .leading : .center, spacing: 2) {
            HStack(spacing: 3) {
                icon().font(.system(size: 12, weight: .medium))
                    .opacity(isClear ? 0.85 : 1).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(reading).font(.system(size: isClear ? 17 : 16, weight: isClear ? .medium : .semibold))
                    if let unit { Text(unit).foregroundStyle(palette.muted).font(.system(size: 10)) }
                }
            }.frame(height: 19)
            if let caption { Text(caption).font(.system(size: 10.5)).foregroundStyle(palette.muted) }
        }.frame(maxWidth: options.showLabels ? .infinity : nil, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title) \(reading) \(unit ?? "")")
    }
}

private struct SleepRing: View {
    let score: Int?
    let color: Color
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.23), lineWidth: 1.8)
            Circle().trim(from: 0, to: CGFloat(score ?? 0) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round)).rotationEffect(.degrees(-90))
            Image(systemName: "moon.fill").font(.system(size: 7))
        }.foregroundStyle(color).frame(width: 15, height: 15)
    }
}

private struct WeekBars: View {
    let week: [Double?]
    let color: Color
    var body: some View {
        let peak = max(0.1, week.compactMap { $0 }.max() ?? 0)
        return GeometryReader { bounds in
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(0..<7, id: \.self) { index in
                    let n = week.indices.contains(index) ? week[index] ?? 0 : 0
                    Capsule().fill(color.opacity(n == 0 ? 0.4 : 1))
                        .frame(height: max(2, bounds.size.height * n / peak))
                }
            }.frame(height: bounds.size.height, alignment: .bottom)
        }.accessibilityHidden(true)
    }
}

struct RouteMap: View {
    let snapshot: Snapshot
    let accent: Color
    var routeColor: RouteColor = .cyan
    var style: RunAppearance = .track
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering

    private var cornerRadius: CGFloat {
        switch style {
        case .useApp, .track: 12
        case .paper: 7
        case .graphite: 4
        case .sunset: 20
        case .clear: 9
        }
    }

    var body: some View {
        let track = snapshot.track ?? []
        let image = snapshot.streetImage.map { NSImage(cgImage: $0, size: .zero) }
        let dark = style.dark(scheme)
        let tinted = rendering != .fullColor
        GeometryReader { box in
            let height = min(box.size.width / 2, box.size.height)
            ZStack {
                if track.count > 1 {
                    Group {
                        if let image {
                            if #available(macOS 15, *) {
                                Image(nsImage: image).resizable()
                                    .widgetAccentedRenderingMode(style == .clear ? .desaturated : .fullColor)
                                    .scaledToFit()
                            } else {
                                Image(nsImage: image).resizable().scaledToFit()
                            }
                        } else if snapshot.sample {
                            SampleStreets(dark: dark, tinted: tinted, minimal: style == .clear)
                        } else if style != .clear {
                            Rectangle().fill(accent.opacity(0.055))
                        }
                    }
                    .opacity(image == nil ? 1 : tinted ? 0.65 : style == .clear ? 0.78 : 1)
                    .mask {
                        if style == .clear {
                            // Soften just the edges of the streets. Never fade the route.
                            RoundedRectangle(cornerRadius: 8).inset(by: 3).blur(radius: 4)
                        } else { Rectangle() }
                    }
                    let route = RouteStroke(track: track, luminous: image != nil || dark,
                                            color: routeColor, minimal: style == .clear)
                    if #available(macOS 15, *), tinted {
                        ColoredRoute(route: route, height: height)
                    } else {
                        route
                    }
                } else {
                    Rectangle().fill(accent.opacity(0.055))
                    Label("No GPS route", systemImage: "map").foregroundStyle(accent)
                }
            }
            .frame(width: height * 2, height: height)
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                if style != .clear {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(accent.opacity(0.24), lineWidth: 0.65)
                }
            }
            .frame(width: box.size.width, height: box.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(track.count < 2 ? "No GPS route" : image != nil ? "Street map" : snapshot.sample ? "Sample route" : "Last run route")
    }
}

// Preserve the selected route hue in accented widgets. Keep the map on its own
// layer so its styling and the saved street image never depend on the line color.
@available(macOS 15, *)
private struct ColoredRoute: View {
    let route: RouteStroke
    let height: CGFloat
    private var image: CGImage? {
        guard height > 0, height.isFinite, height <= 512 else { return nil }
        let renderer = ImageRenderer(content: route.frame(width: height * 2, height: height))
        renderer.scale = 2
        return renderer.cgImage
    }
    var body: some View {
        if let image {
            Image(decorative: image, scale: 2).resizable()
                .widgetAccentedRenderingMode(.fullColor)
        } else {
            route
        }
    }
}

private struct RouteStroke: View {
    let track: [TrackPoint]
    let luminous: Bool
    let color: RouteColor
    let minimal: Bool
    var body: some View {
        Canvas { context, size in
            let points = track.map { CGPoint(x: size.width * $0.x, y: size.height * $0.y) }
            guard let first = points.first, let last = points.last else { return }
            let ink = color.stroke(luminous: luminous)
            let edge = luminous ? Color(red: 0, green: 0.12, blue: 0.23) : Color.white
            var path = Path()
            path.addLines(points)
            let width: CGFloat = size.width < 140 ? 2.2 : 2.6
            context.stroke(path, with: .color(edge.opacity(0.83)), style: StrokeStyle(lineWidth: width + 1.9, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            func dot(_ p: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r))
            }
            if minimal {
                context.fill(dot(last, 4), with: .color(ink))
                context.fill(dot(last, 2), with: .color(edge))
                return
            }
            context.fill(dot(first, 3.2), with: .color(edge))
            context.stroke(dot(first, 3.2), with: .color(ink), lineWidth: 1.7)
            let end = Color(red: 1, green: 0.64, blue: 0.18)
            context.stroke(dot(last, 6.5), with: .color(end.opacity(0.7)), lineWidth: 1)
            context.fill(dot(last, 4.6), with: .color(edge))
            context.fill(dot(last, 3.4), with: .color(end))
        }
    }
}

// Fictional streets for the labeled sample only. Real routes never use this artwork.
private struct SampleStreets: View {
    let dark: Bool
    let tinted: Bool
    let minimal: Bool
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 130, y: size.height / 65)
            let streetColor = dark ? Color(red: 0.06, green: 0.15, blue: 0.23) : Color(red: 0.84, green: 0.91, blue: 0.96)
            let base = tinted ? Color.primary.opacity(0.07) : streetColor
            if !minimal {
                context.fill(Path(CGRect(x: 0, y: 0, width: 130, height: 65)), with: .color(base))
                context.fill(Path(roundedRect: CGRect(x: 53, y: 23, width: 33, height: 18), cornerRadius: 4), with: .color(.green.opacity(0.23)))
            }
            var stream = Path()
            stream.move(to: CGPoint(x: 78, y: 72))
            stream.addCurve(to: CGPoint(x: 140, y: 21), control1: CGPoint(x: 97, y: 38), control2: CGPoint(x: 117, y: 62))
            if !minimal { context.stroke(stream, with: .color(.cyan.opacity(0.3)), lineWidth: 6) }
            let road = tinted || minimal ? Color.primary.opacity(0.22) : Color.white.opacity(dark ? 0.22 : 0.84)
            var blocks = Path()
            for x in stride(from: -10, through: 136, by: 13) {
                blocks.move(to: CGPoint(x: x, y: 0))
                blocks.addLine(to: CGPoint(x: x + 17, y: 65))
            }
            for y in stride(from: 0, through: 100, by: 10) {
                blocks.move(to: CGPoint(x: 0, y: y))
                blocks.addLine(to: CGPoint(x: 130, y: y - 34))
            }
            context.stroke(blocks, with: .color(road), lineWidth: 0.9)
            var main = Path()
            main.move(to: CGPoint(x: -2, y: 27))
            main.addCurve(to: CGPoint(x: 133, y: 16), control1: CGPoint(x: 39, y: 8), control2: CGPoint(x: 69, y: 57))
            context.stroke(main, with: .color(road), lineWidth: 2.4)
        }
    }
}
