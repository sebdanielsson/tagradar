import Foundation
@testable import Tagradar
import Testing
import TrafikverketKit

@Suite("Timetable queries")
struct TrainServiceQueryTests {
    @Test("A destination's arrivals are looked up by train number, far enough ahead for the longest trips")
    func arrivalsByNumber() {
        let start = Date(timeIntervalSince1970: 1_788_000_000)
        let xml = TrainService.arrivalsQuery(to: "Cst", idents: ["837", "41", "2033"], start: start, hours: 36).renderXML()
        #expect(xml.contains("<EQ name=\"ActivityType\" value=\"Ankomst\" />"))
        #expect(xml.contains("<EQ name=\"LocationSignature\" value=\"Cst\" />"))
        #expect(xml.contains("<IN name=\"AdvertisedTrainIdent\" value=\"2033,41,837\" />"))
        // Room for each number to run more than once in the window.
        #expect(xml.contains("limit=\"50\""))
    }

    @Test("A departure is paired with its own run's first arrival at the destination after it leaves")
    func pairing() throws {
        let leavesUppsala = try SampleRun.row("3", .departure, at: "U", planned: "10:42")
        let earlierAtGavle = try SampleRun.row("x", .arrival, at: "Gä", planned: "09:30")
        let atGavle = try SampleRun.row("4", .arrival, at: "Gä", planned: "11:30")
        let laterAtGavle = try SampleRun.row("y", .arrival, at: "Gä", planned: "12:30")
        let pairs = TrainService.pairing([leavesUppsala], with: [laterAtGavle, earlierAtGavle, atGavle])
        #expect(pairs.map(\.arrival.activityId) == ["4"])
        // Only an arrival before it leaves: it does not go there.
        #expect(TrainService.pairing([leavesUppsala], with: [earlierAtGavle]).isEmpty)
        #expect(TrainService.pairing([leavesUppsala], with: []).isEmpty)
    }
}
