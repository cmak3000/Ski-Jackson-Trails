import Foundation
import CoreLocation
import SwiftUI

enum Difficulty: String, Codable, CaseIterable {
    case easy
    case intermediate
    case difficult

    var label: String {
        switch self {
        case .easy: return "Easy"
        case .intermediate: return "Intermediate"
        case .difficult: return "Difficult"
        }
    }

    /// Trail-marker color. "Black" trails use the primary label color, so they read as
    /// black in light mode and white in dark mode instead of vanishing on a dark background.
    var color: Color {
        switch self {
        case .easy: return .green
        case .intermediate: return .blue
        case .difficult: return .primary
        }
    }

    #if !os(watchOS)
    /// UIKit equivalent for map overlays (same light/dark behavior). The Watch has no map.
    var uiColor: UIColor {
        switch self {
        case .easy: return .systemGreen
        case .intermediate: return .systemBlue
        case .difficult: return .label
        }
    }
    #endif

    var symbol: String {
        switch self {
        case .easy: return "circle.fill"
        case .intermediate: return "square.fill"
        case .difficult: return "diamond.fill"
        }
    }

    /// Ordering used to pick the hardest segment when combining a multi-segment trail.
    var rank: Int {
        switch self {
        case .easy: return 0
        case .intermediate: return 1
        case .difficult: return 2
        }
    }
}

/// One point along a trail's elevation profile.
struct ElevationSample: Identifiable {
    let id = UUID()
    let distanceMeters: Double
    let elevationMeters: Double

    var distanceMiles: Double { distanceMeters / 1609.34 }
    var elevationFeet: Double { elevationMeters * 3.28084 }
}

/// Aggregated view of one named trail, combining all of its OSM segments.
/// Used by the detail sheet and map so a trail split into many segments reads as a whole.
struct TrailDetails: Identifiable {
    let id: String          // trail name
    let name: String
    let difficulty: Difficulty
    let lengthKm: Double
    let grooming: String
    /// True if any segment of the trail is lit for night skiing.
    let lit: Bool
    let elevationGainFt: Double
    let elevationLossFt: Double
    let elevationProfile: [ElevationSample]
    let segmentCount: Int
    let startCoordinate: CLLocationCoordinate2D
    let endCoordinate: CLLocationCoordinate2D

    var lengthMi: Double { lengthKm * 0.621371 }
}

/// One entry per named trail (OSM segments consolidated): hardest difficulty, summed length.
struct NamedTrail: Identifiable {
    let id: String          // trail name
    let name: String
    let difficulty: Difficulty
    let lengthMi: Double
    let segmentIDs: Set<String>

    /// (number, suffix) parsed from names like "17a. North Ellis…" → (17, "a").
    /// Names with no leading number sort last, with no suffix.
    var sortKey: (Int, String) {
        let digits = name.prefix { $0.isNumber }
        guard let number = Int(digits) else { return (Int.max, "") }
        let after = name.dropFirst(digits.count).first
        let suffix = (after?.isLetter == true) ? String(after!) : ""
        return (number, suffix)
    }
}

/// A named trail as skied in one session: only the segments that were actually covered.
struct SkiedTrail: Identifiable {
    let id: String          // trail name
    let name: String
    /// Hardest difficulty among the segments skied (not the whole trail's).
    let difficulty: Difficulty
    let skiedMi: Double
    let totalMi: Double

    /// True when only part of the trail was skied (ignoring rounding-level differences).
    var isPartial: Bool { skiedMi < totalMi - 0.05 }
}

struct Trail: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let difficulty: Difficulty
    let lengthKm: Double
    let grooming: String
    let lit: Bool
    let coordinates: [[Double]]  // [[lon, lat, elevationMeters], ...]

    var lengthMi: Double { lengthKm * 0.621371 }

    var clCoordinates: [CLLocationCoordinate2D] {
        coordinates.compactMap { pair in
            guard pair.count >= 2 else { return nil }
            return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
        }
    }

    static func == (lhs: Trail, rhs: Trail) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
