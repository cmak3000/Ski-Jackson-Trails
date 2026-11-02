import Testing
import Foundation
@testable import JSTFTrails

struct ElevationGainTests {
    private func gain(_ altitudes: [Double]) -> ElevationGain {
        var result = ElevationGain()
        altitudes.forEach { result.add(altitude: $0) }
        return result
    }

    @Test("a steady climb counts in full")
    func climb() {
        let g = gain([100, 110, 120, 130])
        #expect(g.gainMeters == 30)
        #expect(g.lossMeters == 0)
    }

    @Test("a descent counts as loss, not gain")
    func descent() {
        let g = gain([200, 190, 175])
        #expect(g.gainMeters == 0)
        #expect(g.lossMeters == 25)
    }

    @Test("GPS jitter smaller than the threshold adds nothing")
    func jitter() {
        let g = gain([100, 102, 99, 103, 98, 101, 100, 104, 96])
        #expect(g.gainMeters == 0)
        #expect(g.lossMeters == 0)
    }

    @Test("up and down again counts both")
    func hill() {
        let g = gain([100, 120, 140, 120, 100])
        #expect(g.gainMeters == 40)
        #expect(g.lossMeters == 40)
    }

    @Test("a slow climb of small steps is still counted once it adds up")
    func slowClimb() {
        let g = gain([100, 102, 104, 106, 108, 110])
        #expect(g.gainMeters >= 5)
        #expect(g.gainMeters <= 10)
    }

    @Test("an empty or single-point track has no elevation change")
    func tiny() {
        #expect(gain([]).gainMeters == 0)
        #expect(gain([500]).gainMeters == 0)
    }

    @Test("fixes with no valid altitude (stored as 0) are ignored")
    func invalidAltitude() {
        let now = Date()
        func point(_ altitude: Double) -> TrackPoint {
            TrackPoint(latitude: 44.2, longitude: -71.2, altitude: altitude, speed: 2, timestamp: now)
        }
        let g = ElevationGain.compute(from: [point(300), point(0), point(320), point(0), point(340)], terrain: nil)
        #expect(g.gainMeters == 40)
        #expect(g.lossMeters == 0)
    }
}

struct TerrainElevationTests {
    /// A 3 × 3 grid with its top-left sample at (west -71, north 44.1), 0.01° apart, in decimeters.
    private func makeGrid(_ decimeters: [UInt16], width: Int = 3, height: Int = 3) -> Data {
        var data = Data("JSDM".utf8)
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        append(UInt32(width).littleEndian)
        append(UInt32(height).littleEndian)
        append((-71.0 as Double).bitPattern.littleEndian)
        append(44.1.bitPattern.littleEndian)
        append(0.01.bitPattern.littleEndian)
        append(0.01.bitPattern.littleEndian)
        decimeters.forEach { append($0.littleEndian) }
        return data
    }

    // Rows run north to south, columns west to east. 1000 dm = 100 m.
    private let flat: [UInt16] = [1000, 1000, 1000,  1000, 1000, 1000,  1000, 1000, 1000]
    private let slope: [UInt16] = [1000, 1100, 1200,  1000, 1100, 1200,  1000, 1100, 1200]

    @Test("a sample point returns its stored height")
    func exactSample() throws {
        let grid = try #require(TerrainElevation(data: makeGrid(slope)))
        #expect(abs(try #require(grid.elevation(latitude: 44.1, longitude: -71.0)) - 100) < 0.001)
        #expect(abs(try #require(grid.elevation(latitude: 44.1, longitude: -70.99)) - 110) < 0.001)
    }

    @Test("between samples the height is blended")
    func interpolates() throws {
        let grid = try #require(TerrainElevation(data: makeGrid(slope)))
        let value = try #require(grid.elevation(latitude: 44.095, longitude: -70.995))
        #expect(abs(value - 105) < 0.001)
    }

    @Test("outside the grid there is no height")
    func outside() throws {
        let grid = try #require(TerrainElevation(data: makeGrid(flat)))
        #expect(grid.elevation(latitude: 45, longitude: -71) == nil)
        #expect(grid.elevation(latitude: 44.1, longitude: -72) == nil)
        #expect(grid.elevation(latitude: 44.0, longitude: -71.0) == nil)   // beyond the last sample
    }

    @Test("a cell touching a no-data sample has no height")
    func noData() throws {
        let grid = try #require(TerrainElevation(data: makeGrid([1000, 0, 1000, 1000, 1000, 1000, 1000, 1000, 1000])))
        #expect(grid.elevation(latitude: 44.095, longitude: -70.995) == nil)
        #expect(grid.elevation(latitude: 44.085, longitude: -70.985) != nil)
    }

    @Test("garbage or truncated data is rejected")
    func invalid() {
        #expect(TerrainElevation(data: Data("nope".utf8)) == nil)
        #expect(TerrainElevation(data: makeGrid(Array(slope.dropLast()))) == nil)
    }

    @Test("with a grid, the track's climb is the ground's, not the noisy GPS altitude")
    func gainUsesTerrain() throws {
        let grid = try #require(TerrainElevation(data: makeGrid(slope)))
        let now = Date()
        // Walk west to east across the slope (100 m to 120 m) with GPS altitudes that jump around.
        let points = [-71.0, -70.995, -70.99, -70.985, -70.98].enumerated().map { index, lon in
            TrackPoint(latitude: 44.095, longitude: lon, altitude: index % 2 == 0 ? 300 : 340,
                       speed: 2, timestamp: now)
        }
        let gain = ElevationGain.compute(from: points, terrain: grid)
        #expect(abs(gain.gainMeters - 20) < 0.5)
        #expect(gain.lossMeters == 0)
    }

    @Test("without a grid the GPS altitude is used, and the real bundled grid covers the trails")
    func fallbackAndBundled() throws {
        let value = try #require(TerrainElevation.bundled?.elevation(latitude: 44.2028, longitude: -71.1502))
        #expect(abs(value - 717.8) < 5)   // the first point of the trail data file, 717.8 m
        #expect(ElevationGain.altitude(latitude: 44.2, longitude: -71.2, gps: 123, terrain: nil) == 123)
        #expect(ElevationGain.altitude(latitude: 44.2, longitude: -71.2, gps: 0, terrain: nil) == nil)
    }
}
