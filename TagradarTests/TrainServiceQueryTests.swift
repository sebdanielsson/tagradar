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
}
