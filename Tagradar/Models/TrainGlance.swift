import Foundation
import SwiftUI

/// A followed train boiled down to one moment to count towards, for the places it is read from arm's
/// length: the CarPlay Dashboard and the Apple Watch Smart Stack. Before the train leaves that is its
/// departure from the traveller's boarding stop — the question is how much of a hurry they are in on
/// the way to the station. Once it is under way it is the arrival at their alighting stop, which is
/// also what someone driving to meet the train wants to know.
///
/// Plain values, so the view needs neither ActivityKit nor the network, and the rules can be tested.
struct TrainGlance: Hashable, Sendable {
    enum Phase: Hashable, Sendable {
        case departure, arrival, arrived, canceled
    }

    var phase: Phase
    var ident: String
    /// Where `target` happens: the boarding stop before departure, the alighting stop after.
    var station: String
    var planned: Date?
    var expected: Date?
    /// The platform at `station`, when known.
    var track: String?
    /// When the data was current.
    var updatedAt: Date?

    /// The moment the glance is about: the estimate when there is one, otherwise the timetable.
    var target: Date? {
        expected ?? planned
    }

    /// How far `target` is from the timetable; nil without both times.
    var delay: TimeInterval? {
        guard let planned, let expected else { return nil }
        return expected.timeIntervalSince(planned)
    }

    /// How the glance counts down from `now` to `target`: "12 minutes", "1 hour, 5 minutes" ("12
    /// minuter"), to the minute so it does not tick every second, and stopping at zero when the moment
    /// passes rather than running on into "2 minutes ago" as `.reference(to:)` would.
    static func countdownFormat(from now: Date, to target: Date) -> SystemFormatStyle.Timer {
        .timer(countingDownIn: now ..< max(now, target), showsHours: true, maxFieldCount: 2, maxPrecision: .seconds(60))
    }

    /// Whether there is still something to count down to at `now`. A target already past when the
    /// glance is drawn reads "Departing now" or "Arriving now" until the next update says what
    /// actually happened; one that passes while it is on screen stops the countdown at zero.
    func isCountingDown(at now: Date) -> Bool {
        guard phase == .departure || phase == .arrival, let target else { return false }
        return target > now
    }
}

extension TrainGlance {
    /// The glance for a Live Activity. Goes through the attributes' accessors for the trip's ends, so
    /// a state from an older build, which does not name them, falls back the same way the Lock Screen
    /// banner does.
    init(state: TrainActivityAttributes.ContentState, attributes: TrainActivityAttributes) {
        ident = attributes.ident
        updatedAt = state.updatedAt
        switch state.status {
        case .scheduled:
            phase = .departure
            station = attributes.origin(state)
            planned = attributes.scheduledDeparture(state)
            expected = state.expectedDeparture
            track = state.originTrack
        case .enRoute:
            phase = .arrival
            station = attributes.destination(state)
            planned = attributes.scheduledArrival(state)
            expected = state.expectedArrival
            track = Self.arrivalTrack(state)
        case .arrived:
            phase = .arrived
            station = attributes.destination(state)
            planned = attributes.scheduledArrival(state)
            expected = state.expectedArrival
            track = nil
        case .canceled:
            // Called off after boarding (the alighting stop is canceled): what is lost is the arrival.
            let boarded = state.progress > 0
            phase = .canceled
            station = boarded ? attributes.destination(state) : attributes.origin(state)
            planned = boarded ? attributes.scheduledArrival(state) : attributes.scheduledDeparture(state)
            expected = nil
            track = nil
        }
    }

    /// The glance for a saved train in a widget. Short station names: a small widget has less room
    /// than the Dashboard tile.
    init(snapshot: TrainSnapshot, names: StationNames) {
        ident = snapshot.ident
        updatedAt = snapshot.updatedAt
        switch snapshot.status {
        case .scheduled, nil:
            phase = .departure
            station = names.shortName(snapshot.originSignature)
            planned = snapshot.scheduledDeparture
            expected = snapshot.expectedDeparture
            track = snapshot.originTrack
        case .enRoute:
            phase = .arrival
            station = names.shortName(snapshot.destinationSignature)
            planned = snapshot.scheduledArrival
            expected = snapshot.expectedArrival
            track = Self.arrivalTrack(snapshot)
        case .arrived:
            phase = .arrived
            station = names.shortName(snapshot.destinationSignature)
            planned = snapshot.scheduledArrival
            expected = snapshot.expectedArrival
            track = nil
        case .canceled:
            // Called off after boarding (the alighting stop is canceled): what is lost is the arrival.
            let boarded = snapshot.progress > 0
            phase = .canceled
            station = names.shortName(boarded ? snapshot.destinationSignature : snapshot.originSignature)
            planned = boarded ? snapshot.scheduledArrival : snapshot.scheduledDeparture
            expected = nil
            track = nil
        }
    }

    /// The alighting stop's platform: the next stop's when that is where the trip ends, otherwise
    /// the matching upcoming stop's, if it is among the few the snapshot keeps.
    private static func arrivalTrack(_ snapshot: TrainSnapshot) -> String? {
        guard let destination = snapshot.destinationSignature else { return nil }
        if snapshot.nextStopSignature == destination {
            return snapshot.nextStopTrack
        }
        return snapshot.upcomingStops.last { $0.signature == destination }?.track
    }

    /// The alighting stop's platform, when the state can tell. `upcoming` lists the stops after the
    /// next one, at most `upcomingLimit` of them: when it is empty the next stop is where the trip
    /// ends, and when it is shorter than that its last entry is. A full list may stop short of the end.
    private static func arrivalTrack(_ state: TrainActivityAttributes.ContentState) -> String? {
        if state.upcoming.isEmpty {
            return state.nextStopTrack
        }
        if state.upcoming.count < TrainActivityAttributes.ContentState.upcomingLimit {
            return state.upcoming.last?.track
        }
        return nil
    }
}
