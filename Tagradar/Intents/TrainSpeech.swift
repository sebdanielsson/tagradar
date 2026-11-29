import Foundation
import SwiftUI
import TrafikverketKit

/// A saved train as one sentence for Siri to say: when it leaves (or arrives, once under way), how
/// long that is from now, how late it is and from which track. Spoken, so it is the whole answer
/// on its own — in CarPlay there is nothing else to look at.
enum TrainSpeech {
    static func sentence(for train: TrainSnapshot, names: StationNames, now: Date = .now) -> String {
        let name = train.displayName
        switch train.status {
        case .canceled:
            return String(localized: "\(name) is canceled.")
        case .arrived:
            return String(localized: "\(name) has arrived at \(names.name(train.destinationSignature)).")
        case .enRoute:
            guard let arrival = train.bestArrival else {
                return String(localized: "\(name) is on its way to \(names.name(train.destinationSignature)).")
            }
            let station = names.name(train.destinationSignature)
            var parts = [String(localized: "\(name) arrives at \(station) \(relative(arrival, now: now)), at \(Format.clock(arrival))")]
            parts += lateness(planned: train.scheduledArrival, expected: train.expectedArrival).map { [$0] } ?? []
            return parts.joined(separator: ", ") + "."
        case .scheduled, nil:
            guard let departure = train.bestDeparture else {
                return String(localized: "\(name) has no departure time yet.")
            }
            let station = names.name(train.originSignature)
            // Nothing live loaded (a cold launch on a weak connection): the timetable is all there
            // is, so a departure already past is not "now".
            if train.status == nil, departure < now {
                let clock = Format.clock(departure)
                return String(localized: "\(name) was due to leave \(station) at \(clock). There is no live information right now.")
            }
            var parts = [String(localized: "\(name) leaves \(station) \(relative(departure, now: now)), at \(Format.clock(departure))")]
            parts += lateness(planned: train.scheduledDeparture, expected: train.expectedDeparture).map { [$0] } ?? []
            if let track = train.originTrack {
                parts.append(String(localized: "from track \(track)"))
            }
            return parts.joined(separator: ", ") + "."
        }
    }

    /// "in 35 minutes", "in 1 hour, 59 minutes", "tomorrow": the answer to "how much of a hurry am I in". A
    /// time already past, before the departure or arrival has been reported, reads "now" rather
    /// than "3 minutes ago", as the glance says "Departing now".
    ///
    /// A day or more ahead it names the calendar day ("tomorrow", "in 2 days"): the formatter counts
    /// 24-hour periods, which would call a train 30 hours after a late evening "tomorrow".
    static func relative(_ date: Date, now: Date) -> String {
        let target = max(date, now)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        let ahead = target.timeIntervalSince(now)
        if ahead >= 24 * 3600 {
            let calendar = SwedishTime.calendar
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: target)).day
            return formatter.localizedString(from: DateComponents(day: max(days ?? 1, 1)))
        }
        // Hours and minutes, as the glance counts down: the formatter alone keeps only the largest
        // whole unit, so 1 h 59 min would be "in 1 hour".
        if ahead >= 60 {
            let duration = String(TrainGlance.countdownFormat(from: now, to: target).format(now).characters)
            return String(localized: "in \(duration)")
        }
        return formatter.localizedString(for: target, relativeTo: now)
    }

    /// "4 minutes late", or nothing when the train is on time or early.
    private static func lateness(planned: Date?, expected: Date?) -> String? {
        guard let planned, let expected else { return nil }
        let minutes = Int((expected.timeIntervalSince(planned) / 60).rounded())
        guard minutes >= 1 else { return nil }
        return String(localized: "\(minutes) minutes late")
    }
}
