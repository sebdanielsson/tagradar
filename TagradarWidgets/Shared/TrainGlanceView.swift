import SwiftUI

/// `TrainGlance` drawn for arm's length: the CarPlay Dashboard and the Apple Watch Smart Stack, the
/// Live Activity's small family. Three lines, the middle one the biggest: how long until the train
/// leaves (or arrives), in the delay's colour. Nothing to tap — CarPlay ignores taps on Live
/// Activities — and minutes rather than a ticking seconds counter, which only distracts a driver.
struct TrainGlanceView: View {
    let glance: TrainGlance

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            hero
                .font(.title2.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Image(systemName: "train.side.front.car")
                .foregroundStyle(.tint)
            Text(glance.ident)
                .fontWeight(.semibold)
                .layoutPriority(1)
            Text(glance.station)
                .foregroundStyle(.secondary)
            Spacer(minLength: 2)
            TrackChip(track: glance.track, compact: true)
        }
        .font(.caption)
        .lineLimit(1)
    }

    @ViewBuilder
    private var hero: some View {
        switch glance.phase {
        case .departure, .arrival:
            if glance.isCountingDown(at: .now), let target = glance.target {
                // "in 12 minutes", kept current by the system with no update or timeline; minutes
                // and hours only, so it does not tick every second.
                Text(.currentDate, format: .reference(to: target, allowedFields: [.hour, .minute]))
                    .foregroundStyle(heroColor)
            } else {
                Text(glance.phase == .departure ? "Departing now" : "Arriving now")
                    .foregroundStyle(heroColor)
            }
        case .arrived:
            Text("Arrived").foregroundStyle(.green)
        case .canceled:
            Text("Canceled").foregroundStyle(.red)
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            switch glance.phase {
            case .departure:
                Text("Departs").foregroundStyle(.secondary)
            case .arrival:
                Text("Arrives").foregroundStyle(.secondary)
            case .arrived, .canceled:
                EmptyView()
            }
            TimePair(planned: glance.planned, expected: glance.expected, canceled: glance.phase == .canceled, font: .caption)
        }
        .font(.caption)
        .lineLimit(1)
    }

    /// Plain while on time, so colour means something: orange or red once the train is late.
    private var heroColor: Color {
        let severity = DelaySeverity.of(delay: glance.delay, canceled: false)
        return severity == .onTime || severity == .unknown ? .primary : severity.color
    }
}
