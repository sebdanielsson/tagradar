import SwiftUI

/// `TrainGlance` drawn for arm's length: the Live Activity's small family (the CarPlay Dashboard, the
/// Apple Watch Smart Stack) and the small saved-train widget in CarPlay and StandBy. Three lines, the
/// middle one the biggest: how long until the train leaves (or arrives), in the delay's colour; the
/// widget adds a fourth with the drive to the station, when it has one.
/// Nothing to tap — CarPlay cannot open the app from either — and minutes rather than a ticking
/// seconds counter, which only distracts a driver.
struct TrainGlanceView: View {
    let glance: TrainGlance
    /// Updates have stopped arriving: the countdown is dimmed and the footer says how old it is.
    var isStale = false
    /// The drive to the boarding station, shown while the train has not left and the estimate is fresh.
    var spare: TimeToSpare?
    /// When the view is drawn: a widget's entry date, or now for a Live Activity. Read once, so the
    /// countdown's range cannot start after the target the check before it passed.
    var now: Date = .now

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            hero
                .font(.title2.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            footer
            if let spare, glance.phase == .departure, spare.isFresh(at: now), now < spare.departure {
                DriveLine(spare: spare, now: now)
                    .font(.caption)
            }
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
            Countdown(
                target: glance.target,
                delay: glance.delay,
                past: glance.phase == .departure ? "Departing now" : "Arriving now",
                isStale: isStale,
                now: now
            )
        case .arrived:
            Text("Arrived").foregroundStyle(.green)
        case .canceled:
            Text("Canceled").foregroundStyle(.red)
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if isStale {
                Text("Updated \(Format.clock(glance.updatedAt))").foregroundStyle(.secondary)
            } else {
                switch glance.phase {
                case .departure:
                    Text("Departs").foregroundStyle(.secondary)
                case .arrival:
                    Text("Arrives").foregroundStyle(.secondary)
                case .arrived, .canceled:
                    EmptyView()
                }
            }
            TimePair(planned: glance.planned, expected: glance.expected, canceled: glance.phase == .canceled, font: .caption)
        }
        .font(.caption)
        .lineLimit(1)
    }
}

/// The time left until `target`, kept current by the system with no update or timeline; see
/// `TrainGlance.countdownFormat`. A view cannot redraw by itself when the moment comes, so a target
/// already gone by when it is drawn reads `past` instead, and no target at all reads a dash. Plain
/// while on time, so colour means something: orange or red once the train is late; dimmed when
/// stale, since the estimate it counts towards may have moved.
struct Countdown: View {
    let target: Date?
    let delay: TimeInterval?
    let past: LocalizedStringKey
    var isStale = false
    var now: Date = .now

    var body: some View {
        if let target, target > now {
            Text(.currentDate, format: TrainGlance.countdownFormat(from: now, to: target))
                .foregroundStyle(color)
        } else if target != nil {
            Text(past)
                .foregroundStyle(color)
        } else {
            // No time at all, not even the timetable's: nothing to say it is leaving now.
            Text(verbatim: "–")
                .foregroundStyle(.secondary)
        }
    }

    private var color: Color {
        guard !isStale else { return .secondary }
        let severity = DelaySeverity.of(delay: delay, canceled: false)
        return severity == .onTime || severity == .unknown ? .primary : severity.color
    }
}
