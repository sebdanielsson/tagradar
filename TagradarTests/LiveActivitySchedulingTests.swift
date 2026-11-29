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
}
