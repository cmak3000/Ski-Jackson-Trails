import Testing
import Foundation
@testable import JSTFTrails

@Suite("GPX export")
struct SessionGPXFileTests {
    private let start = TestSupport.date(2026, 11, 1, hour: 9)

    /// Fixes 10 s apart.
    private func track(count: Int, startingAt time: Date) -> [TrackPoint] {
        (0..<count).map { i in
            TestSupport.trackPoint(
                latitude: 44.2 + Double(i) * 0.0001, longitude: -71.15,
                altitude: 700 + Double(i), at: time.addingTimeInterval(Double(i) * 10)
            )
        }
    }

    private func occurrences(of text: String, in xml: String) -> Int {
        xml.components(separatedBy: text).count - 1
    }

    @Test("produces a well-formed GPX 1.1 document")
    func structure() {
        let gpx = SessionGPXFile(date: start, points: track(count: 5, startingAt: start))
        #expect(gpx.xml.hasPrefix(#"<?xml version="1.0" encoding="UTF-8"?>"#))
        #expect(gpx.xml.contains(#"<gpx version="1.1""#))
        #expect(gpx.xml.contains("</gpx>"))
        // Parses as XML.
        let parser = XMLParser(data: Data(gpx.xml.utf8))
        #expect(parser.parse())
    }

    @Test("writes one trackpoint per fix, with position, elevation and time")
    func trackpoints() {
        let points = track(count: 7, startingAt: start)
        let gpx = SessionGPXFile(date: start, points: points)
        #expect(occurrences(of: "<trkpt", in: gpx.xml) == 7)
        #expect(gpx.xml.contains(#"lat="44.2""#))
        #expect(gpx.xml.contains(#"lon="-71.15""#))
        #expect(gpx.xml.contains("<ele>700.0</ele>"))
        #expect(gpx.xml.contains("<time>"))
    }

    @Test("heart rate is written per point in the format Strava reads, and only where there is one")
    func heartRate() {
        let base = track(count: 3, startingAt: start)
        let points = [
            TrackPoint(latitude: base[0].latitude, longitude: base[0].longitude, altitude: base[0].altitude,
                       speed: 2, timestamp: base[0].timestamp, heartRate: 142.4),
            base[1],
            TrackPoint(latitude: base[2].latitude, longitude: base[2].longitude, altitude: base[2].altitude,
                       speed: 2, timestamp: base[2].timestamp, heartRate: 150),
        ]
        let gpx = SessionGPXFile(date: start, points: points)
        #expect(gpx.xml.contains(#"xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1""#))
        #expect(gpx.xml.contains("<gpxtpx:hr>142</gpxtpx:hr>"))
        #expect(gpx.xml.contains("<gpxtpx:hr>150</gpxtpx:hr>"))
        #expect(occurrences(of: "<gpxtpx:hr>", in: gpx.xml) == 2)
        #expect(XMLParser(data: Data(gpx.xml.utf8)).parse())
    }

    @Test("a point's heart rate survives saving and loading, and old data without it still loads")
    func heartRateRoundTrip() throws {
        let point = TrackPoint(latitude: 44.2, longitude: -71.2, altitude: 500, speed: 2,
                               timestamp: start, heartRate: 133)
        let decoded = try JSONDecoder().decode(TrackPoint.self, from: JSONEncoder().encode(point))
        #expect(decoded.heartRate == 133)
        let old = #"{"latitude":44.2,"longitude":-71.2,"altitude":500,"speed":2,"timestamp":0}"#
        #expect(try JSONDecoder().decode(TrackPoint.self, from: Data(old.utf8)).heartRate == nil)
    }

    @Test("a continuous track is one segment")
    func singleSegment() {
        let gpx = SessionGPXFile(date: start, points: track(count: 20, startingAt: start))
        #expect(occurrences(of: "<trkseg>", in: gpx.xml) == 1)
    }

    @Test("a pause longer than a minute starts a new segment")
    func splitsOnPause() {
        let before = track(count: 5, startingAt: start)
        let after = track(count: 5, startingAt: start.addingTimeInterval(5 * 10 + 120))   // 2-minute gap
        let gpx = SessionGPXFile(date: start, points: before + after)
        #expect(occurrences(of: "<trkseg>", in: gpx.xml) == 2)
        #expect(occurrences(of: "<trkpt", in: gpx.xml) == 10)
    }

    @Test("a gap under a minute stays in the same segment")
    func shortGapStaysTogether() {
        let before = track(count: 5, startingAt: start)
        let after = track(count: 5, startingAt: start.addingTimeInterval(5 * 10 + 30))   // 30 s gap
        let gpx = SessionGPXFile(date: start, points: before + after)
        #expect(occurrences(of: "<trkseg>", in: gpx.xml) == 1)
    }

    @Test("the filename is dated and ends in .gpx")
    func filename() {
        let gpx = SessionGPXFile(date: start, points: track(count: 2, startingAt: start))
        #expect(gpx.filename.wholeMatch(of: /SkiJackson-\d{4}-\d{2}-\d{2}-\d{4}\.gpx/) != nil)
    }
}
