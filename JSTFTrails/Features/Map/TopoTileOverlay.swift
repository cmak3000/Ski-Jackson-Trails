import MapKit
import UIKit

/// USGS Topo basemap (contour lines, terrain, roads) served entirely from tiles bundled in the
/// app, so the map works on trails with no cell service. `Tools/make_topo_pack.py` builds the
/// pack for the trail region. USGS National Map data is in the public domain.
final class TopoTileOverlay: MKTileOverlay {
    static let minZoom = 10
    static let maxZoom = 16          // deepest bundled level
    static let maxDisplayZoom = 19   // levels beyond this are enlarged from maxZoom tiles

    private let pack: TopoTilePack?

    init() {
        pack = TopoTilePack.bundled
        super.init(urlTemplate: nil)
        canReplaceMapContent = true
        minimumZ = Self.minZoom
        maximumZ = Self.maxDisplayZoom
        tileSize = CGSize(width: 256, height: 256)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        guard let pack else { return result(nil, nil) }
        if path.z <= Self.maxZoom {
            return result(pack.tile(z: path.z, x: path.x, y: path.y), nil)
        }
        // Zoomed in past the deepest bundled level: enlarge the matching part of a max-zoom tile
        // (otherwise the map goes blank when you zoom in close).
        result(Self.enlargedTile(for: path, from: pack), nil)
    }

    private static func enlargedTile(for path: MKTileOverlayPath, from pack: TopoTilePack) -> Data? {
        let shift = path.z - maxZoom
        let factor = 1 << shift
        guard let parent = pack.tile(z: maxZoom, x: path.x >> shift, y: path.y >> shift),
              let image = UIImage(data: parent)?.cgImage else { return nil }
        // This tile is a (1/factor)-wide window into the parent tile.
        let window = CGFloat(image.width) / CGFloat(factor)
        let crop = CGRect(x: CGFloat(path.x & (factor - 1)) * window,
                          y: CGFloat(path.y & (factor - 1)) * window,
                          width: window, height: window)
        guard let piece = image.cropping(to: crop) else { return nil }
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { context in
            context.cgContext.interpolationQuality = .high
            // Core Graphics draws bottom-up, so flip to keep the tile upright.
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            context.cgContext.draw(piece, in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Read-only tile archive: "JSTT", UInt32 index length, JSON index {"z/x/y": [offset, length]},
/// then the tile bytes. Memory-mapped, so it costs almost no RAM.
struct TopoTilePack: Sendable {
    private let data: Data
    private let index: [String: [Int]]
    private let bodyStart: Int

    static let bundled: TopoTilePack? = {
        guard let url = Bundle.main.url(forResource: "topo_tiles", withExtension: "pack"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return TopoTilePack(data: data)
    }()

    init?(data: Data) {
        guard data.count >= 8, data.prefix(4) == Data("JSTT".utf8) else { return nil }
        let length = data.subdata(in: 4..<8).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        let bodyStart = 8 + length
        guard bodyStart <= data.count,
              let index = try? JSONDecoder().decode([String: [Int]].self, from: data.subdata(in: 8..<bodyStart))
        else { return nil }
        self.data = data
        self.index = index
        self.bodyStart = bodyStart
    }

    func tile(z: Int, x: Int, y: Int) -> Data? {
        guard let entry = index["\(z)/\(x)/\(y)"], entry.count == 2 else { return nil }
        let start = bodyStart + entry[0]
        let end = start + entry[1]
        guard end <= data.count else { return nil }
        return data.subdata(in: start..<end)
    }
}
