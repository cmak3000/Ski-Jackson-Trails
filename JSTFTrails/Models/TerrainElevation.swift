import Foundation

/// Ground elevation for the trail region from a bundled USGS 3DEP grid (see
/// `Tools/make_dem_pack.py`), so elevation gain can use the real height of the ground instead of
/// noisy GPS altitude. Works offline. Public-domain U.S. government data.
///
/// File format (little-endian): "JSDM", UInt32 width, UInt32 height, Float64 longitude and latitude of
/// the top-left sample, Float64 longitude and latitude step (positive), then width*height UInt16
/// elevations in decimeters, rows from the north (0 = no data).
struct TerrainElevation: Sendable {
    private let data: Data
    private let width: Int
    private let height: Int
    private let west: Double
    private let north: Double
    private let stepLon: Double
    private let stepLat: Double
    private static let headerSize = 44

    static let bundled: TerrainElevation? = {
        guard let url = Bundle.main.url(forResource: "terrain", withExtension: "pack"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return TerrainElevation(data: data)
    }()

    init?(data: Data) {
        guard data.count >= Self.headerSize, data.prefix(4) == Data("JSDM".utf8) else { return nil }
        func uint32(_ offset: Int) -> Int {
            Int(data.subdata(in: offset..<offset + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        }
        func double(_ offset: Int) -> Double {
            data.subdata(in: offset..<offset + 8).withUnsafeBytes { $0.loadUnaligned(as: Double.self) }
        }
        width = uint32(4)
        height = uint32(8)
        west = double(12)
        north = double(20)
        stepLon = double(28)
        stepLat = double(36)
        guard width >= 2, height >= 2, stepLon > 0, stepLat > 0,
              data.count == Self.headerSize + width * height * 2 else { return nil }
        self.data = data
    }

    /// Elevation in meters at a position, blended between the four nearest samples, or nil when the
    /// position is outside the grid or any of those samples has no data.
    func elevation(latitude: Double, longitude: Double) -> Double? {
        let x = (longitude - west) / stepLon
        let y = (north - latitude) / stepLat
        guard x >= 0, y >= 0, x < Double(width - 1), y < Double(height - 1) else { return nil }
        let column = Int(x), row = Int(y)
        let fx = x - Double(column), fy = y - Double(row)
        guard let a = sample(row, column), let b = sample(row, column + 1),
              let c = sample(row + 1, column), let d = sample(row + 1, column + 1) else { return nil }
        return a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy
    }

    private func sample(_ row: Int, _ column: Int) -> Double? {
        let offset = Self.headerSize + (row * width + column) * 2
        let value = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self) }
        let decimeters = UInt16(littleEndian: value)
        return decimeters == 0 ? nil : Double(decimeters) / 10
    }
}
