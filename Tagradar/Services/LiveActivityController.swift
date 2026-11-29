import ActivityKit
import Foundation
import os

/// Starts, updates and ends the Live Activity for followed trains. While the app runs it updates
/// them itself; when a push server is configured it also hands each activity's push token to
/// `ActivityPushRegistrar`, and the server keeps the activity current from then on.
@MainActor
@Observable
final class LiveActivityController {
    typealias Content = ActivityContent<TrainActivityAttributes.ContentState>

    /// What the push server needs to know about a followed train besides its token.
    struct PushPreferences {
        var segment: TripSegment?
        /// The user wants delay, track and arrival alerts for this train.
        var alerts: Bool
    }

    private(set) var followedIDs: Set<String> = []
    /// Saved trains whose Live Activity is scheduled to start by itself before they leave, and when.
    /// Observed, so the train view's "starts at" row follows changes made after it appeared.
    private(set) var scheduledStarts: [String: Date] = [:]

    /// Set by `AppDependencies`: whether the user has muted a train, read at the moment a start is
    /// requested, since a mute from a notification can land while a sync is under way.
    @ObservationIgnored var isMuted: (String) -> Bool = { _ in false }
    /// Set by `AppDependencies`: reads the saved train's stops and the alert settings.
    @ObservationIgnored var pushPreferences: (String) async -> PushPreferences = { _ in PushPreferences(segment: nil, alerts: false) }

    private let registrar: ActivityPushRegistrar
    private let logger = Logger(subsystem: "se.tagradar.app", category: "LiveActivity")
    /// The activity and its latest push token per followed train.
    @ObservationIgnored private var activityIDs: [String: String] = [:]
    @ObservationIgnored private var tokens: [String: Data] = [:]
    @ObservationIgnored private var observers: [String: Task<Void, Never>] = [:]
    /// Each scheduled train's pending activity and the start it was asked for, kept across launches:
    /// a pending activity does not say when it will start.
    @ObservationIgnored private var scheduled: [String: ScheduledStart] {
        didSet {
            scheduledStarts = scheduled.mapValues(\.start)
            if let data = try? JSONEncoder().encode(scheduled) {
                SharedStorage.defaults.set(data, forKey: Self.scheduledKey)
            }
        }
    }

    /// Runs whose activity has started once, by itself or with Follow. They are not scheduled
    /// again: an activity the user dismissed would only come back.
    @ObservationIgnored private var startedRuns: Set<String> {
        didSet { SharedStorage.defaults.set(startedRuns.sorted(), forKey: Self.startedKey) }
    }

    /// Runs whose scheduled activity has started, with its alert: their 30-minute reminder stays
    /// withdrawn, which `startedRuns` alone cannot say (Follow puts runs there too).
    @ObservationIgnored private var autoStartedRuns: Set<String> {
        didSet { SharedStorage.defaults.set(autoStartedRuns.sorted(), forKey: Self.autoStartedKey) }
    }

    @ObservationIgnored private var pendingObservers: [String: Task<Void, Never>] = [:]
    /// Scheduled activities this controller is ending right now. `reconcile` leaves them alone:
    /// still pending but no longer recorded, they would otherwise look like a lost record.
    @ObservationIgnored private var endingIDs: Set<String> = []
    private static let scheduledKey = "liveActivity.scheduled"
    private static let startedKey = "liveActivity.startedRuns"
    private static let autoStartedKey = "liveActivity.autoStartedRuns"

    struct ScheduledStart: Codable, Equatable {
        var activityID: String
        var start: Date
        /// The boarding stop and track the alert names, fixed when scheduled: a change to either
        /// means asking again, however little the time moves.
        var origin: String?
        var track: String?
    }

    /// How long a state stays fresh before the system dims it, when there is no cadence to go by.
    private static let staleAfter: TimeInterval = 20 * 60

    init(registrar: ActivityPushRegistrar = ActivityPushRegistrar()) {
        self.registrar = registrar
        let defaults = SharedStorage.defaults
        scheduled = defaults.data(forKey: Self.scheduledKey)
            .flatMap { try? JSONDecoder().decode([String: ScheduledStart].self, from: $0) } ?? [:]
        startedRuns = Set(defaults.stringArray(forKey: Self.startedKey) ?? [])
        autoStartedRuns = Set(defaults.stringArray(forKey: Self.autoStartedKey) ?? [])
        scheduledStarts = scheduled.mapValues(\.start)
        restore()
    }

    var isAvailable: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Picks up activities that survived an app relaunch.
    func restore() {
        // Forget the activities that ended or were dismissed while the app was suspended; without a
        // push server nothing observed them end.
        let running = Set(Activity<TrainActivityAttributes>.activities.filter(\.isRunning).map(\.id))
        for (trainID, activityID) in activityIDs where !running.contains(activityID) {
            activityIDs[trainID] = nil
            tokens[trainID] = nil
            followedIDs.remove(trainID)
            observers.removeValue(forKey: activityID)?.cancel()
        }
        reconcile()
        registrar.forgetAllExcept(Set(activityIDs.values))
    }

    /// Catches up with activities that changed while the app was not looking: a scheduled one that
    /// has started is followed like any other — updated, and registered with the push server — and
    /// one that is no longer pending is no longer scheduled.
    func reconcile() {
        let all = Activity<TrainActivityAttributes>.activities
        for activity in all where activity.isRunning && activityIDs[activity.attributes.trainID] == nil {
            let trainID = activity.attributes.trainID
            followedIDs.insert(trainID)
            activityIDs[trainID] = activity.id
            observe(activityID: activity.id, trainID: trainID)
        }
        let pending = all.filter { $0.activityState == .pending }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (trainID, entry) in scheduled {
            let activity = byID[entry.activityID]
            if activity?.activityState == .pending {
                continue
            }
            // Not listed at all while its start is still ahead: kept, in case ActivityKit does not
            // list pending activities, rather than taken for started.
            if activity == nil, entry.start > .now {
                continue
            }
            // Started, or ended by someone other than this controller, which forgets its own first.
            scheduled[trainID] = nil
            pendingObservers.removeValue(forKey: entry.activityID)?.cancel()
            // A lost record has no real start to go by: it counts as started only if it is running.
            let started = activity?.isRunning == true || (entry.start != .distantPast && entry.start <= .now)
            if started {
                startedRuns.insert(trainID)
                autoStartedRuns.insert(trainID)
            } else if entry.start != .distantPast {
                // Ended before its start by the system or the user: not brought back for this run.
                startedRuns.insert(trainID)
            }
        }
        for activity in pending
            where scheduled[activity.attributes.trainID]?.activityID != activity.id && !endingIDs.contains(activity.id) {
            // Pending but unknown here (its record was lost): the next `syncScheduled` replaces it.
            scheduled[activity.attributes.trainID] = ScheduledStart(activityID: activity.id, start: .distantPast)
        }
        for entry in scheduled.values where pendingObservers[entry.activityID] == nil {
            watchPending(entry.activityID)
        }
    }

    /// When the train's scheduled activity starts by itself, if it is scheduled.
    func scheduledStart(for id: String) -> Date? {
        scheduledStarts[id].flatMap { $0 == .distantPast ? nil : $0 }
    }

    /// Whether the train's Live Activity alert takes the place of its 30-minute reminder: it is
    /// scheduled, or its scheduled activity has started.
    func replacesReminder(_ id: String) -> Bool {
        scheduled[id] != nil || autoStartedRuns.contains(id)
    }

    func isFollowing(_ id: String) -> Bool {
        followedIDs.contains(id)
    }

    /// Whether the push server posts this train's alerts, so the app should not post them as well.
    func serverSendsAlerts(for id: String) -> Bool {
        registrar.sendsAlerts(for: id)
    }

    func follow(_ snapshot: TrainSnapshot, names: StationNames) throws {
        // A scheduled start that began since the last refresh is adopted here, not started twice.
        reconcile()
        let content = Self.content(for: snapshot, names: names)
        if followedIDs.contains(snapshot.id) {
            Task { await Self.update(id: snapshot.id, content: content) }
            return
        }
        // Following now replaces a scheduled start, which would otherwise add a second activity.
        if let pending = scheduled.removeValue(forKey: snapshot.id) {
            pendingObservers.removeValue(forKey: pending.activityID)?.cancel()
            endingIDs.insert(pending.activityID)
            Task {
                await Self.endPending(pending.activityID)
                self.endingIDs.remove(pending.activityID)
            }
        }
        let attributes = TrainActivityAttributes(snapshot: snapshot, names: names)
        let activity: Activity<TrainActivityAttributes>
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: registrar.isEnabled ? .token : nil)
        } catch where registrar.isEnabled {
            // No push entitlement (a free developer team, say): follow without the server.
            logger.error("Push-updated activity refused, following locally: \(error.localizedDescription, privacy: .public)")
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
        }
        followedIDs.insert(snapshot.id)
        startedRuns.insert(snapshot.id)
        activityIDs[snapshot.id] = activity.id
        observe(activityID: activity.id, trainID: snapshot.id)
        logger.info("Following train \(snapshot.id, privacy: .public)")
    }

    // MARK: Starting before departure

    /// Keeps a Live Activity scheduled to start `lead` before each of the next saved trains leaves,
    /// and none for the rest; nil `lead` cancels them all. New starts need the foreground, where
    /// ActivityKit takes requests: from the background pass `canRequest: false`, and only the starts
    /// whose train no longer qualifies are ended. Which pending starts stay is `keeps`.
    func syncScheduled(
        _ saved: [TrainSnapshot], names: StationNames, lead: TimeInterval?, muted: Set<String> = [], canRequest: Bool = true,
        now: Date = .now
    ) async {
        // One at a time, in the order asked: a call that waited on a cancel would otherwise act on
        // its old plan after a newer one (a setting just turned off, a train just muted).
        let previous = syncInProgress
        let sync = Task {
            await previous?.value
            if canRequest {
                await self.performSync(saved, names: names, lead: lead, muted: muted, now: now)
            } else {
                await self.dropInapplicable(saved, lead: lead, muted: muted)
            }
        }
        syncInProgress = sync
        await sync.value
    }

    @ObservationIgnored private var syncInProgress: Task<Void, Never>?

    /// The background's share of a sync, where nothing new can be requested: ends the scheduled
    /// starts whose train no longer qualifies at all, and leaves the rest, even ones that moved,
    /// since a replacement could not be asked for.
    private func dropInapplicable(_ saved: [TrainSnapshot], lead: TimeInterval?, muted: Set<String>) async {
        reconcile()
        let byID = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for trainID in scheduled.keys {
            let qualifies = lead != nil && !muted.contains(trainID) && !isMuted(trainID)
                && byID[trainID].map { $0.status == .scheduled || $0.status == nil } == true
            if !qualifies {
                await cancelScheduled(trainID)
            }
        }
    }

    private func performSync(
        _ saved: [TrainSnapshot], names: StationNames, lead: TimeInterval?, muted: Set<String>, now: Date
    ) async {
        // A scheduled start that began since the last look counts as started, not as one to drop.
        reconcile()
        // With Live Activities turned off for the app, nothing scheduled would show: drop it all, so
        // the reminders it withdrew come back.
        let lead = isAvailable ? lead : nil
        let current = Set(saved.map(\.id)).union(followedIDs)
        startedRuns.formIntersection(current)
        autoStartedRuns.formIntersection(current)
        let excluded = followedIDs.union(startedRuns).union(muted)
        let wanted = Self.schedulePlan(saved, lead: lead, excluding: excluded, now: now)
        let byID = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (trainID, entry) in scheduled {
            let train = byID[trainID]
            let eligible = lead != nil && !excluded.contains(trainID) && train.map { $0.status == .scheduled || $0.status == nil } == true
            if Self.keeps(entry, train: eligible ? train : nil, wanted: wanted[trainID], lead: lead, now: now) {
                continue
            }
            await cancelScheduled(trainID)
        }
        guard isAvailable else { return }
        for snapshot in saved where scheduled[snapshot.id] == nil {
            // Asked again after the awaits above: Follow may have been tapped in the meantime, and
            // a start scheduled for a followed train would add a second activity.
            guard let start = wanted[snapshot.id], !followedIDs.contains(snapshot.id), !startedRuns.contains(snapshot.id),
                  !isMuted(snapshot.id)
            else { continue }
            schedule(snapshot, names: names, at: start)
        }
    }

    /// Drops the train's scheduled start, if it has one.
    func cancelScheduled(_ trainID: String) async {
        guard let entry = scheduled.removeValue(forKey: trainID) else { return }
        pendingObservers.removeValue(forKey: entry.activityID)?.cancel()
        endingIDs.insert(entry.activityID)
        await Self.endPending(entry.activityID)
        endingIDs.remove(entry.activityID)
    }

    private func schedule(_ snapshot: TrainSnapshot, names: StationNames, at start: Date) {
        guard let departure = snapshot.bestDeparture else { return }
        let attributes = TrainActivityAttributes(snapshot: snapshot, names: names)
        // Stale a minute after it appears: the content is as old as this request, possibly a day,
        // and stays so until an update reaches the started activity.
        let content = ActivityContent(
            state: TrainActivityAttributes.ContentState(snapshot: snapshot, names: names), staleDate: start.addingTimeInterval(60)
        )
        let text = TrainAlerts.reminderText(for: snapshot, departure: departure, names: names)
        // Fixed when scheduled: the next foreground refresh reschedules it if the time moves much.
        // Already localized, so passed as text rather than as catalog keys.
        let alert = AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: text.title),
            body: LocalizedStringResource(stringLiteral: text.body),
            sound: .default
        )
        let activity: Activity<TrainActivityAttributes>
        do {
            do {
                activity = try Activity.request(
                    attributes: attributes, content: content, pushType: registrar.isEnabled ? .token : nil,
                    style: .standard, alertConfiguration: alert, start: start
                )
            } catch where registrar.isEnabled {
                logger.error("Push-updated scheduled activity refused, scheduling locally: \(error.localizedDescription, privacy: .public)")
                activity = try Activity.request(
                    attributes: attributes, content: content, pushType: nil, style: .standard, alertConfiguration: alert, start: start
                )
            }
        } catch {
            logger.error("Could not schedule a Live Activity: \(error.localizedDescription, privacy: .public)")
            return
        }
        scheduled[snapshot.id] = ScheduledStart(
            activityID: activity.id, start: start, origin: snapshot.originSignature, track: snapshot.originTrack
        )
        watchPending(activity.id)
        logger.info("Scheduled train \(snapshot.id, privacy: .public) for \(start, privacy: .public)")
    }

    /// Follows a scheduled activity the moment it starts, while the app happens to be running;
    /// otherwise `reconcile` catches up on the next refresh. Only one ActivityKit lists as pending:
    /// for one it does not, the wait would end at once and `reconcile` would start it again, round
    /// and round until the start time.
    private func watchPending(_ activityID: String) {
        guard pendingObservers[activityID] == nil, Self.activity(activityID)?.activityState == .pending else { return }
        pendingObservers[activityID] = Task {
            await Self.waitUntilNotPending(activityID)
            guard !Task.isCancelled else { return }
            self.pendingObservers[activityID] = nil
            self.reconcile()
        }
    }

    /// Pushes a refreshed state; ends the activity a while after the train (or the user) has arrived.
    /// Returns true when this call ended a still-running activity: the server then never sends that
    /// arrival or cancellation, so the app has to.
    @discardableResult
    func update(_ snapshot: TrainSnapshot, names: StationNames) async -> Bool {
        let content = Self.content(for: snapshot, names: names)
        switch content.state.status {
        case .arrived, .canceled:
            let endedHere = await Self.end(id: snapshot.id, content: content, dismissal: .after(Self.dismissal(for: content.state)))
            await stopped(snapshot.id)
            return endedHere
        case .scheduled, .enRoute:
            let stillRunning = await Self.update(id: snapshot.id, content: content)
            if stillRunning {
                // Picks up a changed segment or alert setting; a no-op when nothing changed.
                await registerForPushes(snapshot.id)
            } else {
                await stopped(snapshot.id)
            }
            return false
        }
    }

    func unfollow(_ id: String) async {
        _ = await Self.end(id: id, content: nil, dismissal: .immediate)
        await stopped(id)
    }

    func unfollowAll() async {
        for id in followedIDs {
            await unfollow(id)
        }
    }

    /// Forgets a train whose activity ended, here or on the Lock Screen, and tells the server.
    private func stopped(_ trainID: String) async {
        followedIDs.remove(trainID)
        tokens[trainID] = nil
        guard let activityID = activityIDs.removeValue(forKey: trainID) else { return }
        observers.removeValue(forKey: activityID)?.cancel()
        await registrar.unregister(activityID: activityID)
    }

    // MARK: Push tokens

    private enum ActivityEvent: Sendable {
        case token(Data)
        case ended
    }

    private func observe(activityID: String, trainID: String) {
        guard registrar.isEnabled, observers[activityID] == nil else { return }
        // The controller lives as long as the app, so the strong capture is harmless; `stopped` cancels the task.
        observers[activityID] = Task {
            await Self.watch(activityID: activityID) { event in
                await self.handle(event, trainID: trainID)
            }
        }
    }

    private func handle(_ event: ActivityEvent, trainID: String) async {
        switch event {
        case let .token(token):
            tokens[trainID] = token
            await registerForPushes(trainID)
        case .ended:
            await stopped(trainID)
        }
    }

    /// Re-sends a followed train's registration after its alert choice changed outside a refresh.
    func refreshPushRegistration(_ trainID: String) async {
        await registerForPushes(trainID)
    }

    private func registerForPushes(_ trainID: String) async {
        guard let activityID = activityIDs[trainID], tokens[trainID] != nil else { return }
        let preferences = await pushPreferences(trainID)
        // The activity may have ended, or its token rotated, while the preferences loaded; don't
        // register it after its DELETE or overwrite the newer token.
        guard activityIDs[trainID] == activityID, let token = tokens[trainID] else { return }
        await registrar.register(
            activityID: activityID, token: token, trainID: trainID, segment: preferences.segment, alerts: preferences.alerts
        )
    }

    /// Content is marked stale a few refresh intervals after it was produced, so the activity can
    /// show "Updated HH:MM" when updates stop arriving.
    private static func content(for snapshot: TrainSnapshot, names: StationNames) -> Content {
        let state = TrainActivityAttributes.ContentState(snapshot: snapshot, names: names)
        let interval = refreshInterval(for: state) ?? staleAfter
        return ActivityContent(state: state, staleDate: .now.addingTimeInterval(max(interval * 3, 5 * 60)))
    }

    // `Activity` is not Sendable, so it is looked up and used within one nonisolated context.

    private nonisolated static func activity(_ activityID: String) -> Activity<TrainActivityAttributes>? {
        Activity<TrainActivityAttributes>.activities.first { $0.id == activityID }
    }

    /// Forwards the activity's push tokens (the current one first; they rotate) until it ends.
    private nonisolated static func watch(activityID: String, onEvent: @escaping @Sendable (ActivityEvent) async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                guard let activity = activity(activityID) else { return }
                if let token = activity.pushToken {
                    await onEvent(.token(token))
                }
                for await token in activity.pushTokenUpdates {
                    await onEvent(.token(token))
                }
            }
            group.addTask {
                guard let activity = activity(activityID) else { return }
                for await state in activity.activityStateUpdates where state == .ended || state == .dismissed {
                    await onEvent(.ended)
                    return
                }
            }
        }
    }

    /// Returns once the activity has left the pending state: started, ended, or gone.
    private nonisolated static func waitUntilNotPending(_ activityID: String) async {
        guard let activity = activity(activityID), activity.activityState == .pending else { return }
        for await state in activity.activityStateUpdates where state != .pending {
            return
        }
    }

    /// Ends a scheduled activity that has not started. One that has is left running: it is the
    /// user's now, and `reconcile` follows it.
    private nonisolated static func endPending(_ activityID: String) async {
        guard let activity = activity(activityID), activity.activityState == .pending else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    @discardableResult
    private nonisolated static func update(id: String, content: Content) async -> Bool {
        guard let activity = Activity<TrainActivityAttributes>.activities.first(where: { $0.attributes.trainID == id && $0.isRunning })
        else {
            return false
        }
        await activity.update(content)
        return true
    }

    /// Ends the train's activity; true when it was still running (rather than already ended by the server).
    private nonisolated static func end(id: String, content: Content?, dismissal: ActivityUIDismissalPolicy) async -> Bool {
        // A train followed again after iOS ended its first activity has two; the running one counts.
        let activities = Activity<TrainActivityAttributes>.activities.filter { $0.attributes.trainID == id }
        guard let activity = activities.first(where: \.isRunning) ?? activities.first else {
            return false
        }
        let wasRunning = activity.isRunning
        await activity.end(content, dismissalPolicy: dismissal)
        return wasRunning
    }
}

// MARK: - Rules

/// Pure functions, outside the class body: tested on their own, and the server mirrors the cadence.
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

    /// Whether a pending start stays as it is. `train` is nil when the train no longer qualifies
    /// (unsaved, under way, followed, muted, or the setting off), and then it goes; so does a start
    /// that is unknown (a lost record), or that has moved by five minutes or more or names another
    /// stop or track than its alert does. It stays, whatever moved, once a new request is no longer
    /// possible: its start is due within the minute, or the new one would be.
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
            guard !excluding.contains(train.id), train.status == .scheduled || train.status == nil,
                  let departure = train.bestDeparture else { return nil }
            let start = departure.addingTimeInterval(-lead)
            guard start > now.addingTimeInterval(60), start < now.addingTimeInterval(24 * 3600) else { return nil }
            return (train.id, start)
        }
        let next = starts.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.prefix(limit)
        return Dictionary(next.map { ($0.id, $0.start) }, uniquingKeysWith: { first, _ in first })
    }
}

private extension Activity {
    /// Still on screen and updatable: not ended (it lingers in `activities` until dismissed) or dismissed.
    var isRunning: Bool {
        activityState == .active || activityState == .stale
    }
}
