import Foundation
@testable import Tagradar
import Testing

@Suite("Time to spare before a saved train")
struct TimeToSpareTests {
    private let now = Date(timeIntervalSince1970: 1_788_000_000)

    @Test("Leave by is the departure less the drive and the walk to the platform")
    func leaveBy() {
        let spare = TimeToSpare(drive: 18 * 60, departure: now.addingTimeInterval(40 * 60), estimatedAt: now)
        #expect(spare.leaveBy == now.addingTimeInterval((40 - 18 - 5) * 60))
    }

    @Test("An estimate is shown for a quarter of an hour, then dropped")
    func freshness() {
        let spare = TimeToSpare(drive: 600, departure: now.addingTimeInterval(3600), estimatedAt: now)
        #expect(spare.isFresh(at: now.addingTimeInterval(14 * 60)))
        #expect(!spare.isFresh(at: now.addingTimeInterval(15 * 60)))
    }

    @Test("Only trains leaving within a few hours, and not so soon the user must be at the station")
    func worthEstimating() {
        #expect(TimeToSpare.isWorthEstimating(departure: now.addingTimeInterval(30 * 60), now: now))
        #expect(!TimeToSpare.isWorthEstimating(departure: now.addingTimeInterval(4 * 60), now: now))
        #expect(!TimeToSpare.isWorthEstimating(departure: now.addingTimeInterval(4 * 3600), now: now))
        #expect(!TimeToSpare.isWorthEstimating(departure: nil, now: now))
    }

    @Test("Not when already at the station, nor when too far to be driving there")
    func worthDriving() {
        #expect(!TimeToSpare.isWorthDriving(distance: 120))
        #expect(TimeToSpare.isWorthDriving(distance: 8000))
        #expect(!TimeToSpare.isWorthDriving(distance: 400_000))
    }

    @Test("Renewed a few minutes before it expires; too late by car a couple of minutes past leave by")
    func moments() {
        let spare = TimeToSpare(drive: 18 * 60, departure: now.addingTimeInterval(40 * 60), estimatedAt: now)
        #expect(spare.renewal == now.addingTimeInterval(12 * 60))
        #expect(spare.tooLate == spare.leaveBy.addingTimeInterval(2 * 60))
    }

    @Test("The train view redraws now, then at leave by and too late, only while they are ahead")
    func redraws() {
        let spare = TimeToSpare(drive: 18 * 60, departure: now.addingTimeInterval(40 * 60), estimatedAt: now)
        #expect(spare.redraws(from: now) == [now, spare.leaveBy, spare.tooLate])
        let late = spare.leaveBy.addingTimeInterval(60)
        #expect(spare.redraws(from: late) == [late, spare.tooLate])
        #expect(spare.redraws(from: spare.tooLate) == [spare.tooLate])
    }
}
