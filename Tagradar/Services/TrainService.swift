import Foundation
import TrafikverketKit

/// Timetable queries: whole journeys, station departure boards and traffic messages.
struct TrainService: Sendable {
    let client: TrafikverketClient

    /// Loads every advertised arrival/departure for a train run and assembles the journey.
    func journey(for key: TrainKey) async throws -> TrainJourney? {
        let rows = try await announcements(ident: key.ident, day: key.dateString)
        guard !rows.isEmpty else { return nil }
        return TrainJourney(key: key, announcements: rows)
    }

    /// Finds journeys by train number on a given day. Usually one result, occasionally more
    /// when the same number is reused by different operators.
    func search(ident: String, on date: Date) async throws -> [TrainJourney] {
        let trimmed = ident.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        let day = SwedishTime.dateString(date)
        let rows = try await announcements(ident: trimmed, day: day)
        guard !rows.isEmpty else { return [] }
        // Split by operational train number in case two distinct runs share the advertised number.
        let groups = Dictionary(grouping: rows) { $0.operationalTrainNumber ?? "" }
        let key = TrainKey(ident: trimmed, departureDate: date)
        if groups.count <= 1 {
            return [TrainJourney(key: key, announcements: rows)]
        }
        return groups.values.map { TrainJourney(key: key, announcements: $0) }
            .sorted { ($0.scheduledDeparture ?? .distantFuture) < ($1.scheduledDeparture ?? .distantFuture) }
    }

    private static func announcementsQuery(ident: String, day: String) -> Query<TrainAnnouncement> {
        Query<TrainAnnouncement>()
            .filter(
                .equal("AdvertisedTrainIdent", ident),
                .greaterThanOrEqual("ScheduledDepartureDateTime", "\(day)T00:00:00"),
                .lessThan("ScheduledDepartureDateTime", "\(day)T23:59:59")
            )
            .include(TrainAnnouncement.appFields)
            .orderBy(Sort("AdvertisedTimeAtLocation"))
            .limit(1000)
    }

    private func announcements(ident: String, day: String) async throws -> [TrainAnnouncement] {
        let result = try await client.fetch(Self.announcementsQuery(ident: ident, day: day))
        // Most non-advertised rows are passing points (see `isPassengerActivity`) but carry actual times, so keep them.
        return result.objects.filter { !($0.deleted ?? false) }
    }

    /// The newest active GPS report for an advertised train number, if it is currently reporting.
    func livePosition(for ident: String) async throws -> TrainPosition? {
        let query = Query<TrainPosition>()
            .filter(.equal("Train.AdvertisedTrainNumber", ident), .equal("Status.Active", true))
            .orderBy(Sort("TimeStamp", .descending))
            .limit(1)
        return try await client.fetch(query).objects.first
    }

    /// Departures from a station in a time window.
    func departures(from signature: String, start: Date, hours: Int = 6, limit: Int = 200) async throws -> [TrainAnnouncement] {
        let end = start.addingTimeInterval(TimeInterval(hours) * 3600)
        let query = Query<TrainAnnouncement>()
            .filter(
                .equal("ActivityType", "Avgang"),
                .equal("LocationSignature", signature),
                .passengerActivity,
                .greaterThanOrEqual("AdvertisedTimeAtLocation", date: start),
                .lessThan("AdvertisedTimeAtLocation", date: end)
            )
            .include(TrainAnnouncement.appFields)
            .orderBy(Sort("AdvertisedTimeAtLocation"))
            .limit(limit)
        return try await client.fetch(query).objects.filter { !($0.deleted ?? false) }
    }

    /// Arrivals to a station in a time window.
    func arrivals(to signature: String, start: Date, hours: Int = 6, limit: Int = 200) async throws -> [TrainAnnouncement] {
        let end = start.addingTimeInterval(TimeInterval(hours) * 3600)
        let query = Query<TrainAnnouncement>()
            .filter(
                .equal("ActivityType", "Ankomst"),
                .equal("LocationSignature", signature),
                .passengerActivity,
                .greaterThanOrEqual("AdvertisedTimeAtLocation", date: start),
                .lessThan("AdvertisedTimeAtLocation", date: end)
            )
            .include(TrainAnnouncement.appFields)
            .orderBy(Sort("AdvertisedTimeAtLocation"))
            .limit(limit)
        return try await client.fetch(query).objects.filter { !($0.deleted ?? false) }
    }

    /// Arrivals at a station for the given train numbers, to tell which trains on a departure board
    /// go on to call there. By number rather than by time, so neither a long trip (the night train
    /// to Kiruna) nor a busy destination pushes a match out of the window or past the limit.
    func arrivals(to signature: String, idents: Set<String>, start: Date, hours: Int = 36) async throws -> [TrainAnnouncement] {
        guard !idents.isEmpty else { return [] }
        let query = Self.arrivalsQuery(to: signature, idents: idents, start: start, hours: hours)
        return try await client.fetch(query).objects.filter { !($0.deleted ?? false) }
    }

    /// Pairs each departure with its run's arrival at the destination: the same run (number and day),
    /// the first arrival after it leaves, so a run that calls at the destination before the origin
    /// still counts if it comes back. Departures that never get there are dropped.
    static func pairing(
        _ departures: [TrainAnnouncement], with arrivals: [TrainAnnouncement]
    ) -> [(departure: TrainAnnouncement, arrival: TrainAnnouncement)] {
        let byRun = Dictionary(grouping: arrivals) { $0.key.id }
        return departures.compactMap { row in
            guard let leaves = row.advertisedTimeAtLocation else { return nil }
            let later = (byRun[row.key.id] ?? []).compactMap { arrival -> (time: Date, row: TrainAnnouncement)? in
                guard let time = arrival.advertisedTimeAtLocation, time > leaves else { return nil }
                return (time, arrival)
            }
            guard let first = later.min(by: { $0.time < $1.time }) else { return nil }
            return (row, first.row)
        }
    }

    static func arrivalsQuery(to signature: String, idents: Set<String>, start: Date, hours: Int) -> Query<TrainAnnouncement> {
        Query<TrainAnnouncement>()
            .filter(
                .equal("ActivityType", "Ankomst"),
                .equal("LocationSignature", signature),
                .passengerActivity,
                .in("AdvertisedTrainIdent", idents.sorted()),
                .greaterThanOrEqual("AdvertisedTimeAtLocation", date: start),
                .lessThan("AdvertisedTimeAtLocation", date: start.addingTimeInterval(TimeInterval(hours) * 3600))
            )
            .include(TrainAnnouncement.appFields)
            .orderBy(Sort("AdvertisedTimeAtLocation"))
            // A number can run more than once in the window (today's and tomorrow's run), so allow for a few each.
            .limit(max(idents.count * 3, 50))
    }

    /// Active sign/monitor messages at the given stations, de-duplicated by text.
    /// Monitor texts (the long-form disruption notices) win over announcements and platform signs.
    func stationMessages(at signatures: Set<String>) async throws -> [TrainStationMessage] {
        guard !signatures.isEmpty else { return [] }
        let query = Query<TrainStationMessage>()
            .filter(
                .in("LocationCode", signatures.sorted()),
                .lessThanOrEqual("StartDateTime", "$now"),
                .or([.greaterThanOrEqual("EndDateTime", "$now"), .exists("EndDateTime", false)]),
                .equal("Deleted", false)
            )
            .orderBy(Sort("StartDateTime", .descending))
            .limit(200)
        let rows = try await client.fetch(query).objects.filter(\.isActive)
        let rank: (TrainStationMessage) -> Int = { $0.mediaType == "Monitor" ? 0 : ($0.mediaType == "Utrop" ? 1 : 2) }
        var seen = Set<String>()
        return rows
            .sorted { (rank($0), $1.startDateTime ?? .distantPast) < (rank($1), $0.startDateTime ?? .distantPast) }
            .filter { seen.insert(Self.normalized($0.displayText)).inserted }
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
    }
}

extension Filter {
    /// Server-side `TrainAnnouncement.isPassengerActivity`.
    static let passengerActivity: Filter = .or([
        .equal("Advertised", true),
        .in("Operator", TrainAnnouncement.unadvertisedPassengerOperators),
    ])
}
