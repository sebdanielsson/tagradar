import Foundation
@testable import Tagradar
import Testing

@Suite("Live Activities that start before departure")
struct LiveActivitySchedulingTests {
    private let now = Date(timeIntervalSince1970: 1_788_000_000)
    private let hour: TimeInterval = 3600

    private func train(
        _ ident: String, departsIn minutes: Double?, expectedIn expected: Double? = nil, status: TrainJourney.Status? = .scheduled
    ) -> TrainSnapshot {
        var snapshot = TrainSnapshot(favorite: FavoriteTrain(key: TrainKey(ident: ident, departureDate: now), journey: nil))
        snapshot.status = status
        snapshot.scheduledDeparture = minutes.map { now.addingTimeInterval($0 * 60) }
        snapshot.expectedDeparture = expected.map { now.addingTimeInterval($0 * 60) }
        return snapshot
    }

    private func plan(_ trains: [TrainSnapshot], lead: TimeInterval? = 3600, excluding: Set<String> = []) -> [String: Date] {
        LiveActivityController.schedulePlan(trains, lead: lead, excluding: excluding, now: now)
    }

    @Test("Each of the next two trains starts the lead before it leaves; later ones wait their turn")
    func nextTwo() {
        let first = train("1", departsIn: 120)
        let second = train("2", departsIn: 180)
        let third = train("3", departsIn: 300)
        #expect(plan([third, first, second]) == [
            first.id: now.addingTimeInterval(hour),
            second.id: now.addingTimeInterval(2 * hour),
        ])
    }

    @Test("A late train starts the lead before its estimate, not its timetable time")
    func usesEstimate() {
        let late = train("1", departsIn: 120, expectedIn: 140)
        #expect(plan([late]) == [late.id: now.addingTimeInterval(80 * 60)])
    }

    @Test("Nothing is scheduled when the setting is off")
    func off() {
        #expect(plan([train("1", departsIn: 120)], lead: nil).isEmpty)
        #expect(plan([train("1", departsIn: 120)], lead: 0).isEmpty)
    }

    @Test("A start already past, or less than a minute away, is left to Follow")
    func startPassed() {
        #expect(plan([train("1", departsIn: 45)]).isEmpty)
        #expect(plan([train("1", departsIn: 60.5)]).isEmpty)
        #expect(plan([train("1", departsIn: 62)]).count == 1)
    }

    @Test("Nothing more than a day ahead: the departure is too likely to move")
    func tooFar() {
        #expect(plan([train("1", departsIn: 26 * 60)]).isEmpty)
    }

    @Test("Trains under way, canceled, without a time, followed or already started once are skipped")
    func skipped() {
        let followed = train("4", departsIn: 120)
        #expect(plan([
            train("1", departsIn: 120, status: .enRoute),
            train("2", departsIn: 120, status: .canceled),
            train("3", departsIn: nil),
            followed,
        ], excluding: [followed.id]).isEmpty)
        // A saved train with no journey loaded yet has no status, only its timetable time.
        #expect(plan([train("5", departsIn: 120, status: nil)]).count == 1)
    }

    // MARK: Keeping a pending start

    private func entry(startsIn minutes: Double, origin: String? = "U", track: String? = "3") -> LiveActivityController.ScheduledStart {
        LiveActivityController.ScheduledStart(activityID: "a", start: now.addingTimeInterval(minutes * 60), origin: origin, track: track)
    }

    private func boarding(departsIn minutes: Double) -> TrainSnapshot {
        var snapshot = train("1", departsIn: minutes)
        snapshot.originSignature = "U"
        snapshot.originTrack = "3"
        return snapshot
    }

    private func keeps(
        _ entry: LiveActivityController.ScheduledStart, _ train: TrainSnapshot, eligible: Bool = true, wanted: Double?
    ) -> Bool {
        LiveActivityController.keeps(
            entry, train: eligible ? train : nil, wanted: wanted.map { now.addingTimeInterval($0 * 60) }, lead: hour, now: now
        )
    }

    @Test("A start that moved less than five minutes stays; five or more is asked for again")
    func smallShiftsStay() {
        let train = boarding(departsIn: 124)
        #expect(keeps(entry(startsIn: 60), train, wanted: 64))
        #expect(!keeps(entry(startsIn: 60), train, wanted: 66))
    }

    @Test("A new boarding stop or track replaces the start, whose alert names the old one")
    func changedStop() {
        let train = boarding(departsIn: 120)
        #expect(!keeps(entry(startsIn: 60, origin: "Cst"), train, wanted: 60))
        #expect(!keeps(entry(startsIn: 60, track: "5"), train, wanted: 60))
    }

    @Test("Once no new request is possible, the start stays as it is")
    func tooLateToAskAgain() {
        // Due within the minute.
        #expect(keeps(entry(startsIn: 0.5), boarding(departsIn: 90), wanted: nil))
        // Its new time would be: a shrinking delay, or a longer lead with the train leaving soon.
        #expect(keeps(entry(startsIn: 10), boarding(departsIn: 40), wanted: nil))
    }

    @Test("An ineligible train, a lost record, or a slot taken by a nearer train lets the start go")
    func letsGo() {
        #expect(!keeps(entry(startsIn: 60), boarding(departsIn: 120), eligible: false, wanted: 60))
        let lost = LiveActivityController.ScheduledStart(activityID: "a", start: .distantPast, origin: "U", track: "3")
        #expect(!keeps(lost, boarding(departsIn: 120), wanted: 60))
        // Still well ahead but out of the plan: two nearer trains have the slots.
        #expect(!keeps(entry(startsIn: 300), boarding(departsIn: 360), wanted: nil))
    }

    @Test("A train known only from its timetable keeps the start it was scheduled with")
    func timetableOnlyKeeps() {
        // After a cold launch offline: no journey, so no track or estimate, and the timetable time.
        var bare = train("1", departsIn: 120, status: nil)
        bare.originSignature = "U"
        #expect(keeps(entry(startsIn: 75, track: "3"), bare, wanted: 60))
    }

    @Test("Siri follows a train unless its activity would be gone before the train leaves")
    func tooEarlyToFollow() {
        #expect(LiveActivityController.isTooEarlyToFollow(train("1", departsIn: 9 * 60), now: now))
        #expect(LiveActivityController.isTooEarlyToFollow(train("2", departsIn: 9 * 60, status: nil), now: now))
        // A night train about to leave, however long its trip; one under way; one with no time.
        var night = train("3", departsIn: 10)
        night.scheduledArrival = now.addingTimeInterval(11 * hour)
        #expect(!LiveActivityController.isTooEarlyToFollow(night, now: now))
        night.status = .enRoute
        #expect(!LiveActivityController.isTooEarlyToFollow(night, now: now))
        #expect(!LiveActivityController.isTooEarlyToFollow(train("4", departsIn: nil), now: now))
    }

    @Test("Siri keeps a start before departure when following now would not last the trip")
    func keepsScheduledStart() {
        var long = train("1", departsIn: 3 * 60)
        long.scheduledArrival = now.addingTimeInterval(9 * hour)
        #expect(LiveActivityController.keepsScheduledStart(long, start: now.addingTimeInterval(2 * hour), now: now))
        // No start to keep, or one already due.
        #expect(!LiveActivityController.keepsScheduledStart(long, start: nil, now: now))
        #expect(!LiveActivityController.keepsScheduledStart(long, start: now.addingTimeInterval(-60), now: now))
        // Following now lasts the trip: followed now.
        var short = train("2", departsIn: 3 * 60)
        short.scheduledArrival = now.addingTimeInterval(5 * hour)
        #expect(!LiveActivityController.keepsScheduledStart(short, start: now.addingTimeInterval(2 * hour), now: now))
    }
}
