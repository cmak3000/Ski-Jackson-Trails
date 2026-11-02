import MapKit

/// USGS Topo basemap (contour lines, terrain, roads) served entirely from tiles bundled in the
/// app, so the map works on trails with no cell service. `Tools/make_topo_pack.py` builds the
/// pack for the trail region. USGS National Map data is in the public domain.
final class TopoTileOverlay: MKTileOverlay {
    static let minZoom = 10
    static let maxZoom = 16

    private let pack: TopoTilePack?

    init() {
        pack = TopoTilePack.bundled
        super.init(urlTemplate: nil)
        canReplaceMapContent = true
        minimumZ = Self.minZoom
        maximumZ = Self.maxZoom
        tileSize = CGSize(width: 256, height: 256)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        result(pack?.tile(z: path.z, x: path.x, y: path.y), nil)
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
