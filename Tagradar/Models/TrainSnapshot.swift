import Foundation

/// A saved train reduced to plain values: what the widgets and notifications need to render a
/// row without touching SwiftData or the network. Filled from the favorite first, then from a
/// freshly loaded journey when one is available.
struct TrainSnapshot: Hashable, Sendable, Identifiable {
    let id: String
    let ident: String
    let departureDate: Date
    var productName: String?
    var originSignature: String?
    var destinationSignature: String?
    var scheduledDeparture: Date?
    var scheduledArrival: Date?
    /// The user's part of the run; nil means the whole run. All live fields below are relative to it.
    var segment: TripSegment?

    var status: TrainJourney.Status?
    var delay: TimeInterval?
    var expectedDeparture: Date?
    var expectedArrival: Date?
    var originTrack: String?
    var nextStopSignature: String?
    var nextStopPlanned: Date?
    var nextStopExpected: Date?
    var nextStopTrack: String?
    var lastPassedSignature: String?
    var lastPassedTime: Date?
    var progress: Double = 0
    var updatedAt: Date?
    /// Stops after the next one, within the segment.
    var upcomingStops: [UpcomingStop] = []

    struct UpcomingStop: Hashable, Sendable {
        var signature: String
        var expected: Date?
        var track: String?
    }

    init(favorite: FavoriteTrain) {
        id = favorite.id
        ident = favorite.ident
        departureDate = favorite.departureDate
        productName = favorite.productName
        originSignature = favorite.originSignature
        destinationSignature = favorite.destinationSignature
        scheduledDeparture = favorite.scheduledDeparture
        scheduledArrival = favorite.scheduledArrival
        segment = favorite.segment
        if let segment, let boarding = segment.boarding {
            originSignature = boarding
            scheduledDeparture = favorite.boardingTime
        }
        if let segment, let alighting = segment.alighting {
            destinationSignature = alighting
            scheduledArrival = favorite.alightingTime
        }
    }

    init(journey: TrainJourney, segment: TripSegment? = nil) {
        id = journey.key.id
        ident = journey.key.ident
        departureDate = journey.key.departureDate
        self.segment = segment
        apply(journey)
    }

    var key: TrainKey {
        TrainKey(ident: ident, departureDate: departureDate)
    }

    var deepLink: URL {
        URL(string: "tagradar://train/\(id)")!
    }

    var isCanceled: Bool {
        status == .canceled
    }

    /// The track the traveller needs right now: the one their train leaves the boarding stop from
    /// until it has, then the one it pulls in at next. Nothing once the trip is over or called
    /// off — including a run left `.scheduled` or `.enRoute` by a journey that stopped updating,
    /// whose track is as old as the rest of it.
    var currentTrack: String? {
        guard !isOver else { return nil }
        return switch status {
        case .scheduled: originTrack
        case .enRoute: nextStopTrack
        case .arrived, .canceled, nil: nil
        }
    }

    /// Departure time to show: the estimate when one exists, otherwise the timetable.
    var bestDeparture: Date? {
        expectedDeparture ?? scheduledDeparture
    }

    var bestArrival: Date? {
        expectedArrival ?? scheduledArrival
    }

    /// What saved runs are listed by: the timetable time at the boarding stop. Not `departureDate`
    /// alone, which `TrainKey` normalises to midnight, so runs saved for the same day would tie and
    /// fall back to storage order.
    var listingDeparture: Date {
        scheduledDeparture ?? departureDate
    }

    /// The order saved runs are listed in, shared by the app's saved list and the widgets so they
    /// agree on which train is next: by `listingDeparture`, the id breaking ties (runs with no time
    /// cached yet, or leaving together), because `sorted` is not stable and the widget's "next
    /// train" must not swap between reloads.
    static func listedBefore(_ lhs: TrainSnapshot, _ rhs: TrainSnapshot) -> Bool {
        (lhs.listingDeparture, lhs.id) < (rhs.listingDeparture, rhs.id)
    }

    /// True once the train has finished (or should have) so lists can drop it.
    var isOver: Bool {
        if status == .arrived {
            return true
        }
        let end = bestArrival ?? departureDate.addingTimeInterval(36 * 3600)
        return end.addingTimeInterval(30 * 60) < .now
    }

    /// When a run stops being worth offering: its arrival, plus three hours of slack. An unknown
    /// arrival is assumed to be 36 h out, the longest run in the country.
    ///
    /// The single definition of that window. The saved tab needs the date — it sorts the runs that
    /// are past into their own group — and the recent tab only needs the yes or no below, but they
    /// have to be the same window or one tab retires a run while the other still lists it.
    static func endOfRun(departureDate: Date, scheduledArrival: Date?) -> Date {
        let arrival = scheduledArrival ?? departureDate.addingTimeInterval(36 * 3600)
        return arrival.addingTimeInterval(3 * 3600)
    }

    /// Whether a run still belongs on the map card, saved or merely opened. Deliberately more
    /// generous than `isOver`: that asks whether the run has finished, this asks whether the user
    /// still has a reason to tap it, and someone who just got off a delayed train does.
    static func isCurrentRun(departureDate: Date, scheduledArrival: Date?, now: Date = .now) -> Bool {
        endOfRun(departureDate: departureDate, scheduledArrival: scheduledArrival) > now
    }

    /// Fills the live fields from a journey. With a segment, "origin" and "destination" become the
    /// boarding and alighting stops and delays, next stop and status are judged for that part only:
    /// a late departure from the run's first station does not matter to someone boarding later.
    mutating func apply(_ journey: TrainJourney) {
        productName = journey.productName ?? productName
        let stops = journey.stops
        guard let range = (segment ?? TripSegment(boarding: nil, alighting: nil))?.range(in: stops) ?? Self.wholeRange(stops) else {
            status = journey.status
            updatedAt = journey.latestModified ?? .now
            return
        }
        let part = Array(stops[range])
        let first = part.first
        let last = part.last
        originSignature = first?.signature ?? originSignature
        destinationSignature = last?.signature ?? destinationSignature
        // The boarding stop's departure, or its arrival at a drop-off-only stop; the alighting stop's arrival.
        let departureRow = first?.departure ?? first?.arrival
        let arrivalRow = last?.arrival ?? last?.departure
        scheduledDeparture = departureRow?.advertisedTimeAtLocation ?? scheduledDeparture
        scheduledArrival = arrivalRow?.advertisedTimeAtLocation ?? scheduledArrival
        expectedDeparture = departureRow?.bestKnownTime
        expectedArrival = arrivalRow?.bestKnownTime
        originTrack = first?.track

        let boarded = first?.hasPassed ?? false
        let done = last?.hasArrived ?? false
        if part.allSatisfy(\.isCanceled) || (first?.isCanceled ?? false) || (last?.isCanceled ?? false) {
            status = .canceled
        } else if done {
            status = .arrived
        } else if boarded {
            status = .enRoute
        } else {
            status = .scheduled
        }

        let remaining = part.filter { !$0.hasPassed && !$0.isCanceled }
        let next = remaining.first
        upcomingStops = remaining.dropFirst().prefix(4).map {
            UpcomingStop(
                signature: $0.signature,
                expected: $0.arrival?.bestKnownTime ?? $0.departure?.bestKnownTime,
                track: $0.arrivalTrack
            )
        }
        nextStopSignature = boarded ? next?.signature : nil
        nextStopPlanned = next?.arrival?.advertisedTimeAtLocation ?? next?.departure?.advertisedTimeAtLocation
        nextStopExpected = next?.arrival?.bestKnownTime ?? next?.departure?.bestKnownTime
        nextStopTrack = next?.arrivalTrack
        delay = switch status {
        case .scheduled: departureRow?.delay
        case .enRoute: next?.arrival?.delay ?? next?.departure?.delay ?? part.last(where: \.hasPassed)?.delay
        case .arrived: arrivalRow?.delay
        case .canceled, nil: nil
        }
        // Reports from before the boarding stop are still useful context ("passed X 12:55").
        lastPassedSignature = journey.lastReport?.signature
        lastPassedTime = journey.lastReport?.time
        let total = part.count
        let passed = part.filter(\.hasPassed).count
        progress = total > 1 ? min(1, Double(passed) / Double(total - 1)) : (done ? 1 : 0)
        updatedAt = journey.latestModified ?? .now
    }

    private static func wholeRange(_ stops: [TrainStop]) -> ClosedRange<Int>? {
        stops.isEmpty ? nil : 0 ... (stops.count - 1)
    }
}
