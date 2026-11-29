import BackgroundTasks
import CoreLocation
import Foundation
import os
import SwiftData
import UIKit
import WidgetKit

/// Periodically refreshes saved and followed trains and fans the result out to Live Activities,
/// notifications and widgets. Runs a 30-second loop while the app is open and a
/// `BGAppRefreshTask` when iOS grants background time (typically every 15 minutes or more).
@MainActor
@Observable
final class TrainMonitor {
    /// The identifier registered in Info.plist (`BGTaskSchedulerPermittedIdentifiers`).
    nonisolated static let backgroundTaskID: String =
        (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first
            ?? "se.tagradar.app.refresh"

    private(set) var lastRefresh: Date?
    private(set) var isRefreshing = false

    private let trains: TrainService
    private let journeys: JourneyStore
    private let stations: StationDirectory
    private let activities: LiveActivityController
    private let alerts: TrainAlerts
    private let settings: AppSettings
    private let modelContainer: ModelContainer
    private var loop: Task<Void, Never>?
    private let logger = Logger(subsystem: "se.tagradar.app", category: "Monitor")
    private static let foregroundInterval: Duration = .seconds(30)

    init(
        trains: TrainService, journeys: JourneyStore, stations: StationDirectory,
        activities: LiveActivityController, alerts: TrainAlerts, settings: AppSettings, modelContainer: ModelContainer
    ) {
        self.trains = trains
        self.journeys = journeys
        self.stations = stations
        self.activities = activities
        self.alerts = alerts
        self.settings = settings
        self.modelContainer = modelContainer
    }

    // MARK: Foreground

    func startForeground() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshAll()
                try? await Task.sleep(for: Self.foregroundInterval)
            }
        }
    }

    func stopForeground() {
        loop?.cancel()
        loop = nil
    }

    // MARK: Background

    /// Must run before the app finishes launching.
    nonisolated static func register(_ monitor: TrainMonitor) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backgroundTaskID, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let boxed = UncheckedSendable(refresh)
            Task { @MainActor in await monitor.handle(boxed.value) }
        }
    }

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundTaskID)
        // iOS decides the actual time; asking sooner while a train is followed does no harm.
        request.earliestBeginDate = .now.addingTimeInterval(activities.followedIDs.isEmpty ? 15 * 60 : 5 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.error("Could not schedule background refresh: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func handle(_ task: BGAppRefreshTask) async {
        scheduleBackgroundRefresh()
        let work = Task { await refreshAll() }
        task.expirationHandler = { work.cancel() }
        await work.value
        task.setTaskCompleted(success: true)
    }

    // MARK: Refresh

    /// One pass over every saved and followed train.
    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        // A scheduled activity that started since the last pass is followed from here on.
        activities.reconcile()
        let names = currentNames
        let context = modelContainer.mainContext
        let favorites = (try? context.fetch(FetchDescriptor<FavoriteTrain>(sortBy: [SortDescriptor(\.departureDate)]))) ?? []
        var byID: [String: FavoriteTrain] = [:]
        var snapshots: [TrainSnapshot] = []
        for fav in favorites {
            let snapshot = TrainSnapshot(favorite: fav)
            byID[fav.id] = fav
            if !snapshot.isOver || activities.isFollowing(fav.id) {
                snapshots.append(snapshot)
            }
        }
        for id in activities.followedIDs where byID[id] == nil {
            guard let key = TrainKey(id: id) else { continue }
            var journey = journeys.cached(key)
            if journey == nil {
                journey = try? await journeys.load(key)
            }
            if let journey {
                snapshots.append(TrainSnapshot(journey: journey))
            }
        }
        guard !snapshots.isEmpty else {
            alerts.prune(keeping: [])
            // From the store as it is now: a train may have been saved while this pass waited.
            await rescheduleLiveActivities()
            WidgetCenter.shared.reloadAllTimelines()
            lastRefresh = .now
            return
        }

        // A background launch has not read the notification setting yet.
        let authorized = await alerts.loadedAuthorization()
        let alertsOn = settings.alertsEnabled && authorized
        var saved: [TrainSnapshot] = []
        for var snapshot in snapshots {
            guard !Task.isCancelled else { return }
            var fetched = false
            if let journey = try? await journeys.load(snapshot.key, force: true) {
                snapshot.apply(journey)
                byID[snapshot.id]?.update(from: journey)
                fetched = true
            }
            // Asked before the update: an update that ends the activity also ends the server's part.
            var remote = activities.serverSendsAlerts(for: snapshot.id)
            if activities.isFollowing(snapshot.id), await activities.update(snapshot, names: names) {
                // The app ended the activity on arrival or cancellation before the server saw it, and
                // told the server to stop: this alert is the app's to post.
                remote = false
                alerts.takeOver(snapshot.id)
            }
            // Only a fresh journey counts as refreshed: one that failed to load would replace the
            // cached journey with bare timetable data and churn a scheduled start.
            if byID[snapshot.id] != nil, fetched {
                saved.append(snapshot)
            }
            if byID[snapshot.id] != nil, alertsOn {
                let ident = snapshot.ident
                let trains = trains
                // A followed train's alerts ride on its Live Activity push when the server has it.
                await alerts.process(snapshot, names: names, remote: remote) {
                    guard let position = try? await trains.livePosition(for: ident),
                          let coordinate = position.coordinate else { return nil }
                    return CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
                }
                reminder(for: snapshot, names: names)
            }
        }
        // From the store as it is now, not as it was before the network rounds above: a train saved
        // or unsaved meanwhile is scheduled or dropped like any other.
        await rescheduleLiveActivities(refreshed: saved)
        alerts.prune(keeping: Set(byID.keys))
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        lastRefresh = .now
    }

    /// Called right after the user saves a train (or changes its stops) so the reminder and the
    /// scheduled Live Activity exist without waiting for a refresh, which might come only once the
    /// app is in the background, where no activity can be scheduled.
    func trainSaved(_ favorite: FavoriteTrain, journey: TrainJourney?) {
        Task { await rescheduleLiveActivities() }
        guard settings.alertsEnabled, alerts.isAuthorized else { return }
        var snapshot = TrainSnapshot(favorite: favorite)
        if let journey {
            snapshot.apply(journey)
        }
        reminder(for: snapshot, names: currentNames)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func trainRemoved(_ id: String) {
        alerts.forget(id)
        Task {
            await activities.cancelScheduled(id)
            // The slot it held goes to the next saved train.
            await rescheduleLiveActivities()
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Siri

    /// The next saved train that is not over, freshly loaded: what Siri is asked about. In the same
    /// order as the saved list and the widgets, so "my next train" is the one they show first. Judged
    /// on the cached journey first, so a train running late is not taken for over, then on the fresh
    /// one, so a train that has just arrived gives way to the one after it.
    func nextSavedTrain() async -> TrainSnapshot? {
        let favorites = (try? modelContainer.mainContext.fetch(FetchDescriptor<FavoriteTrain>())) ?? []
        let candidates = Self.siriCandidates(favorites.map { favorite in
            var snapshot = TrainSnapshot(favorite: favorite)
            guard let journey = journeys.cached(favorite.key) else { return (snapshot, false) }
            snapshot.apply(journey)
            return (snapshot, true)
        })
        // A few at most, within one short deadline: Siri is waiting, perhaps on a weak connection
        // in a car. Past it, a candidate is judged on what is already known.
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        for var candidate in candidates.prefix(3) {
            if let journey = await freshJourney(candidate.key, before: deadline) {
                candidate.apply(journey)
            }
            if !candidate.isOver {
                return candidate
            }
        }
        // All three were over (runs that ended within the window on a cold launch): the next one
        // still ahead by what is known, rather than no train at all.
        return candidates.dropFirst(3).first { !$0.isOver }
    }

    /// The run's journey loaded afresh, or nil once `deadline` has passed (or it fails to load).
    private func freshJourney(_ key: TrainKey, before deadline: ContinuousClock.Instant) async -> TrainJourney? {
        let remaining = ContinuousClock.now.duration(to: deadline)
        guard remaining > .zero else { return nil }
        let journeys = journeys
        return await withTaskGroup(of: TrainJourney?.self) { group in
            group.addTask { try? await journeys.load(key, force: true) }
            group.addTask {
                try? await Task.sleep(for: remaining)
                return nil
            }
            let first = await group.next().flatMap(\.self)
            group.cancelAll()
            return first
        }
    }

    /// The saved trains worth asking about, in listing order: those not over by their cached journey,
    /// and, for those with nothing cached (Siri often launches the app just for this), those within
    /// the generous current-run window, since the timetable is all there is to go by and the fresh
    /// load decides.
    nonisolated static func siriCandidates(_ trains: [(snapshot: TrainSnapshot, hasJourney: Bool)]) -> [TrainSnapshot] {
        trains.compactMap { train in
            if train.hasJourney {
                return train.snapshot.isOver ? nil : train.snapshot
            }
            let current = TrainSnapshot.isCurrentRun(
                departureDate: train.snapshot.departureDate, scheduledArrival: train.snapshot.scheduledArrival
            )
            return current ? train.snapshot : nil
        }
        .sorted(by: TrainSnapshot.listedBefore)
    }

    // MARK: Starting before departure

    /// Brings the scheduled Live Activities in line with the saved trains and the setting, from what
    /// is stored and cached, without a network round: after saving or unsaving, or a new setting.
    func rescheduleLiveActivities(refreshed: [TrainSnapshot] = []) async {
        let favorites = (try? modelContainer.mainContext.fetch(FetchDescriptor<FavoriteTrain>())) ?? []
        let fresh = Dictionary(refreshed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let saved = favorites.map { favorite in
            if let snapshot = fresh[favorite.id] {
                return snapshot
            }
            var snapshot = TrainSnapshot(favorite: favorite)
            if let journey = journeys.cached(favorite.key) {
                snapshot.apply(journey)
            }
            return snapshot
        }
        await scheduleLiveActivities(saved, names: currentNames)
    }

    /// Starts saved trains' Live Activities by themselves before they leave, when the user asked for
    /// that. Requests only in the foreground, the one place ActivityKit takes them; iOS starts the
    /// scheduled ones on time all the same.
    private func scheduleLiveActivities(_ saved: [TrainSnapshot], names: StationNames) async {
        // New starts only from the foreground, where ActivityKit takes them; a background pass
        // still drops the ones that no longer apply (the train canceled or under way, unsaved,
        // muted), since ending an activity is allowed there. A muted train gets no alert of any
        // kind, and the start would come with one.
        await activities.syncScheduled(
            saved, names: names, lead: settings.liveActivityLead, muted: alerts.mutedIDs,
            canRequest: UIApplication.shared.applicationState == .active
        )
        // Each train's reminder follows at once: withdrawn for a scheduled start, back for one
        // that was dropped (the setting turned off, the train muted, its slot taken).
        for snapshot in saved where settings.alertsEnabled || activities.replacesReminder(snapshot.id) {
            reminder(for: snapshot, names: names)
        }
    }

    /// The "departs soon" reminder, unless the train's Live Activity is scheduled to start before
    /// departure, or has: its alert says the same.
    private func reminder(for snapshot: TrainSnapshot, names: StationNames) {
        if activities.replacesReminder(snapshot.id) {
            alerts.cancelReminder(snapshot.id)
        } else {
            alerts.scheduleReminder(for: snapshot, names: names)
        }
    }

    var currentNames: StationNames {
        stations.isLoaded ? StationNames(stations: stations.stationsBySignature) : StationNames.loadCached()
    }
}

/// Wraps a value the compiler cannot prove Sendable for a hop we know is safe (a `BGTask` handed
/// straight to the main actor and never touched again on the calling queue).
struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) {
        self.value = value
    }
}
