import Testing
import Foundation
@testable import JSTFTrails

struct TopoTilePackTests {
    /// Builds a pack in the on-disk format: "JSTT", index length, JSON index, tile bytes.
    private func makePack(tiles: [(String, [UInt8])]) -> Data {
        var index: [String: [Int]] = [:]
        var body = Data()
        for (key, bytes) in tiles {
            index[key] = [body.count, bytes.count]
            body.append(contentsOf: bytes)
        }
        let head = try! JSONEncoder().encode(index)
        var data = Data("JSTT".utf8)
        withUnsafeBytes(of: UInt32(head.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(head)
        data.append(body)
        return data
    }

    @Test func readsTilesBackByKey() throws {
        let pack = try #require(TopoTilePack(data: makePack(tiles: [("12/1/2", [1, 2, 3]), ("13/4/5", [9, 8])])))
        #expect(pack.tile(z: 12, x: 1, y: 2) == Data([1, 2, 3]))
        #expect(pack.tile(z: 13, x: 4, y: 5) == Data([9, 8]))
    }

    @Test func missingTileIsNil() throws {
        let pack = try #require(TopoTilePack(data: makePack(tiles: [("12/1/2", [1])])))
        #expect(pack.tile(z: 12, x: 9, y: 9) == nil)
    }

    @Test func rejectsGarbageAndTruncatedData() {
        #expect(TopoTilePack(data: Data("nope".utf8)) == nil)
        let truncated = makePack(tiles: [("12/1/2", [1])]).prefix(10)
        #expect(TopoTilePack(data: Data(truncated)) == nil)
    }

    /// The pack shipped in the app covers the middle of the trail network at every zoom level.
    @Test func bundledPackCoversTheTrails() throws {
        let pack = try #require(TopoTilePack.bundled)
        // Center of the network (44.19, -71.20) at z10…16.
        for z in TopoTileOverlay.minZoom...TopoTileOverlay.maxZoom {
            let n = Double(1 << z)
            let x = Int((-71.20 + 180) / 360 * n)
            let y = Int((1 - asinh(tan(44.19 * .pi / 180)) / .pi) / 2 * n)
            #expect(pack.tile(z: z, x: x, y: y) != nil, "missing tile at zoom \(z)")
        }
    }
}
