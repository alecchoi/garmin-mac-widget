import SwiftUI
import WidgetKit

private struct Palette {
    let dark: Bool
    let style: RunAppearance
    private func color(_ track: Color, _ paper: Color, _ graphite: Color, _ sunset: Color) -> Color {
        switch style {
        case .useApp, .track: track
        case .paper: paper
        case .graphite: graphite
        case .sunset: sunset
        }
    }
    var ice: Color {
        color(dark ? Color(red: 0.34, green: 0.92, blue: 1) : Color(red: 0.01, green: 0.37, blue: 0.59),
              Color(red: 0.04, green: 0.34, blue: 0.26), .white, Color(red: 1, green: 0.82, blue: 0.53))
    }
    var blue: Color { color(dark ? Color(red: 0.25, green: 0.65, blue: 1) : .blue, ice, .white, ice) }
    var muted: Color {
        color(dark ? Color(red: 0.67, green: 0.77, blue: 0.87) : Color(red: 0.28, green: 0.37, blue: 0.46),
              Color(red: 0.33, green: 0.33, blue: 0.27), Color(white: 0.77), Color(red: 1, green: 0.84, blue: 0.82))
    }
    var ink: Color {
        color(dark ? .white : Color(red: 0.025, green: 0.09, blue: 0.18),
              Color(red: 0.08, green: 0.16, blue: 0.12), .white, .white)
    }
    var sleep: Color {
        color(dark ? Color(red: 0.73, green: 0.67, blue: 1) : .indigo,
              Color(red: 0.32, green: 0.29, blue: 0.51), .white, Color(red: 0.87, green: 0.77, blue: 1))
    }
    var pulse: Color {
        color(dark ? Color(red: 1, green: 0.43, blue: 0.54) : .pink,
              Color(red: 0.66, green: 0.23, blue: 0.12), .white, Color(red: 1, green: 0.62, blue: 0.65))
    }
    var warning: Color { dark ? Color(red: 1, green: 0.73, blue: 0.34) : Color(red: 0.64, green: 0.27, blue: 0) }
}

struct Paper: View {
    var appearance: RunAppearance = .track
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        switch appearance {
        case .paper:
            Color(red: 0.985, green: 0.963, blue: 0.906)
        case .graphite:
            LinearGradient(colors: [Color(white: 0.12), Color(white: 0.025)],
                           startPoint: .top, endPoint: .bottom)
        case .sunset:
            ZStack {
                LinearGradient(colors: [Color(red: 0.47, green: 0.15, blue: 0.25),
                                        Color(red: 0.24, green: 0.095, blue: 0.28),
                                        Color(red: 0.095, green: 0.07, blue: 0.21)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [.orange.opacity(0.29), .clear],
                               center: .top, startRadius: 0, endRadius: 126)
            }
        case .track, .useApp:
            track(dark)
        }
    }
    private func track(_ dark: Bool) -> some View {
        ZStack {
            LinearGradient(colors: dark
                           ? [Color(red: 0.047, green: 0.105, blue: 0.17), Color(red: 0.014, green: 0.033, blue: 0.075)]
                           : [Color(red: 0.91, green: 0.96, blue: 1), Color(red: 0.99, green: 0.995, blue: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.cyan.opacity(dark ? 0.15 : 0.09), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 115)
        }
    }
}

struct Face: View {
    let value: Snapshot?
    let now: Date
    let medium: Bool
    var options = WidgetOptions()
    @Environment(\.colorScheme) private var scheme
    private var palette: Palette { Palette(dark: options.appearance.dark(scheme), style: options.appearance) }
    private var stale: Bool { value.map { now >= $0.expires } ?? false }
    private var status: String {
        guard let value else { return "Set up" }
        if stale { return value.sample ? "Sample · stale" : "Stale" }
        if value.sample { return "Sample" }
        if let last = value.last {
            let day = String(last.startTimeLocal.prefix(10))
            if day != Snapshot.dates(now).last {
                return Snapshot.dateLabel(day)
            }
        }
        return "Last run"
    }
    private func distanceText(_ miles: Double?, digits: Int = 1) -> String {
        guard let miles else { return "—" }
        return options.units.convert(miles: miles).formatted(.number.precision(.fractionLength(digits)))
    }
    private var unit: String { options.units.symbol }
    private let weekTitle = "Since Monday"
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
        .padding(.horizontal, medium ? 14 : 11)
        .padding(.top, medium ? 12 : 7)
        .padding(.bottom, medium ? 11 : 9)
        .privacySensitive(value?.sample == false)
    }

    private var runLabel: some View {
        let accent = stale ? palette.warning : palette.ice
        return HStack(spacing: medium ? 6 : 4) {
            TrackBadge()
                .frame(width: medium ? 28 : 23, height: medium ? 28 : 23)
                .accessibilityHidden(true)
            Group {
                if value?.sample == false {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Garmin").font(.system(size: medium ? 12 : 10, weight: .bold))
                        Text(status).font(.system(size: medium ? 10.5 : 9, weight: .medium))
                            .foregroundStyle(stale ? palette.warning : palette.muted)
                    }
                } else if !medium && stale && value?.sample == true {
                    Text("Sample\nstale").lineLimit(2).font(.system(size: 9, weight: .semibold))
                } else {
                    Text(status).font(.system(size: medium ? 12 : 10.5, weight: .semibold, design: .rounded))
                        .tracking(0.1)
                }
            }.foregroundStyle(accent).widgetAccentable()
        }
    }

    private func distance(_ snapshot: Snapshot) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: medium ? 4 : 2) {
            Text(distanceText(snapshot.last?.miles, digits: 2))
                .font(.system(size: medium ? 42 : 23, weight: .semibold, design: options.appearance.typeface))
                .italic(options.appearance == .sunset)
                .tracking(medium ? -1.5 : -0.7)
            Text(unit).font(.system(size: medium ? 17 : 11, weight: .medium, design: .rounded))
                .foregroundStyle(palette.muted)
        }.accessibilityElement(children: .combine)
            .accessibilityLabel("Last run, \(distanceText(snapshot.last?.miles, digits: 2)) \(options.units.rawValue)")
    }

    private func performance(_ snapshot: Snapshot) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "speedometer").foregroundStyle(palette.ice).font(.system(size: 10))
            Text((snapshot.last?.pace(in: options.units) ?? "—") + "/" + unit)
            Spacer(minLength: 4)
            Image(systemName: "stopwatch").foregroundStyle(palette.ice).font(.system(size: 10))
            Text(snapshot.last?.time ?? "—")
        }.font(.system(size: medium ? 12 : 11.5, weight: .semibold, design: .rounded))
            .monospacedDigit().accessibilityElement(children: .combine)
    }

    private func compact(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 2) {
                runLabel
                Spacer(minLength: 0)
                distance(snapshot)
            }
            RouteMap(snapshot: snapshot, accent: palette.ice, routeColor: options.routeColor)
            performance(snapshot)
            HStack(spacing: 4) {
                WeekBars(week: bars, color: palette.blue).frame(width: 18, height: 10)
                Text(weekTitle).foregroundStyle(palette.muted).font(.system(size: 10, weight: .medium))
                Spacer(minLength: 0)
                Text("\(weeklyDistance) \(unit)")
            }.font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(weekTitle) \(weeklyDistance) \(options.units.rawValue)")
            compactRecovery(snapshot)
        }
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
        }
    }

    private func recoveryRow(_ snapshot: Snapshot, _ metrics: [RecoveryMetric],
                             _ shared: String?, condensed: Bool) -> some View {
        HStack(spacing: 1) {
            if let shared {
                Text(Snapshot.dateLabel(shared, compact: true)).font(.system(size: 9, weight: .medium))
                    .foregroundStyle(palette.muted).accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            ForEach(metrics, id: \.self) { item in
                if item != metrics.first { Spacer(minLength: 0) }
                HStack(spacing: 1.5) {
                    recoveryIcon(item, snapshot).font(.system(size: condensed ? 9 : 10, weight: .semibold))
                    Text(item.reading(snapshot))
                    if item == .hrv && !condensed {
                        Text("ms").font(.system(size: 9, weight: .medium)).foregroundStyle(palette.muted)
                    }
                    if shared == nil, let day = item.sourceDay(snapshot) {
                        Text(Snapshot.dateLabel(day, compact: true))
                            .font(.system(size: 8, weight: .medium)).foregroundStyle(palette.muted)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.datedLabel(snapshot)) \(item.reading(snapshot))\(item == .hrv ? " ms" : "")")
            }
        }
        .font(.system(size: condensed ? 10.5 : 11.5, weight: .semibold, design: .rounded))
    }

    private func expanded(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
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
                    RouteMap(snapshot: snapshot, accent: palette.ice, routeColor: options.routeColor)
                }
            }
            Rectangle().fill(LinearGradient(colors: [palette.ice.opacity(0.48), palette.muted.opacity(0.23), palette.ice.opacity(0.17)], startPoint: .leading, endPoint: .trailing))
                .frame(height: 0.6).padding(.vertical, 7).accessibilityHidden(true)
            HStack(spacing: 0) {
                metric(weekTitle, weeklyDistance, unit: unit) {
                    WeekBars(week: bars, color: palette.blue).frame(width: 19, height: 12)
                }
                ForEach(options.orderedRecovery, id: \.self) { item in
                    metric(item.datedLabel(snapshot), item.reading(snapshot), unit: item == .hrv ? "ms" : nil) {
                        recoveryIcon(item, snapshot)
                    }
                }
            }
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

    private func metric<Icon: View>(_ title: String, _ reading: String, unit: String? = nil, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                icon().font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    Text(reading).font(.system(size: 16, weight: .semibold, design: .rounded))
                    if let unit { Text(unit).foregroundStyle(palette.muted).font(.system(size: 10, weight: .medium)) }
                }
            }
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            .accessibilityLabel("\(title) \(reading) \(unit ?? "")")
    }
}

struct TrackBadge: View {
    // Resolve inside the running host or extension, including offline timelines.
    static let artwork = Bundle.main.url(forResource: "TrackBadge", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        if let artwork = Self.artwork {
            if #available(macOS 15, *) {
                Image(nsImage: artwork).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit()
            } else {
                Image(nsImage: artwork).resizable().scaledToFit()
            }
        } else {
            Image(systemName: "figure.run.circle.fill").resizable().scaledToFit()
        }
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var rendering

    var body: some View {
        let track = snapshot.track ?? []
        let image = snapshot.streetImage.map { NSImage(cgImage: $0, size: .zero) }
        GeometryReader { box in
            let height = min(box.size.width / 2, box.size.height)
            ZStack {
                if track.count > 1 {
                    if let image {
                        if #available(macOS 15, *) {
                            Image(nsImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit()
                        } else {
                            Image(nsImage: image).resizable().scaledToFit()
                        }
                    } else if snapshot.sample {
                        SampleStreets()
                    } else {
                        Rectangle().fill(accent.opacity(0.055))
                    }
                    RouteStroke(track: track, luminous: image != nil || scheme == .dark,
                                tinted: rendering != .fullColor, color: routeColor)
                } else {
                    Rectangle().fill(accent.opacity(0.055))
                    Label("No GPS route", systemImage: "map").foregroundStyle(.secondary)
                }
            }
            .frame(width: height * 2, height: height)
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent.opacity(0.24), lineWidth: 0.65)
            }
            .frame(width: box.size.width, height: box.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(track.count < 2 ? "No GPS route" : image != nil ? "Street map" : snapshot.sample ? "Sample route" : "Last run route")
    }
}

private struct RouteStroke: View {
    let track: [TrackPoint]
    let luminous: Bool
    let tinted: Bool
    let color: RouteColor
    var body: some View {
        Canvas { context, size in
            let points = track.map { CGPoint(x: size.width * $0.x, y: size.height * $0.y) }
            guard let first = points.first, let last = points.last else { return }
            let ink = color.stroke(luminous: luminous)
            let edge = luminous ? Color(red: 0, green: 0.12, blue: 0.23) : Color.white
            let section = size.width / 2
            // Small registration marks sit on the edge, leaving street labels visible.
            var ticks = Path()
            for i in -4...4 {
                let x = section + CGFloat(i) * 4
                let h: CGFloat = i == 0 ? 5 : (i % 2 == 0 ? 3 : 2)
                ticks.move(to: CGPoint(x: x, y: 0))
                ticks.addLine(to: CGPoint(x: x, y: h))
                ticks.move(to: CGPoint(x: x, y: size.height))
                ticks.addLine(to: CGPoint(x: x, y: size.height - h))
            }
            context.stroke(ticks, with: .color(ink.opacity(0.56)), lineWidth: 0.9)
            var path = Path()
            path.addLines(points)
            let width: CGFloat = size.width < 140 ? 2.2 : 2.6
            if !tinted {
                context.stroke(path, with: .color(edge.opacity(0.83)), style: StrokeStyle(lineWidth: width + 1.9, lineCap: .round, lineJoin: .round))
            }
            context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            func dot(_ p: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r))
            }
            if !tinted { context.fill(dot(first, 3.2), with: .color(edge)) }
            context.stroke(dot(first, 3.2), with: .color(ink), lineWidth: 1.7)
            let end = Color(red: 1, green: 0.64, blue: 0.18)
            context.stroke(dot(last, 6.5), with: .color(end.opacity(0.7)), lineWidth: 1)
            if !tinted { context.fill(dot(last, 4.6), with: .color(edge)) }
            context.fill(dot(last, 3.4), with: .color(end))
        }
    }
}

// Fictional streets for the labeled sample only. Real routes never use this artwork.
private struct SampleStreets: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let dark = scheme == .dark
            context.scaleBy(x: size.width / 130, y: size.height / 65)
            let base = dark ? Color(red: 0.06, green: 0.15, blue: 0.23) : Color(red: 0.84, green: 0.91, blue: 0.96)
            context.fill(Path(CGRect(x: 0, y: 0, width: 130, height: 65)), with: .color(base))
            context.fill(Path(roundedRect: CGRect(x: 53, y: 23, width: 33, height: 18), cornerRadius: 4), with: .color(.green.opacity(0.23)))
            var stream = Path()
            stream.move(to: CGPoint(x: 78, y: 72))
            stream.addCurve(to: CGPoint(x: 140, y: 21), control1: CGPoint(x: 97, y: 38), control2: CGPoint(x: 117, y: 62))
            context.stroke(stream, with: .color(.cyan.opacity(0.3)), lineWidth: 6)
            let road = Color.white.opacity(dark ? 0.22 : 0.84)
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
