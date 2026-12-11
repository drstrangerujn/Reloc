import CoreLocation
import MapKit
import SwiftUI
import UIKit

// MARK: - Live Viewport-Scoped Location Search Completer

enum LocationSearchSuggestion: Identifiable {
    case completion(MKLocalSearchCompletion, Int)
    case place(PlaceSearchResult)

    var id: String {
        switch self {
        case .completion(let c, let idx):
            return "c-\(idx)-\(c.title)-\(c.subtitle)"
        case .place(let p):
            return p.id
        }
    }

    var isDirectMapItem: Bool {
        if case .place = self { return true }
        return false
    }

    var isOSMResult: Bool {
        if case .place(let p) = self { return p.isOSMResult }
        return false
    }

    var title: String {
        switch self {
        case .completion(let c, _): return c.title
        case .place(let p): return p.name
        }
    }

    var subtitle: String? {
        switch self {
        case .completion(let c, _):
            let trimmed = c.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .place(let p):
            return p.address
        }
    }
}

@MainActor
final class LocationSearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var suggestions: [LocationSearchSuggestion] = []

    private let completer = MKLocalSearchCompleter()
    private var debounceTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?
    private var nominatimFallbackTask: Task<Void, Never>?
    private var fallbackSearch: MKLocalSearch?
    private var activeQuery = ""
    private var activeRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.334606, longitude: -122.009102),
        span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
    )
    private var completerRespondedForActiveQuery = false

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(query: String, region: MKCoordinateRegion) {
        debounceTask?.cancel()
        fallbackTask?.cancel()
        nominatimFallbackTask?.cancel()
        nominatimFallbackTask = nil
        fallbackSearch?.cancel()
        fallbackSearch = nil

        activeQuery = query
        activeRegion = region
        completerRespondedForActiveQuery = false

        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self, self.activeQuery == query else { return }
            self.completer.region = region
            self.completer.queryFragment = query
            self.scheduleFallbackSearch(for: query, region: region, delayNanoseconds: 420_000_000)
        }
    }

    func clear() {
        debounceTask?.cancel()
        debounceTask = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        nominatimFallbackTask?.cancel()
        nominatimFallbackTask = nil
        fallbackSearch?.cancel()
        fallbackSearch = nil
        activeQuery = ""
        completerRespondedForActiveQuery = false
        if !completer.queryFragment.isEmpty {
            completer.queryFragment = ""
        }
        if !suggestions.isEmpty {
            suggestions = []
        }
    }

    private func scheduleFallbackSearch(for query: String, region: MKCoordinateRegion, delayNanoseconds: UInt64) {
        fallbackTask?.cancel()
        fallbackTask = Task { [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self, self.activeQuery == query else { return }
            if self.completerRespondedForActiveQuery && !self.suggestions.isEmpty {
                return
            }
            self.runFallbackLocalSearch(query: query, region: region)
        }
    }

    private func runFallbackLocalSearch(query: String, region: MKCoordinateRegion) {
        fallbackSearch?.cancel()
        nominatimFallbackTask?.cancel()
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        req.region = region
        let search = MKLocalSearch(request: req)
        fallbackSearch = search
        search.start { [weak self] response, _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.fallbackSearch === search,
                      self.activeQuery == query else { return }
                self.fallbackSearch = nil
                guard !(self.completerRespondedForActiveQuery && !self.suggestions.isEmpty) else { return }
                let items = response?.mapItems ?? []
                if !items.isEmpty {
                    self.suggestions = items.prefix(6).enumerated().map { idx, item in
                        let coord = item.placemark.coordinate
                        let title = item.name ?? L10n.tr("map.unknown_place")
                        return .place(PlaceSearchResult(
                            id: "mk-fb-\(idx)-\(title)-\(coord.latitude)-\(coord.longitude)",
                            name: title,
                            address: MapPickerView.formattedAddress(for: item),
                            latitude: coord.latitude,
                            longitude: coord.longitude,
                            isoCountryCode: item.placemark.isoCountryCode,
                            isPureWGS84: false,
                            isOSMResult: false
                        ))
                    }
                } else {
                    self.runNominatimFallback(query: query, region: region)
                }
            }
        }
    }

    private func runNominatimFallback(query: String, region: MKCoordinateRegion) {
        nominatimFallbackTask?.cancel()
        nominatimFallbackTask = Task { [weak self] in
            let osmResults = await NominatimSearchClient.search(query: query, region: region, limit: 6)
            guard !Task.isCancelled, let self, self.activeQuery == query else { return }
            guard !(self.completerRespondedForActiveQuery && !self.suggestions.isEmpty) else { return }
            if !osmResults.isEmpty {
                self.suggestions = osmResults.map { .place($0) }
            }
        }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        let fragment = completer.queryFragment
        Task { @MainActor [weak self] in
            guard let self, !self.activeQuery.isEmpty, fragment == self.activeQuery else { return }
            if !results.isEmpty {
                self.completerRespondedForActiveQuery = true
                self.fallbackTask?.cancel()
                self.nominatimFallbackTask?.cancel()
                self.nominatimFallbackTask = nil
                self.fallbackSearch?.cancel()
                self.fallbackSearch = nil
                self.suggestions = results.prefix(6).enumerated().map { .completion($1, $0) }
            } else {
                self.scheduleFallbackSearch(for: self.activeQuery, region: self.activeRegion, delayNanoseconds: 0)
            }
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        let fragment = completer.queryFragment
        Task { @MainActor [weak self] in
            guard let self, !self.activeQuery.isEmpty, fragment == self.activeQuery else { return }
            self.scheduleFallbackSearch(for: self.activeQuery, region: self.activeRegion, delayNanoseconds: 0)
        }
    }
}

// MARK: - Interactive MKMapView Wrapper

final class MKFreehandHostView: UIView {
    let mapView = MKMapView(frame: .zero)
    let freehandOverlay = FreehandDrawingOverlayView(frame: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        freehandOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(mapView)
        addSubview(freehandOverlay)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mapView.frame = bounds
        freehandOverlay.frame = bounds
    }
}

private final class HeadingPuckAnnotationView: MKAnnotationView {
    private let rotatableContainer = UIView()
    private let pointerTipLayer = CAShapeLayer()
    private let badge = UIView()
    private let arrowIcon = UIImageView()
    private var hasAppliedInitialHeading = false

    private static let arrowSymbolConfig = UIImage.SymbolConfiguration(pointSize: 13.5, weight: .bold)

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        centerOffset = .zero
        canShowCallout = false
        displayPriority = .required
        collisionMode = .none

        rotatableContainer.frame = bounds
        rotatableContainer.isUserInteractionEnabled = false
        addSubview(rotatableContainer)

        let tipPath = UIBezierPath()
        tipPath.move(to: CGPoint(x: 22, y: 0.5))
        tipPath.addLine(to: CGPoint(x: 16.5, y: 10.5))
        tipPath.addLine(to: CGPoint(x: 27.5, y: 10.5))
        tipPath.close()
        pointerTipLayer.path = tipPath.cgPath
        pointerTipLayer.strokeColor = UIColor.white.cgColor
        pointerTipLayer.lineWidth = 1.6
        pointerTipLayer.lineJoin = .round
        rotatableContainer.layer.addSublayer(pointerTipLayer)

        badge.frame = CGRect(x: 7, y: 7, width: 30, height: 30)
        badge.layer.cornerRadius = 15
        badge.layer.borderWidth = 2.5
        badge.layer.borderColor = UIColor.white.cgColor
        badge.layer.shadowColor = UIColor.black.cgColor
        badge.layer.shadowOpacity = 0.28
        badge.layer.shadowRadius = 5
        badge.layer.shadowOffset = CGSize(width: 0, height: 3)
        rotatableContainer.addSubview(badge)

        arrowIcon.image = UIImage(systemName: "location.north.fill", withConfiguration: Self.arrowSymbolConfig)
        arrowIcon.tintColor = .white
        arrowIcon.contentMode = .center
        arrowIcon.frame = badge.bounds
        badge.addSubview(arrowIcon)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(headingDegrees: Double, mapHeading: CLLocationDirection, isRunning: Bool, animated: Bool) {
        let color = isRunning ? UIColor(RelocTheme.emerald) : UIColor(RelocTheme.accent)
        badge.backgroundColor = color
        pointerTipLayer.fillColor = color.cgColor

        guard headingDegrees.isFinite else { return }
        let relativeDeg = headingDegrees - (mapHeading.isFinite ? mapHeading : 0.0)
        let norm = (relativeDeg.truncatingRemainder(dividingBy: 360.0) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let radians = CGFloat(norm * .pi / 180.0)
        let shouldAnimate = animated && hasAppliedInitialHeading
        hasAppliedInitialHeading = true
        if shouldAnimate {
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction]) {
                self.rotatableContainer.transform = CGAffineTransform(rotationAngle: radians)
            }
        } else {
            rotatableContainer.transform = CGAffineTransform(rotationAngle: radians)
        }
    }
}

struct InteractiveMKMapView: UIViewRepresentable {
    let activeCoordinate: CLLocationCoordinate2D
    var activeHeadingDegrees: Double? = nil
    let isSessionRunning: Bool
    let pendingCoordinate: CLLocationCoordinate2D?
    var routePolyline: [CLLocationCoordinate2D] = []
    var routeWaypoints: [CLLocationCoordinate2D] = []
    var showActivePin: Bool = true
    var isFreehandDrawing: Bool = false
    var freehandHeadCoordinate: CLLocationCoordinate2D? = nil
    var freehandTailCoordinate: CLLocationCoordinate2D? = nil
    var canDragRouteWaypoints: Bool = false
    let mapStyle: MapDisplayStyle
    @Binding var cameraTarget: CLLocationCoordinate2D?
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void
    var onRegionChange: ((MKCoordinateRegion) -> Void)? = nil
    var onFinishFreehandStroke: (([CLLocationCoordinate2D]) -> Void)? = nil
    var onMoveRouteWaypoint: ((Int, CLLocationCoordinate2D) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onTapCoordinate: onTapCoordinate,
            onRegionChange: onRegionChange,
            onFinishFreehandStroke: onFinishFreehandStroke,
            onMoveRouteWaypoint: onMoveRouteWaypoint
        )
    }

    func makeUIView(context: Context) -> MKFreehandHostView {
        let host = MKFreehandHostView(frame: .zero)
        let mapView = host.mapView
        mapView.delegate = context.coordinator
        mapView.showsCompass = true
        mapView.showsScale = true

        let doubleTap = UITapGestureRecognizer(target: nil, action: nil)
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = context.coordinator
        context.coordinator.doubleTapRecognizer = doubleTap
        mapView.addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        tap.require(toFail: doubleTap)
        context.coordinator.singleTapRecognizer = tap
        mapView.addGestureRecognizer(tap)

        context.coordinator.bindFreehandOverlay(host.freehandOverlay, mapView: mapView)
        context.coordinator.updateFreehandDrawing(
            isFreehandDrawing,
            head: freehandHeadCoordinate,
            tail: freehandTailCoordinate,
            on: host
        )

        applyMapStyle(to: mapView)
        context.coordinator.activeHeadingDegrees = activeHeadingDegrees

        if showActivePin {
            let activeAnn = TaggedAnnotation(kind: .active, isDirectional: activeHeadingDegrees != nil)
            activeAnn.coordinate = activeCoordinate
            activeAnn.title = L10n.tr("map.pin.active")
            mapView.addAnnotation(activeAnn)
            context.coordinator.activeAnnotation = activeAnn
        }

        context.coordinator.syncRoute(on: mapView, polyline: routePolyline, waypoints: routeWaypoints, isRunning: isSessionRunning)

        let region = MKCoordinateRegion(
            center: activeCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )
        mapView.setRegion(region, animated: false)
        if let onRegionChange {
            DispatchQueue.main.async {
                onRegionChange(region)
            }
        }
        return host
    }

    func updateUIView(_ uiView: MKFreehandHostView, context: Context) {
        let mapView = uiView.mapView
        context.coordinator.onTapCoordinate = onTapCoordinate
        context.coordinator.onRegionChange = onRegionChange
        context.coordinator.onFinishFreehandStroke = onFinishFreehandStroke
        context.coordinator.onMoveRouteWaypoint = onMoveRouteWaypoint
        context.coordinator.isSessionRunning = isSessionRunning
        context.coordinator.activeHeadingDegrees = activeHeadingDegrees
        let dragChanged = context.coordinator.canDragRouteWaypoints != canDragRouteWaypoints
        context.coordinator.canDragRouteWaypoints = canDragRouteWaypoints
        if dragChanged {
            for ann in context.coordinator.routeWaypointAnnotations {
                mapView.view(for: ann)?.isDraggable = canDragRouteWaypoints
            }
        }
        context.coordinator.updateFreehandDrawing(
            isFreehandDrawing,
            head: freehandHeadCoordinate,
            tail: freehandTailCoordinate,
            on: uiView
        )

        applyMapStyle(to: mapView)

        if showActivePin {
            let wantDirectional = (activeHeadingDegrees != nil)
            if let existing = context.coordinator.activeAnnotation, existing.isDirectional != wantDirectional {
                mapView.removeAnnotation(existing)
                context.coordinator.activeAnnotation = nil
            }
            if let activeAnn = context.coordinator.activeAnnotation {
                let activeTitle = L10n.tr("map.pin.active")
                if activeAnn.title != activeTitle {
                    activeAnn.title = activeTitle
                }
                if abs(activeAnn.coordinate.latitude - activeCoordinate.latitude) > 1e-9 ||
                   abs(activeAnn.coordinate.longitude - activeCoordinate.longitude) > 1e-9 {
                    activeAnn.coordinate = activeCoordinate
                }
                if let heading = activeHeadingDegrees,
                   let puckView = mapView.view(for: activeAnn) as? HeadingPuckAnnotationView {
                    puckView.configure(
                        headingDegrees: heading,
                        mapHeading: mapView.camera.heading,
                        isRunning: isSessionRunning,
                        animated: true
                    )
                } else if let markerView = mapView.view(for: activeAnn) as? MKMarkerAnnotationView {
                    markerView.markerTintColor = isSessionRunning ? UIColor(RelocTheme.emerald) : UIColor(RelocTheme.accent)
                }
            } else {
                let activeAnn = TaggedAnnotation(kind: .active, isDirectional: wantDirectional)
                activeAnn.coordinate = activeCoordinate
                activeAnn.title = L10n.tr("map.pin.active")
                mapView.addAnnotation(activeAnn)
                context.coordinator.activeAnnotation = activeAnn
            }
        } else if let activeAnn = context.coordinator.activeAnnotation {
            mapView.removeAnnotation(activeAnn)
            context.coordinator.activeAnnotation = nil
        }

        if let pending = pendingCoordinate {
            let pendingTitle = L10n.tr("map.pin.pending")
            if let existing = context.coordinator.pendingAnnotation {
                if existing.title != pendingTitle {
                    existing.title = pendingTitle
                }
                if abs(existing.coordinate.latitude - pending.latitude) > 1e-9 ||
                   abs(existing.coordinate.longitude - pending.longitude) > 1e-9 {
                    existing.coordinate = pending
                }
            } else {
                let ann = TaggedAnnotation(kind: .pending)
                ann.coordinate = pending
                ann.title = pendingTitle
                mapView.addAnnotation(ann)
                context.coordinator.pendingAnnotation = ann
            }
        } else if let existing = context.coordinator.pendingAnnotation {
            mapView.removeAnnotation(existing)
            context.coordinator.pendingAnnotation = nil
        }

        context.coordinator.syncRoute(on: mapView, polyline: routePolyline, waypoints: routeWaypoints, isRunning: isSessionRunning)

        if let target = cameraTarget {
            let region = MKCoordinateRegion(
                center: target,
                span: mapView.region.span.latitudeDelta > 0.25
                    ? MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                    : mapView.region.span
            )
            mapView.setRegion(region, animated: true)
            DispatchQueue.main.async {
                cameraTarget = nil
            }
        }
    }

    private func applyMapStyle(to mapView: MKMapView) {
        let targetType: MKMapType
        switch mapStyle {
        case .standard: targetType = .standard
        case .satellite: targetType = .satellite
        case .hybrid: targetType = .hybrid
        }
        if mapView.mapType != targetType {
            mapView.mapType = targetType
        }
    }

    final class TaggedAnnotation: MKPointAnnotation {
        enum Kind { case active, pending }
        let kind: Kind
        let isDirectional: Bool
        init(kind: Kind, isDirectional: Bool = false) {
            self.kind = kind
            self.isDirectional = isDirectional
            super.init()
        }
    }

    final class RoutePinAnnotation: MKPointAnnotation {
        enum Role {
            case start
            case via(Int)
            case end
        }
        let role: Role
        let index: Int
        init(role: Role, index: Int) {
            self.role = role
            self.index = index
            super.init()
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var onTapCoordinate: (CLLocationCoordinate2D) -> Void
        var onRegionChange: ((MKCoordinateRegion) -> Void)?
        var onFinishFreehandStroke: (([CLLocationCoordinate2D]) -> Void)?
        var onMoveRouteWaypoint: ((Int, CLLocationCoordinate2D) -> Void)?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var singleTapRecognizer: UITapGestureRecognizer?
        weak var freehandOverlayView: FreehandDrawingOverlayView?
        var isSessionRunning = false
        var activeHeadingDegrees: Double?
        var canDragRouteWaypoints = false
        var activeAnnotation: TaggedAnnotation?
        var pendingAnnotation: TaggedAnnotation?
        var routeOverlay: MKPolyline?
        var routeWaypointAnnotations: [RoutePinAnnotation] = []
        var lastPolylineSignature: UInt64 = 0
        var lastWaypointsSignature: UInt64 = 0
        var lastRunningColorState = false

        private var twoFingerStartRect: MKMapRect?
        private var twoFingerAnchorPoint: MKMapPoint?
        private var twoFingerPanActive = false
        private var twoFingerPinchActive = false
        private var twoFingerScale: Double = 1.0
        private var twoFingerMidPoint: CGPoint = .zero
        private weak var activeTwoFingerPinchGesture: UIPinchGestureRecognizer?

        init(
            onTapCoordinate: @escaping (CLLocationCoordinate2D) -> Void,
            onRegionChange: ((MKCoordinateRegion) -> Void)?,
            onFinishFreehandStroke: (([CLLocationCoordinate2D]) -> Void)?,
            onMoveRouteWaypoint: ((Int, CLLocationCoordinate2D) -> Void)?
        ) {
            self.onTapCoordinate = onTapCoordinate
            self.onRegionChange = onRegionChange
            self.onFinishFreehandStroke = onFinishFreehandStroke
            self.onMoveRouteWaypoint = onMoveRouteWaypoint
        }

        private func resetTwoFingerAnchor(on mapView: MKMapView, midPoint: CGPoint) {
            twoFingerStartRect = mapView.visibleMapRect
            twoFingerAnchorPoint = MKMapPoint(mapView.convert(midPoint, toCoordinateFrom: mapView))
            twoFingerMidPoint = midPoint
            twoFingerScale = 1.0
            activeTwoFingerPinchGesture?.scale = 1.0
        }

        private func applyTwoFingerCameraTransform(on mapView: MKMapView) {
            guard let startRect = twoFingerStartRect,
                  let anchor = twoFingerAnchorPoint,
                  mapView.bounds.width > 1,
                  mapView.bounds.height > 1 else { return }

            let worldW = MKMapSize.world.width
            let worldH = MKMapSize.world.height
            let aspect = startRect.size.height / max(1.0, startRect.size.width)
            let targetW = min(worldW * 0.9, max(400.0, startRect.size.width / max(0.05, twoFingerScale)))
            let targetH = min(worldH * 0.9, max(400.0, targetW * aspect))

            let normX = Double(twoFingerMidPoint.x / mapView.bounds.width)
            let normY = Double(twoFingerMidPoint.y / mapView.bounds.height)
            var originX = anchor.x - normX * targetW
            if originX < 0 { originX += worldW }
            if originX >= worldW { originX = originX.truncatingRemainder(dividingBy: worldW) }
            let rawOriginY = anchor.y - normY * targetH
            let originY = min(max(0.0, rawOriginY), max(0.0, worldH - targetH))

            mapView.setVisibleMapRect(
                MKMapRect(x: originX, y: originY, width: targetW, height: targetH),
                animated: false
            )
        }

        func bindFreehandOverlay(_ overlay: FreehandDrawingOverlayView, mapView: MKMapView) {
            freehandOverlayView = overlay
            overlay.convertPointToCoordinate = { [weak mapView] pt in
                guard let mapView else { return kCLLocationCoordinate2DInvalid }
                return mapView.convert(pt, toCoordinateFrom: mapView)
            }
            overlay.convertCoordinateToPoint = { [weak mapView, weak overlay] coord in
                guard let mapView, let overlay else { return CGPoint(x: CGFloat.nan, y: CGFloat.nan) }
                return mapView.convert(coord, toPointTo: overlay)
            }
            overlay.onFinishStroke = { [weak self] coords in
                self?.onFinishFreehandStroke?(coords)
            }
            overlay.onTwoFingerPan = { [weak self, weak mapView] gesture in
                guard let self, let mapView, mapView.bounds.width > 1, mapView.bounds.height > 1 else { return }
                let mid = gesture.location(in: mapView)
                switch gesture.state {
                case .began:
                    let wasIdle = !self.twoFingerPanActive && !self.twoFingerPinchActive
                    self.twoFingerPanActive = true
                    if wasIdle {
                        self.resetTwoFingerAnchor(on: mapView, midPoint: mid)
                    }
                case .changed:
                    guard gesture.numberOfTouches >= 2 else { return }
                    if self.twoFingerStartRect == nil {
                        self.resetTwoFingerAnchor(on: mapView, midPoint: mid)
                    }
                    self.twoFingerMidPoint = mid
                    self.applyTwoFingerCameraTransform(on: mapView)
                case .ended, .cancelled, .failed:
                    self.twoFingerPanActive = false
                    if !self.twoFingerPinchActive {
                        self.twoFingerStartRect = nil
                        self.twoFingerAnchorPoint = nil
                        self.twoFingerScale = 1.0
                    } else {
                        self.resetTwoFingerAnchor(on: mapView, midPoint: mid)
                    }
                default:
                    break
                }
            }
            overlay.onTwoFingerPinch = { [weak self, weak mapView] gesture in
                guard let self, let mapView, mapView.bounds.width > 1, mapView.bounds.height > 1 else { return }
                self.activeTwoFingerPinchGesture = gesture
                let mid = gesture.location(in: mapView)
                switch gesture.state {
                case .began:
                    let wasIdle = !self.twoFingerPanActive && !self.twoFingerPinchActive
                    self.twoFingerPinchActive = true
                    if wasIdle {
                        self.resetTwoFingerAnchor(on: mapView, midPoint: mid)
                    }
                    self.twoFingerScale = max(0.05, Double(gesture.scale))
                case .changed:
                    guard gesture.numberOfTouches >= 2, gesture.scale > 0.05 else { return }
                    if self.twoFingerStartRect == nil {
                        self.resetTwoFingerAnchor(on: mapView, midPoint: mid)
                    }
                    self.twoFingerScale = Double(gesture.scale)
                    self.twoFingerMidPoint = mid
                    self.applyTwoFingerCameraTransform(on: mapView)
                case .ended, .cancelled, .failed:
                    self.twoFingerPinchActive = false
                    if !self.twoFingerPanActive {
                        self.twoFingerStartRect = nil
                        self.twoFingerAnchorPoint = nil
                        self.twoFingerScale = 1.0
                    } else {
                        self.resetTwoFingerAnchor(on: mapView, midPoint: mid)
                    }
                default:
                    break
                }
            }
        }

        func updateFreehandDrawing(
            _ enabled: Bool,
            head: CLLocationCoordinate2D?,
            tail: CLLocationCoordinate2D?,
            on host: MKFreehandHostView
        ) {
            let mapView = host.mapView
            host.freehandOverlay.isDrawingEnabled = enabled
            host.freehandOverlay.setContinuationEndpoints(head: head, tail: tail)
            if mapView.isScrollEnabled == enabled {
                mapView.isScrollEnabled = !enabled
            }
            if mapView.isZoomEnabled == enabled {
                mapView.isZoomEnabled = !enabled
            }
            if mapView.isRotateEnabled == enabled {
                mapView.isRotateEnabled = !enabled
            }
            if mapView.isPitchEnabled == enabled {
                mapView.isPitchEnabled = !enabled
            }
            singleTapRecognizer?.isEnabled = !enabled
            doubleTapRecognizer?.isEnabled = !enabled
        }

        func syncRoute(
            on mapView: MKMapView,
            polyline: [CLLocationCoordinate2D],
            waypoints: [CLLocationCoordinate2D],
            isRunning: Bool
        ) {
            let polySig = MapGeometryHash.polylineSignature(for: polyline)
            if polySig != lastPolylineSignature || lastRunningColorState != isRunning {
                lastPolylineSignature = polySig
                lastRunningColorState = isRunning
                if let existing = routeOverlay {
                    mapView.removeOverlay(existing)
                    routeOverlay = nil
                }
                if polyline.count >= 2 {
                    let overlay = MKPolyline(coordinates: polyline, count: polyline.count)
                    mapView.addOverlay(overlay, level: .aboveRoads)
                    routeOverlay = overlay
                }
            }

            let wpSig = MapGeometryHash.waypointsSignature(for: waypoints)
            if wpSig != lastWaypointsSignature {
                lastWaypointsSignature = wpSig
                if !routeWaypointAnnotations.isEmpty {
                    mapView.removeAnnotations(routeWaypointAnnotations)
                    routeWaypointAnnotations.removeAll()
                }
                for (idx, coord) in waypoints.enumerated() {
                    let role: RoutePinAnnotation.Role
                    let title: String
                    if idx == 0 {
                        role = .start
                        title = L10n.tr("route.pin.start")
                    } else if idx == waypoints.count - 1 {
                        role = .end
                        title = L10n.tr("route.pin.end")
                    } else {
                        role = .via(idx)
                        title = L10n.format("route.pin.via", idx)
                    }
                    let ann = RoutePinAnnotation(role: role, index: idx)
                    ann.coordinate = coord
                    ann.title = title
                    routeWaypointAnnotations.append(ann)
                }
                if !routeWaypointAnnotations.isEmpty {
                    mapView.addAnnotations(routeWaypointAnnotations)
                }
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === singleTapRecognizer {
                var currentView = touch.view
                while let v = currentView {
                    if v is MKAnnotationView {
                        return false
                    }
                    currentView = v.superview
                }
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Allow MKMapView's native double-tap zoom to fire alongside our guard recognizer
            // so single-tap pin placement is suppressed on double-tap zoom.
            gestureRecognizer === doubleTapRecognizer || otherGestureRecognizer === doubleTapRecognizer
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let mapView = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: mapView)
            let coord = mapView.convert(point, toCoordinateFrom: mapView)
            onTapCoordinate(coord)
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            if let overlay = freehandOverlayView, overlay.isDrawingEnabled {
                overlay.refreshAnchorOverlay()
            }
            guard let heading = activeHeadingDegrees,
                  let activeAnn = activeAnnotation,
                  let puckView = mapView.view(for: activeAnn) as? HeadingPuckAnnotationView else {
                return
            }
            puckView.configure(
                headingDegrees: heading,
                mapHeading: mapView.camera.heading,
                isRunning: isSessionRunning,
                animated: false
            )
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let region = mapView.region
            DispatchQueue.main.async { [weak self] in
                self?.onRegionChange?(region)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = isSessionRunning ? UIColor(RelocTheme.emerald) : UIColor(RelocTheme.accent)
                renderer.lineWidth = 5.5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let routePin = annotation as? RoutePinAnnotation {
                let id = "reloc.route.pin"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                    ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
                view.annotation = annotation
                view.displayPriority = .required
                view.isDraggable = canDragRouteWaypoints
                switch routePin.role {
                case .start:
                    view.markerTintColor = UIColor(RelocTheme.emerald)
                    view.glyphText = nil
                    view.glyphImage = UIImage(systemName: "flag.fill")
                case .end:
                    view.markerTintColor = UIColor(RelocTheme.crimson)
                    view.glyphText = nil
                    view.glyphImage = UIImage(systemName: "flag.checkered")
                case .via(let number):
                    view.markerTintColor = UIColor(RelocTheme.accent)
                    view.glyphImage = nil
                    view.glyphText = "\(number)"
                }
                return view
            }
            guard let tagged = annotation as? TaggedAnnotation else { return nil }
            if tagged.kind == .active && tagged.isDirectional {
                let id = "reloc.active.heading"
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? HeadingPuckAnnotationView)
                    ?? HeadingPuckAnnotationView(annotation: annotation, reuseIdentifier: id)
                view.annotation = annotation
                view.configure(
                    headingDegrees: activeHeadingDegrees ?? 0.0,
                    mapHeading: mapView.camera.heading,
                    isRunning: isSessionRunning,
                    animated: false
                )
                return view
            }
            let id = tagged.kind == .active ? "reloc.active" : "reloc.pending"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: id) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: id)
            view.annotation = annotation
            view.displayPriority = .required
            if tagged.kind == .active {
                view.markerTintColor = isSessionRunning ? UIColor(RelocTheme.emerald) : UIColor(RelocTheme.accent)
                view.glyphImage = UIImage(systemName: "location.fill")
            } else {
                view.markerTintColor = UIColor(RelocTheme.amber)
                view.glyphImage = UIImage(systemName: "mappin")
            }
            return view
        }

        func mapView(
            _ mapView: MKMapView,
            annotationView view: MKAnnotationView,
            didChange newState: MKAnnotationView.DragState,
            fromOldState oldState: MKAnnotationView.DragState
        ) {
            guard let routePin = view.annotation as? RoutePinAnnotation else { return }
            if newState == .ending {
                view.setDragState(.none, animated: true)
                onMoveRouteWaypoint?(routePin.index, routePin.coordinate)
            } else if newState == .canceling {
                view.setDragState(.none, animated: true)
            }
        }
    }
}
