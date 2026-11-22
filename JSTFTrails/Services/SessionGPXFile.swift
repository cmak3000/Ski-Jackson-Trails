import Foundation
import CoreTransferable
import UniformTypeIdentifiers

extension UTType {
    /// GPX track files (declared by extension, so no Info.plist export is needed to share them).
    static let gpx = UTType(filenameExtension: "gpx", conformingTo: .xml) ?? .xml
}

/// A session's GPS track as a GPX 1.1 file, ready for a `ShareLink`.
struct SessionGPXFile: Transferable {
    let filename: String
    let xml: String

    /// Gaps longer than this (seconds) — a pause, or lost signal — start a new track segment
    /// so other apps don't draw a straight line across them.
    private static let segmentGap: TimeInterval = 60

    init(date: Date, points: [TrackPoint]) {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmm"
        filename = "SkiJackson-\(stamp.string(from: date)).gpx"

        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        xml = Self.makeGPX(name: "Ski Jackson Trails \(day.string(from: date))", date: date, points: points)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .gpx) { file in
            let url = URL.temporaryDirectory.appending(path: file.filename)
            try file.xml.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }

    private static func makeGPX(name: String, date: Date, points: [TrackPoint]) -> String {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="Ski Jackson Trails" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">"#,
            "  <metadata><name>\(name)</name><time>\(date.formatted(.iso8601))</time></metadata>",
            "  <trk>",
            "    <name>\(name)</name>",
            "    <trkseg>",
        ]
        var previous: TrackPoint?
        for point in points {
            if let previous, point.timestamp.timeIntervalSince(previous.timestamp) > segmentGap {
                lines.append("    </trkseg>")
                lines.append("    <trkseg>")
            }
            lines.append(
                #"      <trkpt lat="\#(point.latitude)" lon="\#(point.longitude)">"#
                + "<ele>\(String(format: "%.1f", point.altitude))</ele>"
                + "<time>\(point.timestamp.formatted(.iso8601))</time>"
                // Heart rate in the format Strava, Garmin and others read.
                + (point.heartRate.map {
                    "<extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>\(Int($0.rounded()))</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions>"
                } ?? "")
                + "</trkpt>"
            )
            previous = point
        }
        lines += ["    </trkseg>", "  </trk>", "</gpx>", ""]
        return lines.joined(separator: "\n")
    }
}
