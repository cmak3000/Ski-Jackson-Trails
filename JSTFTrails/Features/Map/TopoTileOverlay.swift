import MapKit

// OpenTopoMap tile overlay — adds elevation contour lines to the map.
// Usage: add as MKTileOverlay to an MKMapView (UIViewRepresentable wrapper needed for full control).
// For the SwiftUI Map, we layer this via a UIViewRepresentable MapViewWrapper.
final class TopoTileOverlay: MKTileOverlay {
    init() {
        super.init(urlTemplate: "https://tile.opentopomap.org/{z}/{x}/{y}.png")
        self.canReplaceMapContent = false
        self.maximumZ = 16
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let urlStr = "https://tile.opentopomap.org/\(path.z)/\(path.x)/\(path.y).png"
        return URL(string: urlStr)!
    }
}
