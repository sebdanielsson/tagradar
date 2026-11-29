import Foundation

/// `LiveActivityController`'s rules as pure functions: tested on their own, and the push server
/// mirrors the cadence and dismissal (server/src).
extension LiveActivityController {
    /// How long until a train in this state is worth looking at again; nil once it is over. The push
    /// server polls on the same cadence (server/src/contentState.ts).
    nonisolated static func refreshInterval(for state: TrainActivityAttributes.ContentState, now: Date = .now) -> TimeInterval? {
        switch state.status {
        case .arrived, .canceled:
            return nil
        case .enRoute:
            return 60
        case .scheduled:
            let departure = state.expectedDeparture ?? .distantFuture
            let untilDeparture = departure.timeIntervalSince(now)
            if untilDeparture < 45 * 60 {
                return 3 * 60
            }
            return min(max(untilDeparture / 4, 10 * 60), 60 * 60)
        }
    }

    /// When a finished activity leaves the Lock Screen: five minutes after the trip's arrival, or at
    /// once when that has passed already; a cancellation stays a while so it is seen. The push
    /// server ends activities the same way (server/src/tick.ts).
    nonisolated static func dismissal(for state: TrainActivityAttributes.ContentState, now: Date = .now) -> Date {
        switch state.status {
        case .arrived:
            max(now, (state.expectedArrival ?? now).addingTimeInterval(5 * 60))
        case .canceled, .scheduled, .enRoute:
            now.addingTimeInterval(15 * 60)
        }
    }

    /// iOS ends a Live Activity eight hours after it starts.
    nonisolated static let activityLifetime: TimeInterval = 8 * 3600

    /// Whether an activity started now would end before the train even leaves: Siri's "Follow my
    /// train" then only answers, rather than start one that is gone by departure and takes the
    /// automatic start's place. A long trip, or one under way, is followed as the Follow button does.
    nonisolated static func isTooEarlyToFollow(_ train: TrainSnapshot, now: Date = .now) -> Bool {
        guard awaitsDeparture(train), let departure = train.bestDeparture else { return false }
        return departure.timeIntervalSince(now) > activityLifetime
    }

    /// Whether Siri should leave the train's start before departure to come rather than follow it
    /// now: an activity started now would be gone before the train arrives, while the scheduled one,
    /// starting later, lasts further into the trip.
    nonisolated static func keepsScheduledStart(_ train: TrainSnapshot, start: Date?, now: Date = .now) -> Bool {
        guard let start, start > now, awaitsDeparture(train), let end = train.bestArrival ?? train.bestDeparture else {
            return false
        }
        return end.timeIntervalSince(now) > activityLifetime
    }

    /// Whether a train can still get a start ahead of departure: it hasn't left, isn't canceled, and
    /// may simply have no journey loaded yet.
    nonisolated static func awaitsDeparture(_ train: TrainSnapshot) -> Bool {
        train.status == .scheduled || train.status == nil
    }

    /// Whether a pending start stays as it is. `train` is nil when the train no longer qualifies
    /// (unsaved, under way, followed, muted, or the setting off), and then it goes; so does a start
    /// that is unknown (a lost record), or that has moved by five minutes or more or names another
    /// stop or track than its alert does. It stays, whatever moved, once a new request is no longer
    /// possible (its start is due within the minute, or the new one would be), and while the train is
    /// known only from its timetable, which says less than when the start was scheduled.
    nonisolated static func keeps(_ entry: ScheduledStart, train: TrainSnapshot?, wanted: Date?, lead: TimeInterval?, now: Date) -> Bool {
        guard let train, entry.start != .distantPast else { return false }
        let soon = now.addingTimeInterval(60)
        if entry.start <= soon {
            return true
        }
        // Known only from its timetable (no journey loaded, as after a cold launch offline): less
        // than when the start was scheduled, so no reason to replace it.
        if train.status == nil {
            return true
        }
        guard let wanted else {
            // Not in the plan although eligible: either a nearer train took its slot (let it go),
            // or its new start is too close to ask for (keep this one, a little off, over none).
            guard let lead, let departure = train.bestDeparture else { return false }
            return departure.addingTimeInterval(-lead) <= soon
        }
        return abs(wanted.timeIntervalSince(entry.start)) < 5 * 60
            && entry.origin == train.originSignature && entry.track == train.originTrack
    }

    /// When each of the next `limit` saved trains should start its activity: `lead` before it leaves.
    /// Only starts still ahead, by a minute at least, and within a day: a start already past is the
    /// user's to make with Follow, and a day out the departure is too likely to move.
    nonisolated static func schedulePlan(
        _ trains: [TrainSnapshot], lead: TimeInterval?, excluding: Set<String>, now: Date, limit: Int = 2
    ) -> [String: Date] {
        guard let lead, lead > 0 else { return [:] }
        let starts = trains.compactMap { train -> (id: String, start: Date)? in
            guard !excluding.contains(train.id), awaitsDeparture(train),
                  let departure = train.bestDeparture else { return nil }
            let start = departure.addingTimeInterval(-lead)
            guard start > now.addingTimeInterval(60), start < now.addingTimeInterval(24 * 3600) else { return nil }
            return (train.id, start)
        }
        let next = starts.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.prefix(limit)
        return Dictionary(next.map { ($0.id, $0.start) }, uniquingKeysWith: { first, _ in first })
    }
}
