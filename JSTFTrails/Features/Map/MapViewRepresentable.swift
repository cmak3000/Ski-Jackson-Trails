import SwiftUI
import MapKit

/// Wraps an `MKMapView` so we get real polyline tap hit-testing (which SwiftUI's
/// `Map` can't do) and the bundled USGS topo `MKTileOverlay`.
struct MapViewRepresentable: UIViewRepresentable {
    @Binding var selectedTrail: Trail?
    @Binding var recenterRequest: Bool
    // Read so SwiftUI calls updateUIView on a light/dark switch and the overlays can recolor.
    @Environment(\.colorScheme) private var colorScheme
    /// Names of trails skied this season. When `highlightUnskied` is on, the trails still
    /// left to ski stand out and the ones already skied fade back.
    let skiedNames: Set<String>
    let highlightUnskied: Bool
    /// Replace Apple's map with the bundled offline USGS topo map.
    let showTopo: Bool
    let trails: [Trail]
    let labelProvider: TrailLabelProvider

    // Options for the in-session map; the defaults give the Map tab's behavior.
    /// Keep the map centered on the user's position as they move.
    var followsUser = false
    /// Start zoomed in around this point (e.g. the last known position) instead of the whole network.
    var initialCenter: CLLocationCoordinate2D?
    /// Zoom out to fit the whole trail when one is selected (the Map tab does, with a sheet over it).
    var frameSelection = true
    /// How close (points) a tap must be to a trail line to select it.
    var tapTolerance: CGFloat = 22

    // Show labels only once zoomed in, so the overview stays uncluttered.
    static let labelZoomThreshold = 0.03

    /// The area the bundled topo tiles cover (the trail network plus a margin).
    static let topoRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 44.194, longitude: -71.203),
        span: MKCoordinateSpan(latitudeDelta: 0.149, longitudeDelta: 0.168))

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.pointOfInterestFilter = .excludingAll

        if let initialCenter {
            mapView.setRegion(MKCoordinateRegion(
                center: initialCenter,
                span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)   // ~650 m across
            ), animated: false)
        } else {
            mapView.setRegion(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 44.1564, longitude: -71.1748),
                span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
            ), animated: false)
        }
        if followsUser { mapView.setUserTrackingMode(.follow, animated: false) }

        // One MKPolyline per trail segment; remember which trail each belongs to.
        var polylines: [MKPolyline] = []
        for trail in trails {
            let coords = trail.clCoordinates
            guard coords.count >= 2 else { continue }
            let line = MKPolyline(coordinates: coords, count: coords.count)
            context.coordinator.trailForPolyline[line] = trail
            polylines.append(line)
        }
        mapView.addOverlays(polylines, level: .aboveLabels)

        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tap)

        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.updateSelection(selectedTrail, on: mapView)
        context.coordinator.refreshColors(on: mapView, scheme: colorScheme)
        context.coordinator.updateSkiedStyling(skied: skiedNames, highlight: highlightUnskied, on: mapView)
        context.coordinator.updateTopo(show: showTopo, on: mapView)

        if recenterRequest {
            if followsUser {
                // Panning drops out of follow mode; this snaps back to the user.
                mapView.setUserTrackingMode(.follow, animated: true)
                DispatchQueue.main.async { recenterRequest = false }
            } else if let loc = mapView.userLocation.location {
                mapView.setRegion(MKCoordinateRegion(
                    center: loc.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                ), animated: true)
                DispatchQueue.main.async { recenterRequest = false }
            }
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate {
        let parent: MapViewRepresentable
        var trailForPolyline: [MKPolyline: Trail] = [:]
        private var selectedTrailName: String?
        private let labelReuseID = "trailLabel"

        init(_ parent: MapViewRepresentable) {
            self.parent = parent
        }

        // MARK: Rendering

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let topo = overlay as? TopoTileOverlay {
                return TopoTileRenderer(overlay: topo)
            }
            if let line = overlay as? MKPolyline, let trail = trailForPolyline[line] {
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.lineCap = .round
                renderer.lineJoin = .round
                applyStyle(to: renderer, for: trail, traits: currentTraits(for: mapView))
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        // MARK: Trail styling (difficulty color, selection, skied / unskied)

        private var lastScheme: ColorScheme?
        private var skiedNames: Set<String> = []
        private var highlightUnskied = false

        /// Traits used to resolve the dynamic colors: light over the topo map (it is drawn light even
        /// in dark mode, so "black" trails must stay black), otherwise the SwiftUI color scheme when
        /// known (it changes before the map's own traits do), otherwise the map's.
        private func currentTraits(for mapView: MKMapView) -> UITraitCollection {
            if topoOverlay != nil { return UITraitCollection(userInterfaceStyle: .light) }
            guard let lastScheme else { return mapView.traitCollection }
            return UITraitCollection(userInterfaceStyle: lastScheme == .dark ? .dark : .light)
        }

        /// One place that decides how a trail looks. With the highlight on, trails still to
        /// ski are drawn bold and skied ones thin and faded; the selected trail is always
        /// full strength.
        private func applyStyle(to renderer: MKPolylineRenderer, for trail: Trail, traits: UITraitCollection) {
            let selected = (trail.name == selectedTrailName)
            let skied = skiedNames.contains(trail.name)
            let faded = highlightUnskied && skied && !selected
            renderer.strokeColor = trail.difficulty.uiColor
                .resolvedColor(with: traits)
                .withAlphaComponent(faded ? 0.3 : 1)
            renderer.lineWidth = selected ? 6 : (highlightUnskied ? (skied ? 2.5 : 4.5) : 3)
        }

        private func restyleAll(on mapView: MKMapView) {
            let traits = currentTraits(for: mapView)
            for overlay in mapView.overlays {
                guard let line = overlay as? MKPolyline,
                      let trail = trailForPolyline[line],
                      let renderer = mapView.renderer(for: line) as? MKPolylineRenderer
                else { continue }
                applyStyle(to: renderer, for: trail, traits: traits)
                renderer.setNeedsDisplay()
            }
        }

        /// Re-resolves the dynamic trail colors when the appearance switches, so
        /// "black" trails flip to white on the dark map (but not over the topo map).
        func refreshColors(on mapView: MKMapView, scheme: ColorScheme) {
            guard scheme != lastScheme else { return }
            lastScheme = scheme
            restyleAll(on: mapView)
        }

        func updateSkiedStyling(skied: Set<String>, highlight: Bool, on mapView: MKMapView) {
            guard skied != skiedNames || highlight != highlightUnskied else { return }
            skiedNames = skied
            highlightUnskied = highlight
            restyleAll(on: mapView)
        }

        func updateSelection(_ trail: Trail?, on mapView: MKMapView) {
            // Select by name so every segment of a multi-segment trail highlights together.
            guard selectedTrailName != trail?.name else { return }
            selectedTrailName = trail?.name
            restyleAll(on: mapView)
            updateEndMarkers(forName: trail?.name, on: mapView)
            if trail != nil, parent.frameSelection { frameSelectedTrail(named: trail?.name, on: mapView) }
        }

        /// Zooms to fit the whole selected trail, reserving the bottom half of the
        /// map for the detail sheet so the trail stays visible above it.
        private func frameSelectedTrail(named name: String?, on mapView: MKMapView) {
            guard let name else { return }
            var rect = MKMapRect.null
            for overlay in mapView.overlays {
                guard let line = overlay as? MKPolyline,
                      let t = trailForPolyline[line], t.name == name else { continue }
                rect = rect.union(line.boundingMapRect)
            }
            guard !rect.isNull else { return }

            // Bottom inset ≈ the .medium sheet height so the trail frames into the top half.
            let insets = UIEdgeInsets(
                top: 70,
                left: 40,
                bottom: mapView.bounds.height * 0.5 + 24,
                right: 40
            )
            mapView.setVisibleMapRect(rect, edgePadding: insets, animated: true)
        }

        /// Green marker at the combined trail's start, red at its end (matching the
        /// elevation graph). Uses the chained whole-trail endpoints, not one segment.
        private func updateEndMarkers(forName name: String?, on mapView: MKMapView) {
            let existing = mapView.annotations.compactMap { $0 as? TrailEndAnnotation }
            mapView.removeAnnotations(existing)

            guard let name else { return }
            let details = TrailDataService.shared.combinedDetails(forName: name)
            mapView.addAnnotation(TrailEndAnnotation(coordinate: details.startCoordinate, isStart: true))
            mapView.addAnnotation(TrailEndAnnotation(coordinate: details.endCoordinate, isStart: false))
        }

        // MARK: Tap hit-testing

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let mapView = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: mapView)
            let tapCoord = mapView.convert(point, toCoordinateFrom: mapView)
            let tapMapPoint = MKMapPoint(tapCoord)

            // Tap tolerance (default 22pt) of screen space converted to map-point distance.
            let edge = mapView.convert(CGPoint(x: point.x + parent.tapTolerance, y: point.y), toCoordinateFrom: mapView)
            let tolerance = tapMapPoint.distance(to: MKMapPoint(edge))

            var nearest: Trail?
            var nearestDistance = Double.greatestFiniteMagnitude
            for overlay in mapView.overlays {
                guard let line = overlay as? MKPolyline, let trail = trailForPolyline[line] else { continue }
                let d = Self.distance(from: tapMapPoint, to: line)
                if d < nearestDistance {
                    nearestDistance = d
                    nearest = trail
                }
            }

            if let nearest, nearestDistance <= tolerance {
                parent.selectedTrail = nearest
            } else {
                parent.selectedTrail = nil
            }
        }

        /// Minimum distance (meters) from a map point to a polyline.
        private static func distance(from p: MKMapPoint, to line: MKPolyline) -> Double {
            let points = line.points()
            guard line.pointCount >= 2 else {
                return line.pointCount == 1 ? p.distance(to: points[0]) : .greatestFiniteMagnitude
            }
            var minDist = Double.greatestFiniteMagnitude
            for i in 0..<(line.pointCount - 1) {
                let d = distance(from: p, segmentStart: points[i], segmentEnd: points[i + 1])
                if d < minDist { minDist = d }
            }
            return minDist
        }

        private static func distance(from p: MKMapPoint, segmentStart a: MKMapPoint, segmentEnd b: MKMapPoint) -> Double {
            let dx = b.x - a.x
            let dy = b.y - a.y
            if dx == 0 && dy == 0 { return p.distance(to: a) }
            let t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)
            let clamped = max(0, min(1, t))
            let proj = MKMapPoint(x: a.x + clamped * dx, y: a.y + clamped * dy)
            return p.distance(to: proj)
        }

        // MARK: Offline topo basemap

        private var topoOverlay: TopoTileOverlay?

        /// Turns the bundled USGS topo basemap on or off. It sits beneath the trail lines.
        func updateTopo(show: Bool, on mapView: MKMapView) {
            if show, topoOverlay == nil, TopoTilePack.bundled != nil {
                let overlay = TopoTileOverlay()
                topoOverlay = overlay
                mapView.insertOverlay(overlay, at: 0, level: .aboveLabels)
                mapView.setCameraZoomRange(MKMapView.CameraZoomRange(minCenterCoordinateDistance: 300),
                                           animated: false)
                keepInsideTopoCoverage(mapView)
                restyleAll(on: mapView)
            } else if !show, let overlay = topoOverlay {
                mapView.removeOverlay(overlay)
                topoOverlay = nil
                mapView.setCameraZoomRange(nil, animated: false)
                restyleAll(on: mapView)
            }
        }

        // MARK: Offline topo coverage

        /// The bundled tiles only cover `topoRegion`; outside it the map is blank. Once a pan or
        /// zoom ends, ease the view back so its whole visible area is inside the coverage.
        /// (`MKMapView.CameraBoundary` only limits the center, so the edges could still show blank.)
        private func keepInsideTopoCoverage(_ mapView: MKMapView) {
            guard topoOverlay != nil else { return }
            let cover = MapViewRepresentable.topoRegion
            let region = mapView.region
            // Shrink both axes by the same factor: the view's shape is fixed, and a region with a
            // different shape would be widened by MapKit to fit, pushing an edge back out.
            let scale = min(1, cover.span.latitudeDelta / region.span.latitudeDelta,
                            cover.span.longitudeDelta / region.span.longitudeDelta)
            let span = MKCoordinateSpan(latitudeDelta: region.span.latitudeDelta * scale,
                                        longitudeDelta: region.span.longitudeDelta * scale)

            // Keep the center far enough from each edge that the view stays within the coverage.
            func clamp(_ value: Double, center: Double, limit: Double, span: Double) -> Double {
                let room = max(0, limit / 2 - span / 2)
                return min(max(value, center - room), center + room)
            }
            let center = CLLocationCoordinate2D(
                latitude: clamp(region.center.latitude, center: cover.center.latitude,
                                limit: cover.span.latitudeDelta, span: span.latitudeDelta),
                longitude: clamp(region.center.longitude, center: cover.center.longitude,
                                 limit: cover.span.longitudeDelta, span: span.longitudeDelta))

            let moved = abs(center.latitude - region.center.latitude) > 1e-4
                || abs(center.longitude - region.center.longitude) > 1e-4
            let zoomedOutTooFar = span.latitudeDelta < region.span.latitudeDelta - 1e-4
                || span.longitudeDelta < region.span.longitudeDelta - 1e-4
            guard moved || zoomedOutTooFar else { return }
            mapView.setRegion(MKCoordinateRegion(center: center, span: span), animated: true)
        }

        // MARK: Dynamic labels

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            keepInsideTopoCoverage(mapView)
            let region = mapView.region
            let existing = mapView.annotations.compactMap { $0 as? TrailLabelAnnotation }

            guard region.span.latitudeDelta < MapViewRepresentable.labelZoomThreshold else {
                mapView.removeAnnotations(existing)
                return
            }

            mapView.removeAnnotations(existing)
            let labels = parent.labelProvider.labels(in: region)
            mapView.addAnnotations(labels.map(TrailLabelAnnotation.init))
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let end = annotation as? TrailEndAnnotation {
                let id = "trailEnd"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? TrailEndAnnotationView)
                    ?? TrailEndAnnotationView(annotation: annotation, reuseIdentifier: id)
                view.annotation = annotation
                view.configure(isStart: end.isStart)
                return view
            }
            guard annotation is TrailLabelAnnotation else { return nil }  // keep default user-location dot
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: labelReuseID)
                ?? TrailLabelAnnotationView(annotation: annotation, reuseIdentifier: labelReuseID)
            view.annotation = annotation
            let title = (annotation as? TrailLabelAnnotation)?.title ?? ""
            (view as? TrailLabelAnnotationView)?.configure(with: title)
            return view
        }
    }
}

// MARK: - Trail end markers

final class TrailEndAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let isStart: Bool

    init(coordinate: CLLocationCoordinate2D, isStart: Bool) {
        self.coordinate = coordinate
        self.isStart = isStart
    }
}

/// Green circle (start) / red square (end) dot, mirroring the elevation graph.
final class TrailEndAnnotationView: MKAnnotationView {
    private let dot = UIView()
    private let size: CGFloat = 16

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: size, height: size)
        centerOffset = .zero
        displayPriority = .required  // never declutter the endpoints
        dot.frame = bounds
        dot.layer.borderColor = UIColor.white.cgColor
        dot.layer.borderWidth = 2
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.3
        dot.layer.shadowRadius = 2
        dot.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(dot)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(isStart: Bool) {
        dot.backgroundColor = isStart ? .systemGreen : .systemRed
        dot.layer.cornerRadius = isStart ? size / 2 : 3  // circle vs. square
    }
}

// MARK: - Label annotation

final class TrailLabelAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?

    init(_ label: TrailLabel) {
        self.coordinate = label.coordinate
        self.title = label.name
    }
}

final class TrailLabelAnnotationView: MKAnnotationView {
    private let label = UILabel()
    private let background = UIView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        collisionMode = .circle
        displayPriority = .defaultHigh

        background.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.75)
        background.layer.cornerRadius = 7
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)

        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .label
        label.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(label)

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: background.topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(with text: String) {
        label.text = text
        let size = systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        frame = CGRect(origin: .zero, size: size)
    }
}
