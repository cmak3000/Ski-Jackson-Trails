import MapKit
import UIKit

/// USGS Topo basemap (contour lines, terrain, roads) drawn entirely from tiles bundled in the app,
/// so the map works on trails with no cell service. `Tools/make_topo_pack.py` builds the pack for the
/// trail region. USGS National Map data is in the public domain.
///
/// This is a plain overlay with its own renderer (`TopoTileRenderer`) rather than an `MKTileOverlay`.
/// A tile overlay that replaces Apple's map drops its tiles at every zoom step and shows black until
/// the new ones load. Drawing the local tiles directly lets MapKit keep showing the current picture,
/// stretched, while it redraws at the new zoom.
final class TopoTileOverlay: NSObject, MKOverlay {
    static let minZoom = 10
    static let maxZoom = 16          // deepest bundled level; closer in, its tiles are enlarged

    let pack = TopoTilePack.bundled
    let coordinate = CLLocationCoordinate2D(latitude: 44.194, longitude: -71.203)
    let boundingMapRect = MKMapRect.world
    var canReplaceMapContent: Bool { true }
}

/// Draws the topo tiles for whatever part of the map MapKit asks for, at the zoom level that
/// matches the scale. Where a tile is missing (the edge of the coverage), the matching part of a
/// coarser tile is drawn instead.
final class TopoTileRenderer: MKOverlayRenderer {
    private let pack: TopoTilePack?
    /// Decoded tiles. MapKit draws on several background threads at once; NSCache is thread-safe.
    private let images = NSCache<NSString, UIImage>()

    init(overlay: TopoTileOverlay) {
        pack = overlay.pack
        images.countLimit = 300
        super.init(overlay: overlay)
    }

    override func canDraw(_ mapRect: MKMapRect, zoomScale: MKZoomScale) -> Bool { pack != nil }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard pack != nil else { return }
        let z = Self.zoomLevel(for: zoomScale)
        let tileWidth = MKMapSize.world.width / Double(1 << z)
        let tiles = Int(1 << z)
        let minX = max(0, Int(floor(mapRect.minX / tileWidth)))
        let maxX = min(tiles - 1, Int(floor((mapRect.maxX - 1e-6) / tileWidth)))
        let minY = max(0, Int(floor(mapRect.minY / tileWidth)))
        let maxY = min(tiles - 1, Int(floor((mapRect.maxY - 1e-6) / tileWidth)))
        guard minX <= maxX, minY <= maxY else { return }

        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        context.interpolationQuality = .high
        // Half a screen point of overlap so no hairline shows between neighbouring tiles.
        let overlap = 0.5 / Double(zoomScale)
        for x in minX...maxX {
            for y in minY...maxY {
                drawTile(z: z, x: x, y: y, tileWidth: tileWidth, overlap: overlap, in: context)
            }
        }
    }

    /// Draws tile z/x/y, or the matching part of the nearest coarser tile the pack has.
    private func drawTile(z: Int, x: Int, y: Int, tileWidth: Double, overlap: Double, in context: CGContext) {
        let target = rect(for: MKMapRect(x: Double(x) * tileWidth, y: Double(y) * tileWidth,
                                         width: tileWidth, height: tileWidth))
            .insetBy(dx: -overlap, dy: -overlap)
        for level in stride(from: z, through: TopoTileOverlay.minZoom, by: -1) {
            let shift = z - level
            guard let image = image(z: level, x: x >> shift, y: y >> shift) else { continue }
            if shift == 0 {
                image.draw(in: target)
            } else {
                let width = tileWidth * Double(1 << shift)
                let source = rect(for: MKMapRect(x: Double(x >> shift) * width, y: Double(y >> shift) * width,
                                                 width: width, height: width))
                context.saveGState()
                context.clip(to: target)
                image.draw(in: source)
                context.restoreGState()
            }
            return
        }
    }

    private func image(z: Int, x: Int, y: Int) -> UIImage? {
        let key = "\(z)/\(x)/\(y)" as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard let data = pack?.tile(z: z, x: x, y: y),
              let image = UIImage(data: data)?.preparingForDisplay() else { return nil }
        images.setObject(image, forKey: key)
        return image
    }

    /// The tile level whose 256-point tiles best match the current scale (the same choice
    /// `MKTileOverlay` makes), kept to the levels the pack has.
    static func zoomLevel(for zoomScale: MKZoomScale) -> Int {
        let exact = log2(MKMapSize.world.width * Double(zoomScale) / 256)
        return min(TopoTileOverlay.maxZoom, max(TopoTileOverlay.minZoom, Int(exact.rounded())))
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
