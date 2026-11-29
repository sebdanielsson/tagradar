import SwiftUI
import TrafikverketKit
import WidgetKit

struct DepartureItem: Hashable, Sendable, Identifiable {
    let id: String
    let ident: String
    let planned: Date?
    /// The day the run itself departed, which is not the day it calls here when that happens after
    /// midnight. `TrainKey` is built from this, the way `StationBoardView` already does it.
    let scheduledDeparture: Date?
    let expected: Date?
    let destination: String
    let product: String?
    let track: String?
    let canceled: Bool
    /// The departure has been reported: the train is gone, whatever its last estimate said.
    let departed: Bool
    let delay: TimeInterval?
    /// When the train reaches the widget's destination, if one is set: its best known time (actual,
    /// then estimate, then timetable), or nil when that arrival is canceled.
    let arrival: Date?

    init(_ row: TrainAnnouncement, names: StationNames, arrival: TrainAnnouncement? = nil) {
        id = row.activityId
        ident = row.advertisedTrainIdent ?? "–"
        planned = row.advertisedTimeAtLocation
        scheduledDeparture = row.scheduledDepartureDateTime
        // The actual time first, as `bestKnownTime` has it: an estimate can outlive the departure.
        expected = row.timeAtLocation ?? row.estimatedTimeAtLocation
        departed = row.hasDeparted
        let targets = (row.toLocation ?? []).sorted { ($0.order ?? 0) < ($1.order ?? 0) }
        destination = targets.map { names.shortName($0.locationName) }.joined(separator: " / ")
        product = row.displayProduct
        track = row.announcedTrack
        // A train that no longer reaches the board's destination is as good as canceled to the user.
        canceled = row.isCanceled || (arrival?.isCanceled ?? false)
        delay = row.delay
        // None for an arrival that is canceled: the row says "Canceled", not when it would have come.
        self.arrival = arrival.flatMap { $0.isCanceled ? nil : $0.bestKnownTime }
    }

    /// When the train leaves: the actual or estimated time when there is one, otherwise the timetable.
    var departure: Date? {
        expected ?? planned
    }

    var deepLink: URL? {
        guard ident != "–", let day = scheduledDeparture ?? planned else { return nil }
        return URL(string: "tagradar://train/\(TrainKey(ident: ident, departureDate: day).id)")
    }
}

struct StationDeparturesEntry: TimelineEntry {
    enum Content {
        /// `destination` names the station the board is filtered to, if any.
        case board(station: String, signature: String, destination: String?, departures: [DepartureItem])
        case noStation
        case noAPIKey
        case failed
        case placeholder
    }

    let date: Date
    let content: Content
    /// Set on the timeline's later entries, which carry the same board: when it was fetched. Nil on
    /// the entry that did the fetching, which the small layout treats as the first.
    var fetchedAt: Date?
}

struct StationDeparturesProvider: AppIntentTimelineProvider {
    func placeholder(in _: Context) -> StationDeparturesEntry {
        StationDeparturesEntry(date: .now, content: .placeholder)
    }

    func snapshot(for configuration: StationDeparturesConfigurationIntent, in _: Context) async -> StationDeparturesEntry {
        await entry(for: configuration)
    }

    func timeline(for configuration: StationDeparturesConfigurationIntent, in context: Context) async -> Timeline<StationDeparturesEntry> {
        let entry = await entry(for: configuration)
        let interval: TimeInterval = if case .board = entry.content {
            10 * 60
        } else {
            30 * 60
        }
        // Only the small size reads the entry's date; the boards would draw every extra entry alike.
        let entries = context.family == .systemSmall ? Self.entries(from: entry) : [entry]
        return Timeline(entries: entries, policy: .after(.now.addingTimeInterval(interval)))
    }

    /// The entry now and again as each of the next hour's trains leaves, so the small widget's
    /// countdown moves on to the following train on time rather than at the next reload, which
    /// WidgetKit may put off.
    static func entries(from entry: StationDeparturesEntry) -> [StationDeparturesEntry] {
        guard case let .board(_, _, _, departures) = entry.content else { return [entry] }
        let horizon = entry.date.addingTimeInterval(3600)
        let moments = Set(departures.compactMap(\.departure).filter { $0 > entry.date && $0 <= horizon })
        return [entry] + moments.sorted().map { StationDeparturesEntry(date: $0, content: entry.content, fetchedAt: entry.date) }
    }

    private func entry(for configuration: StationDeparturesConfigurationIntent) async -> StationDeparturesEntry {
        let client = await MainActor.run { WidgetEnvironment.makeClient() }
        let favorites = await MainActor.run { WidgetEnvironment.favoriteStations() }
        let names = await WidgetEnvironment.stationNames(client: client)
        let signature = configuration.station?.id ?? favorites.first?.signature
        guard let signature else { return StationDeparturesEntry(date: .now, content: .noStation) }
        guard let client else { return StationDeparturesEntry(date: .now, content: .noAPIKey) }
        // The same station as both ends would filter out every train; it means no filter.
        let destination = configuration.destination.flatMap { $0.id == signature ? nil : $0 }
        // Short names on a filtered board, whose title holds both ends on one line.
        let stationName = destination == nil
            ? configuration.station?.name ?? names.name(signature)
            : names.shortName(signature)
        do {
            let service = TrainService(client: client)
            // Half an hour back, so a delayed train still at the platform stays on the board (the
            // ones that have left are dropped below), and seven hours on, so the board still looks
            // six hours ahead.
            let start = Date.now.addingTimeInterval(-30 * 60)
            let items: [DepartureItem]
            if let destination {
                items = try await Self.departures(from: signature, to: destination.id, start: start, service: service, names: names)
            } else {
                // Enough for the small size's countdown to keep moving on to the next train for a while
                // at a busy station, should WidgetKit put off the next reload.
                let rows = try await service.departures(from: signature, start: start, hours: 7, limit: 90)
                items = rows.map { DepartureItem($0, names: names) }
            }
            // Gone once its departure is reported. One that never is (rare) goes a quarter of an
            // hour after its last known time, and a canceled one shortly after its own.
            let now = Date.now
            let waiting = items.filter { item in
                guard !item.departed, let time = item.departure else { return false }
                return time > now.addingTimeInterval(item.canceled ? -2 * 60 : -15 * 60)
            }
            return StationDeparturesEntry(
                date: .now,
                content: .board(
                    station: stationName, signature: signature, destination: destination.map { names.shortName($0.id) }, departures: waiting
                )
            )
        } catch {
            return StationDeparturesEntry(date: .now, content: .failed)
        }
    }

    /// Departures that call at `destination` later on, each with its arrival there. Trafikverket
    /// cannot filter by a later stop, and `ViaToLocation` only names the few stations a platform
    /// sign shows, so the board's trains are looked up among the destination's arrivals by number
    /// and paired with them (`TrainService.pairing`). The departure limit is generous because at a
    /// busy station most trains go elsewhere.
    private static func departures(
        from origin: String, to destination: String, start: Date, service: TrainService, names: StationNames
    ) async throws -> [DepartureItem] {
        let rows = try await service.departures(from: origin, start: start, hours: 7, limit: 500)
        let idents = Set(rows.compactMap(\.advertisedTrainIdent))
        let arrivalRows = try await service.arrivals(to: destination, idents: idents, start: start)
        return TrainService.pairing(rows, with: arrivalRows).prefix(30).map {
            DepartureItem($0.departure, names: names, arrival: $0.arrival)
        }
    }
}

struct StationDeparturesWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "StationDepartures",
            intent: StationDeparturesConfigurationIntent.self,
            provider: StationDeparturesProvider()
        ) { entry in
            StationDeparturesView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Departures")
        .description("The next departures from a station of your choice.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct StationDeparturesView: View {
    let entry: StationDeparturesEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch entry.content {
        case let .board(station, signature, destination, departures):
            if family == .systemSmall {
                small(station: station, destination: destination, departures: departures)
                    .widgetURL(URL(string: "tagradar://station/\(signature)"))
            } else {
                board(station: station, signature: signature, destination: destination, departures: departures)
                    .widgetURL(URL(string: "tagradar://station/\(signature)"))
            }
        case .placeholder:
            Group {
                if family == .systemSmall {
                    small(station: "Stockholm Central", destination: nil, departures: [])
                } else {
                    board(station: "Stockholm Central", signature: nil, destination: nil, departures: [])
                }
            }
            .redacted(reason: .placeholder)
        case .noStation:
            message("No station chosen", detail: "Edit the widget to pick a station, or star one in Tågradar.", icon: "building.columns")
        case .noAPIKey:
            message("No API key", detail: "Add a Trafikverket key in Settings.", icon: "key")
        case .failed:
            message("Could not load", detail: "Trafikverket did not answer. Trying again shortly.", icon: "wifi.exclamationmark")
        }
    }

    private var rowLimit: Int {
        switch family {
        case .systemLarge: 8
        case .accessoryRectangular: 2
        default: 3
        }
    }

    @ViewBuilder
    private func board(station: String, signature: String?, destination: String?, departures: [DepartureItem]) -> some View {
        let rows = Array(departures.filter { !$0.canceled || family != .accessoryRectangular }.prefix(rowLimit))
        VStack(alignment: .leading, spacing: family == .accessoryRectangular ? 0 : 6) {
            HStack(spacing: 6) {
                if family != .accessoryRectangular {
                    Image(systemName: "building.columns.fill").foregroundStyle(.tint)
                }
                Text(Self.title(station: station, destination: destination)).font(.headline).lineLimit(1)
                Spacer()
                if family != .accessoryRectangular {
                    Text("Departures").font(.caption).foregroundStyle(.secondary)
                }
            }
            if rows.isEmpty {
                Spacer(minLength: 0)
                Text("No departures in the next six hours.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(rows) { item in
                    if family == .accessoryRectangular {
                        accessoryRow(item)
                    } else {
                        row(item, signature: signature)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetAccentable(family == .accessoryRectangular)
    }

    /// A departure with no advertised number has no train to open, so the row falls back to the
    /// board it came from. `tagradar://station` on its own carries no signature and is ignored by
    /// `AppNavigation`, which made those rows dead to the touch.
    private func row(_ item: DepartureItem, signature: String?) -> some View {
        let board = signature.flatMap { URL(string: "tagradar://station/\($0)") }
        return Link(destination: item.deepLink ?? board ?? URL(string: "tagradar://")!) {
            HStack(spacing: 8) {
                TimePair(planned: item.planned, expected: item.expected, canceled: item.canceled, font: .subheadline.weight(.semibold))
                    .frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.destination).font(.subheadline).lineLimit(1)
                    Text(Self.trainLine(item))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if item.canceled {
                    Text("Canceled").font(.caption2.weight(.semibold)).foregroundStyle(.red)
                } else {
                    TrackChip(track: item.track, compact: true)
                }
            }
        }
    }

    /// The next train as a countdown, for the small size — the one CarPlay shows — and the two after
    /// it. Read against the entry's date, which moves on as each train leaves.
    private func small(station: String, destination: String?, departures: [DepartureItem]) -> some View {
        // In the order they actually leave: a late train can go after one advertised later.
        // As fetched, a train past its time but not reported gone is still there: shown first, as
        // "Departing now". The later entries, one per departure, move on past each train instead.
        let isLaterEntry = entry.fetchedAt.map { entry.date > $0 } ?? false
        let upcoming = departures
            .compactMap { item in item.departure.map { (item: item, leaves: $0) } }
            .filter { !isLaterEntry || $0.leaves > entry.date }
            // The id breaks ties: two trains in the same minute must not swap between entries.
            .sorted { ($0.leaves, $0.item.id) < ($1.leaves, $1.item.id) }
            .map(\.item)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "building.columns.fill").foregroundStyle(.tint)
                Text(Self.title(station: station, destination: destination)).fontWeight(.semibold)
            }
            .font(.caption)
            .lineLimit(1)
            if let next = upcoming.first {
                Group {
                    if next.canceled {
                        Text("Canceled").foregroundStyle(.red)
                    } else {
                        Countdown(target: next.departure, delay: next.delay, past: "Departing now", now: entry.date)
                    }
                }
                .font(.title2.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                HStack(spacing: 4) {
                    TimePair(planned: next.planned, expected: next.expected, canceled: next.canceled, font: .caption)
                    Text(Self.detail(next, filtered: destination != nil)).foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    TrackChip(track: next.canceled ? nil : next.track, compact: true)
                }
                .font(.caption)
                .lineLimit(1)
                // Canceled trains are left out here: "then 08:34" has to be a train that runs.
                let later = upcoming.dropFirst().filter { !$0.canceled }.prefix(2).compactMap(\.departure)
                if !later.isEmpty {
                    Text("Then \(later.map(Format.clock).joined(separator: " · "))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Spacer(minLength: 0)
                // Every train fetched has left by now but the reload that brings the next ones is
                // late: that is not the same as a quiet board.
                Text(departures.isEmpty ? "No departures in the next six hours." : "Loading")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Uppsala C → Stockholm C" for a filtered board, the station alone otherwise.
    private static func title(station: String, destination: String?) -> String {
        destination.map { "\(station) → \($0)" } ?? station
    }

    /// Where the train is going, or, on a board filtered to a destination, when it gets there: its
    /// final stop is not the one the user asked about.
    private static func detail(_ item: DepartureItem, filtered: Bool) -> String {
        if filtered, let arrival = item.arrival {
            return String(localized: "Arrives \(Format.clock(arrival))")
        }
        return item.destination
    }

    /// "SJ Regional 837", with the arrival at the destination on a filtered board.
    private static func trainLine(_ item: DepartureItem) -> String {
        let train = [item.product, item.ident].compactMap(\.self).joined(separator: " ")
        guard let arrival = item.arrival else { return train }
        return "\(train) · \(String(localized: "Arrives \(Format.clock(arrival))"))"
    }

    private func accessoryRow(_ item: DepartureItem) -> some View {
        HStack(spacing: 4) {
            Text(Format.clock(item.expected ?? item.planned)).font(.caption.weight(.semibold)).monospacedDigit()
            Text(item.destination).font(.caption).lineLimit(1)
            Spacer(minLength: 0)
            // Flat on purpose: this family renders accented and monochrome, where the chip's
            // background washes out. It still owes VoiceOver the same label the chip gives.
            if let track = item.track {
                Text(track)
                    .font(.caption2.weight(.semibold))
                    .accessibilityLabel(Text("Track \(track)"))
            }
        }
    }

    private func message(_ title: LocalizedStringKey, detail: LocalizedStringKey, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(.secondary)
            Text(title).font(.headline)
            if family != .accessoryRectangular {
                Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }
}
